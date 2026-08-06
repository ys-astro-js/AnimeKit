package com.stratocanvas.animekit.feature.review

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.CharacterRanking
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

enum class ReviewEmptyState {
    Loading,
    GenerationFailed,
    Empty,
}

data class ReviewUiState(
    val groups: List<UnresolvedGroupSummary> = emptyList(),
    val activeGroup: UnresolvedGroupSummary? = null,
    val emptyState: ReviewEmptyState? = ReviewEmptyState.Loading,
    val isBusy: Boolean = false,
    val notice: ReviewNotice? = null,
)

enum class ReviewOperation {
    Merge,
    Split,
    Remove,
    AssignSuggestion,
}

sealed interface ReviewNotice {
    val id: Long
    val operation: ReviewOperation

    data class Succeeded(
        override val id: Long,
        override val operation: ReviewOperation,
    ) : ReviewNotice

    data class ReviewRefreshFailed(
        override val id: Long,
        override val operation: ReviewOperation,
        val message: String,
    ) : ReviewNotice

    data class Stale(
        override val id: Long,
        override val operation: ReviewOperation,
    ) : ReviewNotice

    data class Failed(
        override val id: Long,
        override val operation: ReviewOperation,
        val message: String?,
    ) : ReviewNotice
}

class ReviewViewModel(
    albumsRepository: AlbumsRepository,
    private val organizationService: CharacterOrganization,
    anchorHeadIds: Set<String> = emptySet(),
    latestAnalysisRun: Flow<AnalysisRun?> = flowOf(null),
) : ViewModel() {
    private val isBusy = MutableStateFlow(false)
    private val notice = MutableStateFlow<ReviewNotice?>(null)
    private var noticeId = 0L
    private val content = combine(
        albumsRepository.unresolvedGroups,
        latestAnalysisRun,
    ) { groups, analysisRun -> groups to analysisRun }.map { (groups, analysisRun) ->
        val emptyState = when {
            groups.isNotEmpty() -> null
            analysisRun?.isActive == true -> ReviewEmptyState.Loading
            organizationService.hasUnresolvedHeads() -> ReviewEmptyState.GenerationFailed
            else -> ReviewEmptyState.Empty
        }
        ReviewContent(
            groups = groups,
            activeGroup = groups.mostOverlapping(anchorHeadIds),
            emptyState = emptyState,
        )
    }

    val uiState: StateFlow<ReviewUiState> = combine(
        content,
        isBusy,
        notice,
    ) { currentContent, busy, currentNotice ->
        ReviewUiState(
            groups = currentContent.groups,
            activeGroup = currentContent.activeGroup,
            emptyState = if (busy && currentContent.groups.isEmpty()) {
                ReviewEmptyState.Loading
            } else {
                currentContent.emptyState
            },
            isBusy = busy,
            notice = currentNotice,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = ReviewUiState(),
    )

    fun merge(groupIds: Set<String>) {
        val expectedMembership = uiState.value.groups
            .filter { it.id in groupIds }
            .associate { group -> group.id to group.members.mapTo(mutableSetOf()) { it.id } }
        mutate(ReviewOperation.Merge) {
            organizationService.mergeUnresolvedGroups(expectedMembership)
        }
    }

    fun split(selectedHeadIds: Set<String>) {
        val group = uiState.value.activeGroup
        if (group == null) {
            emitStale(ReviewOperation.Split)
            return
        }
        mutate(ReviewOperation.Split) {
            organizationService.splitUnresolvedGroup(
                groupId = group.id,
                selectedHeadIds = selectedHeadIds,
                expectedHeadIds = group.members.mapTo(mutableSetOf()) { it.id },
            )
        }
    }

    fun remove(headIds: Set<String>) {
        val expectedStates = uiState.value.groups.expectedStatesFor(headIds)
        if (expectedStates.size != headIds.size) {
            emitStale(ReviewOperation.Remove)
            return
        }
        mutate(ReviewOperation.Remove) {
            organizationService.removeUnresolvedHeads(expectedStates)
        }
    }

    fun acceptSuggestion() {
        val group = uiState.value.activeGroup
        val characterId = group?.recommendedCharacterId
        if (group == null || characterId == null) {
            emitStale(ReviewOperation.AssignSuggestion)
            return
        }
        val headIds = group.members.mapTo(mutableSetOf()) { it.id }
        val expectedStates = listOf(group).expectedStatesFor(headIds)
        mutate(ReviewOperation.AssignSuggestion) {
            organizationService.assignHeads(expectedStates, characterId)
        }
    }

    fun onNoticeShown() {
        notice.value = null
    }

    private fun mutate(
        operation: ReviewOperation,
        mutation: suspend () -> CharacterMutationResult,
    ) {
        if (isBusy.value) return
        isBusy.value = true
        viewModelScope.launch {
            try {
                notice.value = mutation().toNotice(nextNoticeId(), operation)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                notice.value = ReviewNotice.Failed(nextNoticeId(), operation, error.message)
            } finally {
                isBusy.value = false
            }
        }
    }

    private fun emitStale(operation: ReviewOperation) {
        notice.value = ReviewNotice.Stale(nextNoticeId(), operation)
    }

    private fun nextNoticeId(): Long {
        noticeId += 1
        return noticeId
    }

    private fun CharacterMutationResult.toNotice(id: Long, operation: ReviewOperation): ReviewNotice =
        when (this) {
            is CharacterMutationResult.Changed,
            CharacterMutationResult.Unchanged,
            -> ReviewNotice.Succeeded(id, operation)
            CharacterMutationResult.Stale -> ReviewNotice.Stale(id, operation)
            is CharacterMutationResult.ChangedWithReviewRefreshFailure ->
                ReviewNotice.ReviewRefreshFailed(id, operation, message)
        }

    private data class ReviewContent(
        val groups: List<UnresolvedGroupSummary>,
        val activeGroup: UnresolvedGroupSummary?,
        val emptyState: ReviewEmptyState?,
    )

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}

data class AssignmentCandidate(
    val character: CharacterAlbumSummary,
    val matchPercentage: Int?,
)

data class AssignmentUiState(
    val candidates: List<AssignmentCandidate> = emptyList(),
    val sortOrder: CharacterSortOrder = CharacterSortOrder.Similarity,
    val selectedCharacterId: Long? = null,
    val canUnregister: Boolean = false,
    val isLoading: Boolean = true,
    val isBusy: Boolean = false,
    val notice: AssignmentNotice? = null,
)

sealed interface AssignmentNotice {
    val id: Long

    data class Succeeded(override val id: Long) : AssignmentNotice
    data class ReviewRefreshFailed(override val id: Long, val message: String) : AssignmentNotice
    data class Stale(override val id: Long) : AssignmentNotice
    data class Failed(override val id: Long, val message: String?) : AssignmentNotice
}

class AssignmentViewModel(
    private val headIds: Set<String>,
    albumsRepository: AlbumsRepository,
    private val organizationService: CharacterOrganization,
) : ViewModel() {
    private val overview = albumsRepository.albumsOverview.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = AlbumsOverview.Empty,
    )
    private val sortOrder = MutableStateFlow(CharacterSortOrder.Similarity)
    private val rankings = MutableStateFlow<List<CharacterRanking>>(emptyList())
    private val expectedStates = MutableStateFlow<Map<String, CharacterHeadState>?>(null)
    private val isBusy = MutableStateFlow(false)
    private val notice = MutableStateFlow<AssignmentNotice?>(null)
    private var noticeId = 0L
    private val content = combine(overview, sortOrder, rankings) {
            currentOverview,
            currentSortOrder,
            currentRankings,
        ->
        AssignmentContent(currentOverview, currentSortOrder, currentRankings)
    }
    private val operation = combine(expectedStates, isBusy, notice) {
            states,
            busy,
            currentNotice,
        ->
        AssignmentOperation(states, busy, currentNotice)
    }

    val uiState: StateFlow<AssignmentUiState> = combine(content, operation) {
            currentContent,
            currentOperation,
        ->
        val charactersById = currentContent.overview.characters
            .associateBy(CharacterAlbumSummary::id)
        val candidates = currentContent.rankings.mapNotNull { ranking ->
            charactersById[ranking.characterId]?.let { character ->
                AssignmentCandidate(character, ranking.matchPercentage)
            }
        }
        val characterIds = currentOperation.expectedStates
            ?.values
            ?.map { it.characterId }
            ?.distinct()
            .orEmpty()
        AssignmentUiState(
            candidates = candidates,
            sortOrder = currentContent.sortOrder,
            selectedCharacterId = characterIds.singleOrNull(),
            canUnregister = currentOperation.expectedStates
                ?.values
                ?.any { it.characterId != null } == true,
            isLoading = currentOperation.expectedStates == null,
            isBusy = currentOperation.isBusy,
            notice = currentOperation.notice,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = AssignmentUiState(),
    )

    init {
        viewModelScope.launch {
            expectedStates.value = organizationService.headStates(headIds)
            refreshRankings(CharacterSortOrder.Similarity)
        }
    }

    fun setSortOrder(order: CharacterSortOrder) {
        if (sortOrder.value == order) return
        sortOrder.value = order
        viewModelScope.launch { refreshRankings(order) }
    }

    fun assign(characterId: Long?) {
        mutate {
            val states = expectedStates.value
            if (states == null || states.size != headIds.size) {
                CharacterMutationResult.Stale
            } else {
                organizationService.assignHeads(states, characterId)
            }
        }
    }

    fun createCharacter(name: String) {
        mutate {
            val states = expectedStates.value
            if (states == null || states.size != headIds.size) {
                CharacterMutationResult.Stale
            } else {
                organizationService.createCharacter(name, states)
            }
        }
    }

    fun onNoticeShown() {
        notice.value = null
    }

    private suspend fun refreshRankings(order: CharacterSortOrder) {
        val refreshed = organizationService.rankCharacters(headIds, order)
        if (sortOrder.value == order) rankings.value = refreshed
    }

    private fun mutate(mutation: suspend () -> CharacterMutationResult) {
        if (isBusy.value) return
        isBusy.value = true
        viewModelScope.launch {
            try {
                notice.value = when (val result = mutation()) {
                    is CharacterMutationResult.Changed,
                    CharacterMutationResult.Unchanged,
                    -> AssignmentNotice.Succeeded(nextNoticeId())
                    CharacterMutationResult.Stale -> AssignmentNotice.Stale(nextNoticeId())
                    is CharacterMutationResult.ChangedWithReviewRefreshFailure ->
                        AssignmentNotice.ReviewRefreshFailed(nextNoticeId(), result.message)
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                notice.value = AssignmentNotice.Failed(nextNoticeId(), error.message)
            } finally {
                isBusy.value = false
            }
        }
    }

    private fun nextNoticeId(): Long {
        noticeId += 1
        return noticeId
    }

    private data class AssignmentContent(
        val overview: AlbumsOverview,
        val sortOrder: CharacterSortOrder,
        val rankings: List<CharacterRanking>,
    )

    private data class AssignmentOperation(
        val expectedStates: Map<
            String,
            CharacterHeadState,
        >?,
        val isBusy: Boolean,
        val notice: AssignmentNotice?,
    )

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}

private fun List<UnresolvedGroupSummary>.mostOverlapping(
    anchorHeadIds: Set<String>,
): UnresolvedGroupSummary? {
    if (anchorHeadIds.isEmpty()) return null
    return map { group ->
        group to group.members.count { member -> member.id in anchorHeadIds }
    }.filter { (_, overlap) -> overlap > 0 }
        .maxByOrNull { (_, overlap) -> overlap }
        ?.first
}

private fun Collection<UnresolvedGroupSummary>.expectedStatesFor(
    headIds: Set<String>,
): Map<String, CharacterHeadState> = buildMap {
    this@expectedStatesFor.forEach { group ->
        group.members.forEach { member ->
            if (member.id in headIds) {
                put(member.id, CharacterHeadState(characterId = null, unresolvedGroupId = group.id))
            }
        }
    }
}
