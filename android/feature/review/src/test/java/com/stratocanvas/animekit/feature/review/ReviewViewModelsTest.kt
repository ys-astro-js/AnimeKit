package com.stratocanvas.animekit.feature.review

import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.CharacterRanking
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ReviewViewModelsTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setMainDispatcher() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun resetMainDispatcher() {
        Dispatchers.resetMain()
    }

    @Test
    fun detailAnchorTracksTheGroupWithTheLargestRemainingOverlap() = runTest(dispatcher) {
        val repository = FakeReviewAlbumsRepository()
        repository.unresolvedGroups.value = listOf(
            group("group-a", "head-1", "head-2"),
            group("group-b", "head-3"),
        )
        val viewModel = ReviewViewModel(
            albumsRepository = repository,
            organizationService = FakeReviewOrganization(),
            anchorHeadIds = setOf("head-1", "head-2", "head-3"),
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()
        assertEquals("group-a", viewModel.uiState.value.activeGroup?.id)

        repository.unresolvedGroups.value = listOf(
            group("group-a", "head-1"),
            group("group-b", "head-2", "head-3"),
        )
        advanceUntilIdle()

        assertEquals("group-b", viewModel.uiState.value.activeGroup?.id)
    }

    @Test
    fun assignmentKeepsStaleResultVisibleAndUsesInitialHeadSnapshot() = runTest(dispatcher) {
        val repository = FakeReviewAlbumsRepository().apply {
            albumsOverview.value = AlbumsOverview(
                characters = listOf(character(8, "아냐")),
                unresolvedGroupCount = 0,
                duplicateGroupCount = 0,
            )
        }
        val organization = FakeReviewOrganization().apply {
            states = mapOf("head-1" to CharacterHeadState(7, null))
            rankings = listOf(CharacterRanking(8, "아냐", 93))
            mutationResult = CharacterMutationResult.Stale
        }
        val viewModel = AssignmentViewModel(setOf("head-1"), repository, organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        assertEquals(7L, viewModel.uiState.value.selectedCharacterId)
        assertEquals(93, viewModel.uiState.value.candidates.single().matchPercentage)

        organization.states = mapOf("head-1" to CharacterHeadState(9, null))
        viewModel.assign(8)
        advanceUntilIdle()

        assertEquals(7L, organization.lastExpectedStates["head-1"]?.characterId)
        assertTrue(viewModel.uiState.value.notice is AssignmentNotice.Stale)
    }

    @Test
    fun refreshFailureIsNotCollapsedIntoSuccess() = runTest(dispatcher) {
        val repository = FakeReviewAlbumsRepository()
        val organization = FakeReviewOrganization().apply {
            states = mapOf("head-1" to CharacterHeadState(null, "group-a"))
            mutationResult = CharacterMutationResult.ChangedWithReviewRefreshFailure(
                changedHeadIds = setOf("head-1"),
                characterId = 8,
                message = "refresh failed",
            )
        }
        val viewModel = AssignmentViewModel(setOf("head-1"), repository, organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        viewModel.createCharacter("아냐")
        advanceUntilIdle()

        val notice = viewModel.uiState.value.notice
        assertTrue(notice is AssignmentNotice.ReviewRefreshFailed)
        notice as AssignmentNotice.ReviewRefreshFailed
        assertEquals("refresh failed", notice.message)
    }

    @Test
    fun reviewMutationsUseTheRelationshipShownOnScreen() = runTest(dispatcher) {
        val repository = FakeReviewAlbumsRepository().apply {
            unresolvedGroups.value = listOf(
                group("group-a", "head-1", recommendedCharacterId = 8),
            )
        }
        val organization = FakeReviewOrganization().apply {
            states = mapOf("head-1" to CharacterHeadState(9, null))
        }
        val viewModel = ReviewViewModel(
            albumsRepository = repository,
            organizationService = organization,
            anchorHeadIds = setOf("head-1"),
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        viewModel.acceptSuggestion()
        advanceUntilIdle()

        assertEquals(CharacterHeadState(null, "group-a"), organization.lastExpectedStates["head-1"])

        viewModel.remove(setOf("head-1"))
        advanceUntilIdle()

        assertEquals(CharacterHeadState(null, "group-a"), organization.lastExpectedStates["head-1"])
    }

    @Test
    fun activeAnalysisKeepsAnEmptyReviewInLoadingState() = runTest(dispatcher) {
        val latestRun = MutableStateFlow<AnalysisRun?>(analysisRun(AnalysisRunState.Running))
        val viewModel = ReviewViewModel(
            albumsRepository = FakeReviewAlbumsRepository(),
            organizationService = FakeReviewOrganization(),
            latestAnalysisRun = latestRun,
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        assertEquals(ReviewEmptyState.Loading, viewModel.uiState.value.emptyState)

        latestRun.value = analysisRun(AnalysisRunState.Completed)
        advanceUntilIdle()

        assertEquals(ReviewEmptyState.Empty, viewModel.uiState.value.emptyState)
    }

    @Test
    fun staleRankingCompletionCannotReplaceTheSelectedSortOrder() = runTest(dispatcher) {
        val repository = FakeReviewAlbumsRepository().apply {
            albumsOverview.value = AlbumsOverview(
                characters = listOf(character(1, "첫째"), character(2, "둘째")),
                unresolvedGroupCount = 0,
                duplicateGroupCount = 0,
            )
        }
        val similarity = CompletableDeferred<List<CharacterRanking>>()
        val alphabetical = CompletableDeferred<List<CharacterRanking>>()
        val organization = FakeReviewOrganization().apply {
            states = mapOf("head-1" to CharacterHeadState(null, "group-a"))
            rankingResults[CharacterSortOrder.Similarity] = similarity
            rankingResults[CharacterSortOrder.Alphabetical] = alphabetical
        }
        val viewModel = AssignmentViewModel(setOf("head-1"), repository, organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        viewModel.setSortOrder(CharacterSortOrder.Alphabetical)
        advanceUntilIdle()
        alphabetical.complete(
            listOf(CharacterRanking(2, "둘째", null), CharacterRanking(1, "첫째", null)),
        )
        advanceUntilIdle()
        similarity.complete(
            listOf(CharacterRanking(1, "첫째", 99), CharacterRanking(2, "둘째", 50)),
        )
        advanceUntilIdle()

        assertEquals(CharacterSortOrder.Alphabetical, viewModel.uiState.value.sortOrder)
        assertEquals(listOf(2L, 1L), viewModel.uiState.value.candidates.map { it.character.id })
    }
}

private class FakeReviewAlbumsRepository : AlbumsRepository {
    override val albumsOverview = MutableStateFlow(AlbumsOverview.Empty)
    override val unresolvedGroups = MutableStateFlow<List<UnresolvedGroupSummary>>(emptyList())
    override val duplicateGroups = MutableStateFlow<List<DuplicateGroupSummary>>(emptyList())
}

private class FakeReviewOrganization : CharacterOrganization {
    var states: Map<String, CharacterHeadState> = emptyMap()
    var rankings: List<CharacterRanking> = emptyList()
    var mutationResult: CharacterMutationResult = CharacterMutationResult.Unchanged
    var lastExpectedStates: Map<String, CharacterHeadState> = emptyMap()
    val rankingResults = mutableMapOf<
        CharacterSortOrder,
        CompletableDeferred<List<CharacterRanking>>,
    >()

    override suspend fun headStates(headIds: Set<String>): Map<String, CharacterHeadState> = states

    override suspend fun hasUnresolvedHeads(): Boolean = false

    override suspend fun unresolvedGroupHeadIds(groupId: String): Set<String> = emptySet()

    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
    ): CharacterMutationResult {
        lastExpectedStates = expectedAssignments
        return mutationResult
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult {
        lastExpectedStates = expectedAssignments
        return mutationResult
    }

    override suspend fun renameCharacter(
        characterId: Long,
        name: String,
    ): CharacterMutationResult = mutationResult

    override suspend fun deleteCharacter(characterId: Long): CharacterMutationResult = mutationResult

    override suspend fun mergeUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
    ): CharacterMutationResult = mutationResult

    override suspend fun splitUnresolvedGroup(
        groupId: String,
        selectedHeadIds: Set<String>,
        expectedHeadIds: Set<String>,
    ): CharacterMutationResult = mutationResult

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult {
        lastExpectedStates = expectedAssignments
        return mutationResult
    }

    override suspend fun rankCharacters(
        headIds: Set<String>,
        order: CharacterSortOrder,
    ): List<CharacterRanking> = rankingResults[order]?.await() ?: rankings
}

private fun character(id: Long, name: String) = CharacterAlbumSummary(
    id = id,
    name = name,
    photos = emptyList(),
    representativePhoto = null,
    representativeHeadBounds = null,
)

private fun group(
    id: String,
    vararg headIds: String,
    recommendedCharacterId: Long? = null,
): UnresolvedGroupSummary {
    val members = headIds.map { headId ->
        AlbumHeadSummary(
            id = headId,
            photo = photo("photo-$headId"),
            bounds = HeadBounds(0f, 0f, 1f, 1f),
        )
    }
    return UnresolvedGroupSummary(
        id = id,
        representative = members.first(),
        members = members,
        recommendedCharacterId = recommendedCharacterId,
    )
}

private fun photo(id: String) = PhotoAsset(
    id = id,
    contentUri = "content://$id",
    origin = PhotoOrigin.PhotoPicker,
    mediaStoreVolume = null,
    mediaStoreId = null,
    displayName = null,
    mimeType = "image/jpeg",
    width = 100,
    height = 100,
    sizeBytes = 1,
    dateAddedMillis = 1,
    dateModifiedMillis = 1,
)

private fun analysisRun(state: AnalysisRunState) = AnalysisRun(
    id = "run-1",
    revision = "revision-1",
    state = state,
    createdAtMillis = 1,
    startedAtMillis = 1,
    finishedAtMillis = if (state == AnalysisRunState.Completed) 2 else null,
    totalPhotos = 1,
    succeededPhotos = if (state == AnalysisRunState.Completed) 1 else 0,
    failedPhotos = 0,
    currentPhotoId = null,
    lastFailureKind = null,
    lastError = null,
    affectedCharacterIds = emptySet(),
)
