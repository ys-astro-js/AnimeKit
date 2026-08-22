package com.stratocanvas.animekit.feature.viewer

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.MediaDeletionRequest
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerMode
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerRepository
import com.stratocanvas.animekit.core.domain.PhotoViewerSnapshot
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

class PhotoViewerViewModel(
    private val source: PhotoViewerSourceKey,
    repository: PhotoViewerRepository,
    private val organizationService: CharacterOrganization,
    private val analysisCoordinator: AnalysisCoordinator,
) : ViewModel() {
    private val mutationInProgress = MutableStateFlow(false)
    private val activeDeletionRequest = MutableStateFlow<MediaDeletionRequest?>(null)
    private val notice = MutableStateFlow<PhotoViewerNotice?>(null)
    private val effectsFlow = MutableSharedFlow<PhotoViewerEffect>(extraBufferCapacity = 1)
    private var noticeId = 0L

    val effects: SharedFlow<PhotoViewerEffect> = effectsFlow.asSharedFlow()

    val uiState: StateFlow<PhotoViewerUiState> = combine(
        repository.observe(source),
        mutationInProgress,
        activeDeletionRequest,
        notice,
    ) { snapshot, isMutating, deletionRequest, currentNotice ->
        PhotoViewerUiState(
            snapshot = snapshot,
            isLoading = false,
            isBusy = isMutating || deletionRequest != null,
            notice = currentNotice,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = PhotoViewerUiState(),
    )

    fun changeCharacter(itemId: String) {
        val item = item(itemId) ?: return
        if (item.actionHeadIds.isEmpty()) return
        effectsFlow.tryEmit(PhotoViewerEffect.OpenAssignment(item.actionHeadIds, source))
    }

    fun remove(itemId: String) {
        val item = item(itemId) ?: return
        if (item.removeAction == null || uiState.value.isBusy) return
        mutate {
            when (item.removeAction) {
                PhotoViewerRemoveAction.RemoveFromAlbum -> removeFromAlbum(item)
                PhotoViewerRemoveAction.RemoveFromReview -> removeFromReview(item)
                null -> null
            }
        }
    }

    fun reanalyze(itemId: String) {
        val item = item(itemId) ?: return
        val snapshot = uiState.value.snapshot ?: return
        if (snapshot.analysisIsActive || uiState.value.isBusy) return
        mutate {
            when (val result = analysisCoordinator.requestReanalysis(item.photo.id)) {
                is ReanalysisRequestResult.Enqueued -> {
                    effectsFlow.tryEmit(PhotoViewerEffect.Close)
                    null
                }
                ReanalysisRequestResult.AnalysisAlreadyActive -> PhotoViewerNotice.Failed(
                    id = nextNoticeId(),
                    kind = PhotoViewerFailureKind.Reanalysis,
                    message = null,
                )
                ReanalysisRequestResult.PhotoMissing -> PhotoViewerNotice.Failed(
                    id = nextNoticeId(),
                    kind = PhotoViewerFailureKind.MissingOriginal,
                    message = null,
                )
                ReanalysisRequestResult.PhotoUnavailable -> PhotoViewerNotice.Failed(
                    id = nextNoticeId(),
                    kind = PhotoViewerFailureKind.SourceAccess,
                    message = null,
                )
            }
        }
    }

    fun deleteOriginal(itemId: String) {
        val item = item(itemId) ?: return
        if (!item.canDeleteOriginal || uiState.value.isBusy) return
        requestDeletion(
            MediaDeletionRequest(UUID.randomUUID().toString(), listOf(item.photo.id)),
        )
    }

    fun keepCurrent(itemId: String) {
        val snapshot = uiState.value.snapshot ?: return
        if (snapshot.mode != PhotoViewerMode.DuplicateComparison) return
        val item = item(itemId) ?: return
        if (!item.canKeepAsDuplicateKeeper || uiState.value.isBusy) return
        val photoIds = snapshot.items.map { current -> current.photo.id }
            .filter { photoId -> photoId != item.photo.id }
        if (photoIds.isEmpty()) return
        requestDeletion(MediaDeletionRequest(UUID.randomUUID().toString(), photoIds))
    }

    fun onDeletionOutcome(outcome: MediaDeletionOutcome): Boolean {
        val active = activeDeletionRequest.value ?: return false
        if (active.requestId != outcome.requestId) return false
        activeDeletionRequest.value = null
        notice.value = when (outcome) {
            is MediaDeletionOutcome.Failed -> PhotoViewerNotice.Failed(
                id = nextNoticeId(),
                kind = PhotoViewerFailureKind.Deletion,
                message = null,
            )
            is MediaDeletionOutcome.PartialSuccess -> PhotoViewerNotice.Failed(
                id = nextNoticeId(),
                kind = PhotoViewerFailureKind.PartialDeletion,
                message = null,
            )
            is MediaDeletionOutcome.Approved,
            is MediaDeletionOutcome.Cancelled,
            -> null
        }
        return true
    }

    fun onDecodeFailed() {
        notice.value = PhotoViewerNotice.Failed(
            id = nextNoticeId(),
            kind = PhotoViewerFailureKind.Decode,
            message = null,
        )
    }

    fun onNoticeShown() {
        notice.value = null
    }

    private suspend fun removeFromAlbum(item: PhotoViewerItem): PhotoViewerNotice? {
        val characterId = item.highlightedCharacterId ?: return PhotoViewerNotice.Failed(
            id = nextNoticeId(),
            kind = PhotoViewerFailureKind.Mutation,
            message = null,
        )
        val expectedStates = item.actionHeadIds.associateWith { headId ->
            CharacterHeadState(characterId = characterId, unresolvedGroupId = null)
        }
        return organizationService.assignHeads(expectedStates, targetCharacterId = null)
            .toNotice()
    }

    private suspend fun removeFromReview(item: PhotoViewerItem): PhotoViewerNotice? {
        val expectedStates = organizationService.headStates(item.actionHeadIds.toSet())
        if (expectedStates.keys != item.actionHeadIds.toSet()) {
            return PhotoViewerNotice.Stale(nextNoticeId())
        }
        return organizationService.removeUnresolvedHeads(expectedStates).toNotice()
    }

    private fun item(itemId: String): PhotoViewerItem? =
        uiState.value.snapshot?.items?.firstOrNull { item -> item.id == itemId }

    private fun requestDeletion(request: MediaDeletionRequest) {
        if (activeDeletionRequest.value != null) return
        activeDeletionRequest.value = request
        if (!effectsFlow.tryEmit(PhotoViewerEffect.RequestOriginalDeletion(request))) {
            activeDeletionRequest.value = null
        }
    }

    private fun mutate(block: suspend () -> PhotoViewerNotice?) {
        if (uiState.value.isBusy) return
        mutationInProgress.value = true
        viewModelScope.launch {
            try {
                notice.value = block()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                notice.value = PhotoViewerNotice.Failed(
                    id = nextNoticeId(),
                    kind = PhotoViewerFailureKind.Mutation,
                    message = error.message,
                )
            } finally {
                mutationInProgress.value = false
            }
        }
    }

    private fun CharacterMutationResult.toNotice(): PhotoViewerNotice? = when (this) {
        is CharacterMutationResult.Changed,
        CharacterMutationResult.Unchanged,
        -> null
        CharacterMutationResult.Stale -> PhotoViewerNotice.Stale(nextNoticeId())
        is CharacterMutationResult.ChangedWithReviewRefreshFailure ->
            PhotoViewerNotice.ReviewRefreshFailed(nextNoticeId(), message)
    }

    private fun nextNoticeId(): Long {
        noticeId += 1
        return noticeId
    }

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}

data class PhotoViewerUiState(
    val snapshot: PhotoViewerSnapshot? = null,
    val isLoading: Boolean = true,
    val isBusy: Boolean = false,
    val notice: PhotoViewerNotice? = null,
)

sealed interface PhotoViewerNotice {
    val id: Long

    data class Stale(override val id: Long) : PhotoViewerNotice

    data class ReviewRefreshFailed(
        override val id: Long,
        val message: String,
    ) : PhotoViewerNotice

    data class Failed(
        override val id: Long,
        val kind: PhotoViewerFailureKind,
        val message: String?,
    ) : PhotoViewerNotice
}

enum class PhotoViewerFailureKind {
    SourceAccess,
    MissingOriginal,
    Decode,
    Reanalysis,
    Mutation,
    Deletion,
    PartialDeletion,
}

sealed interface PhotoViewerEffect {
    data object Close : PhotoViewerEffect

    data class OpenAssignment(
        val headIds: List<String>,
        val source: PhotoViewerSourceKey,
    ) : PhotoViewerEffect

    data class RequestOriginalDeletion(val request: MediaDeletionRequest) : PhotoViewerEffect
}
