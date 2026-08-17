package com.stratocanvas.animekit.feature.albums

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.analysis.CharacterOrganizationService
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AnalysisStatus
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.PhotoAccessRequestState
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class AlbumsUiState(
    val overview: AlbumsOverview = AlbumsOverview.Empty,
    val unresolvedGroups: List<UnresolvedGroupSummary> = emptyList(),
    val duplicateGroups: List<DuplicateGroupSummary> = emptyList(),
    val mediaStatus: MediaLibraryStatus = MediaLibraryStatus.InitialSyncing,
    val permission: PhotoLibraryAccess = PhotoLibraryAccess.Denied,
    val analysisRun: AnalysisRun? = null,
    val currentPhoto: PhotoAsset? = null,
    val analysisUnresolvedGroups: List<UnresolvedGroupSummary> = emptyList(),
    val analysisCharacters: List<CharacterAlbumSummary> = emptyList(),
    val isAnalysisToolbarVisible: Boolean = false,
    val message: AlbumsMessage? = null,
)

sealed interface AlbumsMessage {
    data class PickerImportFailed(val failureCount: Int) : AlbumsMessage
    data object PickerImportFailedCompletely : AlbumsMessage
    data object CharacterAssignmentFailed : AlbumsMessage
    data object CharacterCreationFailed : AlbumsMessage
    data object AnalysisCancellationFailed : AlbumsMessage
    data object DuplicateDeletionUnavailable : AlbumsMessage
    data object DuplicateDeletionFailed : AlbumsMessage
}

sealed interface AlbumsEffect {
    data object OpenPhotoPicker : AlbumsEffect
    data object OpenAppSettings : AlbumsEffect
    data class RequestPhotoAccess(val permissions: List<String>) : AlbumsEffect
}

class AlbumsViewModel(
    albumsRepository: AlbumsRepository,
    private val photoRepository: AnimeKitRepository,
    private val mediaSourceRepository: MediaSourceRepository,
    private val mediaLibraryCoordinator: MediaLibraryCoordinator,
    private val analysisCoordinator: AnalysisCoordinator,
    characterOrganizationService: CharacterOrganizationService? = null,
    private val characterMutations: CharacterMutations? = characterOrganizationService?.let {
        ServiceCharacterMutations(it)
    },
) : ViewModel() {
    private val permission = MutableStateFlow(mediaSourceRepository.currentAccess())
    private val dismissedAnalysisRunId = MutableStateFlow<String?>(null)
    private val message = MutableStateFlow<AlbumsMessage?>(null)
    private val observedActiveRunIds = MutableStateFlow<Set<String>>(emptySet())
    private val mutableEffects = MutableSharedFlow<AlbumsEffect>(extraBufferCapacity = 1)
    val effects: Flow<AlbumsEffect> = mutableEffects.asSharedFlow()

    private val analysisStatus = analysisCoordinator.status
        .onEach { status ->
            val run = (status as? AnalysisStatus.Current)?.run
            if (run?.isActive == true) {
                observedActiveRunIds.update { runIds -> runIds + run.id }
            }
        }
        .stateIn(
            scope = viewModelScope,
            started = SharingStarted.Eagerly,
            initialValue = AnalysisStatus.Idle,
        )

    private val albumContentState = combine(
        albumsRepository.albumsOverview.onStart { emit(AlbumsOverview.Empty) },
        albumsRepository.unresolvedGroups.onStart { emit(emptyList()) },
        albumsRepository.duplicateGroups.onStart { emit(emptyList()) },
    ) { overview, unresolvedGroups, duplicateGroups ->
        AlbumContentState(overview, unresolvedGroups, duplicateGroups)
    }
    private val libraryState = combine(
        albumContentState,
        mediaLibraryCoordinator.status,
        permission,
        photoRepository.photos.onStart { emit(emptyList()) },
    ) { content, mediaStatus, currentPermission, photos ->
        LibraryState(content, mediaStatus, currentPermission, photos)
    }
    private val analysisState = combine(
        analysisStatus,
        observedActiveRunIds,
        dismissedAnalysisRunId,
        message,
    ) { status, activeRunIds, dismissedRunId, currentMessage ->
        val run = (status as? AnalysisStatus.Current)?.run
        AnalysisState(
            run = run,
            isToolbarVisible = run?.shouldOfferStatus(activeRunIds) == true &&
                run.id != dismissedRunId,
            message = currentMessage,
        )
    }

    val uiState: StateFlow<AlbumsUiState> = combine(
        libraryState,
        analysisState,
    ) { library, analysis ->
        val runId = analysis.run?.id
        AlbumsUiState(
            overview = library.content.overview,
            unresolvedGroups = library.content.unresolvedGroups,
            duplicateGroups = library.content.duplicateGroups,
            mediaStatus = library.mediaStatus,
            permission = library.permission,
            analysisRun = analysis.run,
            currentPhoto = library.photos.firstOrNull { it.id == analysis.run?.currentPhotoId },
            analysisUnresolvedGroups =
                library.content.unresolvedGroups.unresolvedGroupsForAnalysisRun(runId),
            analysisCharacters = library.content.overview.characters.charactersForAnalysisRun(runId),
            isAnalysisToolbarVisible = analysis.isToolbarVisible,
            message = analysis.message,
        )
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = AlbumsUiState(permission = permission.value),
    )

    init {
        viewModelScope.launch {
            mediaLibraryCoordinator.status.collect { permission.value = currentPermission() }
        }
    }

    fun onAddPhotosClicked() {
        mutableEffects.tryEmit(AlbumsEffect.OpenPhotoPicker)
    }

    fun onPhotoAccessClicked(
        requestState: PhotoAccessRequestState = PhotoAccessRequestState.NotRequested,
    ) {
        when (requestState) {
            PhotoAccessRequestState.NotRequested,
            PhotoAccessRequestState.DeniedCanAskAgain,
            -> mutableEffects.tryEmit(
                AlbumsEffect.RequestPhotoAccess(
                    mediaSourceRepository.permissionsForFullAccessRequest(),
                ),
            )

            PhotoAccessRequestState.DeniedPermanently ->
                mutableEffects.tryEmit(AlbumsEffect.OpenAppSettings)
        }
    }

    fun onPickerResult(contentUris: List<String>) {
        if (contentUris.isEmpty()) return
        viewModelScope.launch {
            try {
                val result = mediaLibraryCoordinator.importPickerUris(contentUris)
                if (result.failures.isNotEmpty()) {
                    message.value = if (result.importedCount == 0) {
                        AlbumsMessage.PickerImportFailedCompletely
                    } else {
                        AlbumsMessage.PickerImportFailed(result.failures.size)
                    }
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                message.value = AlbumsMessage.PickerImportFailedCompletely
            }
        }
    }

    fun onPermissionResult() {
        permission.value = currentPermission()
        mediaLibraryCoordinator.requestRefresh()
    }

    fun onResume() {
        val currentPermission = currentPermission()
        if (permission.value != currentPermission) {
            permission.value = currentPermission
            mediaLibraryCoordinator.requestRefresh()
        }
    }

    fun onRetryMediaSync() {
        mediaLibraryCoordinator.requestRefresh()
    }

    fun onDismissAnalysisToolbar() {
        dismissedAnalysisRunId.value = uiState.value.analysisRun?.id
    }

    fun onCancelAnalysis() {
        viewModelScope.launch {
            try {
                analysisCoordinator.cancel()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                message.value = AlbumsMessage.AnalysisCancellationFailed
            }
        }
    }

    fun onMessageShown() {
        message.value = null
    }

    fun onAssignUnresolvedGroup(
        groupId: String,
        characterId: Long,
        onSuccess: () -> Unit = {},
    ) {
        val mutations = characterMutations
        if (mutations == null) {
            message.value = AlbumsMessage.CharacterAssignmentFailed
            return
        }
        viewModelScope.launch {
            try {
                mutations.assignToCharacter(groupId, characterId)
                onSuccess()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                message.value = AlbumsMessage.CharacterAssignmentFailed
            }
        }
    }

    fun onCreateCharacter(
        groupId: String,
        label: String,
        onSuccess: () -> Unit = {},
    ) {
        val mutations = characterMutations
        if (mutations == null) {
            message.value = AlbumsMessage.CharacterCreationFailed
            return
        }
        viewModelScope.launch {
            try {
                mutations.createCharacter(groupId, label)
                onSuccess()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                message.value = AlbumsMessage.CharacterCreationFailed
            }
        }
    }

    fun onDuplicateDeletionUnavailable() {
        message.value = AlbumsMessage.DuplicateDeletionUnavailable
    }

    fun onOriginalDeletionUnavailable() {
        onDuplicateDeletionUnavailable()
    }

    fun onDuplicateDeletionConfirmed(photoIds: List<String>) {
        onOriginalDeletionConfirmed(photoIds)
    }

    fun onOriginalDeletionConfirmed(photoIds: List<String>) {
        viewModelScope.launch {
            try {
                photoRepository.updateAvailability(
                    photoIds.associateWith { PhotoAvailability.Missing },
                )
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                message.value = AlbumsMessage.DuplicateDeletionFailed
            }
        }
    }

    fun onPhotoAvailabilityChanged(photoId: String, availability: PhotoAvailability) {
        viewModelScope.launch {
            photoRepository.updateAvailability(mapOf(photoId to availability))
        }
    }

    private fun currentPermission(): PhotoLibraryAccess = mediaSourceRepository.currentAccess()

    private data class AlbumContentState(
        val overview: AlbumsOverview,
        val unresolvedGroups: List<UnresolvedGroupSummary>,
        val duplicateGroups: List<DuplicateGroupSummary>,
    )

    private data class LibraryState(
        val content: AlbumContentState,
        val mediaStatus: MediaLibraryStatus,
        val permission: PhotoLibraryAccess,
        val photos: List<PhotoAsset>,
    )

    private data class AnalysisState(
        val run: AnalysisRun?,
        val isToolbarVisible: Boolean,
        val message: AlbumsMessage?,
    )

    private companion object {
        const val STOP_TIMEOUT_MILLIS = 5_000L
    }
}

interface CharacterMutations {
    suspend fun assignToCharacter(groupId: String, characterId: Long)

    suspend fun createCharacter(groupId: String, label: String)
}

private class ServiceCharacterMutations(
    private val service: CharacterOrganizationService,
) : CharacterMutations {
    override suspend fun assignToCharacter(groupId: String, characterId: Long) {
        val headIds = service.unresolvedGroupHeadIds(groupId)
        service.assignHeads(service.headStates(headIds), characterId)
    }

    override suspend fun createCharacter(groupId: String, label: String) {
        val headIds = service.unresolvedGroupHeadIds(groupId)
        service.createCharacter(label, service.headStates(headIds))
    }
}

private fun AnalysisRun.shouldOfferStatus(observedActiveRunIds: Set<String>): Boolean = when (state) {
    AnalysisRunState.Queued,
    AnalysisRunState.Running,
    AnalysisRunState.Retrying,
    -> true

    AnalysisRunState.Completed,
    AnalysisRunState.Failed,
    AnalysisRunState.Cancelled,
    -> id in observedActiveRunIds && totalPhotos > 0 && processedPhotos > 0
}

private fun List<UnresolvedGroupSummary>.unresolvedGroupsForAnalysisRun(
    runId: String?,
): List<UnresolvedGroupSummary> {
    if (runId == null) return emptyList()
    return mapNotNull { group ->
        val members = group.members.filter { member -> member.photo.analysisRunId == runId }
        if (members.isEmpty()) {
            null
        } else {
            group.copy(
                representative = group.representative.takeIf { representative ->
                    members.any { member -> member.id == representative.id }
                } ?: members.first(),
                members = members,
            )
        }
    }
}

private fun List<CharacterAlbumSummary>.charactersForAnalysisRun(
    runId: String?,
): List<CharacterAlbumSummary> {
    if (runId == null) return emptyList()
    return mapNotNull { character ->
        val heads = character.heads.filter { head -> head.photo.analysisRunId == runId }
        val representative = heads.firstOrNull() ?: return@mapNotNull null
        character.copy(
            photos = heads.map { head -> head.photo }.distinctBy(PhotoAsset::id),
            representativePhoto = representative.photo,
            representativeHeadBounds = representative.bounds,
            heads = heads,
        )
    }
}
