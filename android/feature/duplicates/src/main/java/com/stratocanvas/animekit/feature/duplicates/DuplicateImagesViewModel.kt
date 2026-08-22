package com.stratocanvas.animekit.feature.duplicates

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.analysis.DuplicateScanCoordinator
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.MediaDeletionRequest
import com.stratocanvas.animekit.core.media.hasMediaStoreIdentity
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

class DuplicateImagesViewModel(
    albumsRepository: AlbumsRepository,
    private val scanCoordinator: DuplicateScanCoordinator,
) : ViewModel() {
    private val confirmation = MutableStateFlow<DuplicateConfirmation?>(null)
    private val activeDeletionRequest = MutableStateFlow<MediaDeletionRequest?>(null)
    private val notice = MutableStateFlow<DuplicateImagesNotice?>(null)
    private val effectsFlow = MutableSharedFlow<DuplicateImagesEffect>(extraBufferCapacity = 1)
    private var noticeId = 0L

    val effects: SharedFlow<DuplicateImagesEffect> = effectsFlow.asSharedFlow()

    val uiState: StateFlow<DuplicateImagesUiState> = combine(
        albumsRepository.duplicateGroups,
        scanCoordinator.state,
        confirmation,
        activeDeletionRequest,
        notice,
    ) { groups, scanState, currentConfirmation, deletionRequest, currentNotice ->
        DuplicateImagesUiState(
            groups = groups,
            scanState = scanState,
            confirmation = currentConfirmation,
            activeDeletionRequest = deletionRequest,
            notice = currentNotice,
            isInitialLoading = groups.isEmpty() &&
                (scanState is DuplicateScanState.Idle ||
                    scanState is DuplicateScanState.Scanning),
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = DuplicateImagesUiState(isInitialLoading = true),
    )

    init {
        refresh()
    }

    fun refresh() {
        if (activeDeletionRequest.value != null) return
        viewModelScope.launch {
            try {
                scanCoordinator.requestScan()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                notice.value = DuplicateImagesNotice.ScanFailed(nextNoticeId())
            }
        }
    }

    fun openPhoto(groupId: String, photoId: String) {
        val group = group(groupId) ?: return
        val anchors = group.orderedPhotos.map { photo -> photo.id }.distinct().sorted()
        if (anchors.size < 2 || photoId !in anchors) return
        effectsFlow.tryEmit(
            DuplicateImagesEffect.OpenComparison(
                groupId = group.id,
                anchorPhotoIds = anchors,
                initialPhotoId = photoId,
            ),
        )
    }

    fun requestRecommendedMerge(groupId: String) {
        val group = group(groupId) ?: return
        val keeperId = group.recommendedKeeper?.id ?: return
        if (!group.canDeleteOriginals) return
        if (activeDeletionRequest.value != null) return
        confirmation.value = DuplicateConfirmation(
            groupId = group.id,
            keeperId = keeperId,
            expectedPhotoIds = group.orderedPhotos.map { photo -> photo.id }.toSet(),
        )
    }

    fun dismissConfirmation(groupId: String? = null) {
        if (groupId != null && confirmation.value?.groupId != groupId) return
        confirmation.value = null
    }

    fun confirmDeletion() {
        val target = confirmation.value ?: return
        val group = group(target.groupId)
        confirmation.value = null
        val currentIds = group?.orderedPhotos?.map { photo -> photo.id }?.toSet()
        if (
            group == null ||
            !group.canDeleteOriginals ||
            currentIds != target.expectedPhotoIds ||
            group.orderedPhotos.none { photo -> photo.id == target.keeperId } ||
            group.orderedPhotos.any { photo -> !photo.hasMediaStoreIdentity() }
        ) {
            notice.value = DuplicateImagesNotice.StaleGroup(nextNoticeId())
            refresh()
            return
        }
        if (activeDeletionRequest.value != null) return
        val photoIds = group.orderedPhotos
            .map { photo -> photo.id }
            .filter { photoId -> photoId != target.keeperId }
        if (photoIds.isEmpty()) return
        val request = MediaDeletionRequest(
            requestId = UUID.randomUUID().toString(),
            photoIds = photoIds,
        )
        activeDeletionRequest.value = request
        effectsFlow.tryEmit(DuplicateImagesEffect.RequestDeletion(request))
    }

    fun onDeletionOutcome(outcome: MediaDeletionOutcome): Boolean {
        val active = activeDeletionRequest.value ?: return false
        if (outcome.requestId != active.requestId) return false
        activeDeletionRequest.value = null
        notice.value = when (outcome) {
            is MediaDeletionOutcome.Failed ->
                DuplicateImagesNotice.DeletionFailed(nextNoticeId())
            is MediaDeletionOutcome.PartialSuccess ->
                DuplicateImagesNotice.PartialDeletion(nextNoticeId())
            is MediaDeletionOutcome.Approved,
            is MediaDeletionOutcome.Cancelled,
            -> null
        }
        if (
            outcome is MediaDeletionOutcome.Approved ||
            outcome is MediaDeletionOutcome.PartialSuccess
        ) {
            refresh()
        }
        return true
    }

    fun onNoticeShown() {
        notice.value = null
    }

    private fun group(groupId: String): DuplicateGroupSummary? =
        uiState.value.groups.firstOrNull { group -> group.id == groupId }

    private fun nextNoticeId(): Long {
        noticeId += 1
        return noticeId
    }

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}

data class DuplicateImagesUiState(
    val groups: List<DuplicateGroupSummary> = emptyList(),
    val scanState: DuplicateScanState = DuplicateScanState.Idle,
    val confirmation: DuplicateConfirmation? = null,
    val activeDeletionRequest: MediaDeletionRequest? = null,
    val notice: DuplicateImagesNotice? = null,
    val isInitialLoading: Boolean = false,
) {
    val isRefreshing: Boolean
        get() = scanState is DuplicateScanState.Scanning && groups.isNotEmpty()

    val showEmpty: Boolean
        get() = groups.isEmpty() && scanState is DuplicateScanState.Ready

    val showError: Boolean
        get() = groups.isEmpty() && scanState is DuplicateScanState.Failed
}

data class DuplicateConfirmation(
    val groupId: String,
    val keeperId: String,
    val expectedPhotoIds: Set<String>,
)

sealed interface DuplicateImagesNotice {
    val id: Long

    data class ScanFailed(override val id: Long) : DuplicateImagesNotice

    data class StaleGroup(override val id: Long) : DuplicateImagesNotice

    data class DeletionFailed(override val id: Long) : DuplicateImagesNotice

    data class PartialDeletion(override val id: Long) : DuplicateImagesNotice
}

sealed interface DuplicateImagesEffect {
    data class OpenComparison(
        val groupId: String,
        val anchorPhotoIds: List<String>,
        val initialPhotoId: String,
    ) : DuplicateImagesEffect

    data class RequestDeletion(val request: MediaDeletionRequest) : DuplicateImagesEffect

}
