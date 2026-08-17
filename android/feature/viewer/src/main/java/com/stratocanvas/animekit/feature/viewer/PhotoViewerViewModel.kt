package com.stratocanvas.animekit.feature.viewer

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerRepository
import com.stratocanvas.animekit.core.domain.PhotoViewerSnapshot
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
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
    private val isBusy = MutableStateFlow(false)
    private val notice = MutableStateFlow<PhotoViewerNotice?>(null)
    private val effectsFlow = MutableSharedFlow<PhotoViewerEffect>(extraBufferCapacity = 1)
    private var noticeId = 0L

    val effects: SharedFlow<PhotoViewerEffect> = effectsFlow.asSharedFlow()

    val uiState: StateFlow<PhotoViewerUiState> = combine(
        repository.observe(source),
        isBusy,
        notice,
    ) { snapshot, busy, currentNotice ->
        PhotoViewerUiState(
            snapshot = snapshot,
            isLoading = false,
            isBusy = busy,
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
        if (isBusy.value) return
        mutate {
            when (item.removeAction) {
                PhotoViewerRemoveAction.RemoveFromAlbum -> removeFromAlbum(item)
                PhotoViewerRemoveAction.RemoveFromReview -> removeFromReview(item)
            }
        }
    }

    fun reanalyze(itemId: String) {
        val item = item(itemId) ?: return
        val snapshot = uiState.value.snapshot ?: return
        if (snapshot.analysisIsActive || isBusy.value) return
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
        if (!item.canDeleteOriginal) return
        effectsFlow.tryEmit(PhotoViewerEffect.RequestOriginalDeletion(listOf(item.photo.id)))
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

    private fun mutate(block: suspend () -> PhotoViewerNotice?) {
        if (isBusy.value) return
        isBusy.value = true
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
                isBusy.value = false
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
}

sealed interface PhotoViewerEffect {
    data object Close : PhotoViewerEffect

    data class OpenAssignment(
        val headIds: List<String>,
        val source: PhotoViewerSourceKey,
    ) : PhotoViewerEffect

    data class RequestOriginalDeletion(val photoIds: List<String>) : PhotoViewerEffect
}
