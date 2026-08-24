package com.stratocanvas.animekit

import android.content.Intent
import android.content.Context
import android.content.ContextWrapper
import android.net.Uri
import android.provider.Settings
import android.app.Activity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts.CreateDocument
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.activity.result.contract.ActivityResultContracts.StartIntentSenderForResult
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.core.content.edit
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import androidx.navigation3.ui.LocalNavAnimatedContentScope
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformMotion
import com.stratocanvas.animekit.core.designsystem.AnimeKitSharedTransitionProvider
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoViewerAnnotationHead
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerSnapshot
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.feature.albums.AlbumsScreen
import com.stratocanvas.animekit.feature.albums.AlbumsEffect
import com.stratocanvas.animekit.feature.albums.AlbumsUiState
import com.stratocanvas.animekit.feature.albums.AlbumsViewModel
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.MediaDeletionFailureKind
import com.stratocanvas.animekit.core.domain.MediaDeletionRequest
import com.stratocanvas.animekit.core.media.photoAccessRequestState
import com.stratocanvas.animekit.core.media.createMediaStoreDeleteRequest
import com.stratocanvas.animekit.core.media.MediaDeletionFailureReason
import com.stratocanvas.animekit.core.media.MediaDeletionSession
import com.stratocanvas.animekit.core.media.MediaDeletionStateMachine
import com.stratocanvas.animekit.core.media.hasMediaStoreIdentity
import com.stratocanvas.animekit.feature.albums.CharacterDetailScreen
import com.stratocanvas.animekit.feature.albums.CharacterDetailUiState
import com.stratocanvas.animekit.feature.albums.CharacterDetailViewModel
import com.stratocanvas.animekit.feature.analysis.AnalysisStatusScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisUnresolvedClusterScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesEffect
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesUiState
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesViewModel
import com.stratocanvas.animekit.feature.review.CharacterAssignmentScreen
import com.stratocanvas.animekit.feature.review.AssignmentCandidate
import com.stratocanvas.animekit.feature.review.AssignmentUiState
import com.stratocanvas.animekit.feature.review.AssignmentViewModel
import com.stratocanvas.animekit.feature.review.NewCharacterScreen
import com.stratocanvas.animekit.feature.review.ReviewEmptyState
import com.stratocanvas.animekit.feature.review.ReviewUiState
import com.stratocanvas.animekit.feature.review.ReviewViewModel
import com.stratocanvas.animekit.feature.review.UnresolvedClusterScreen
import com.stratocanvas.animekit.feature.review.UnresolvedScreen
import com.stratocanvas.animekit.feature.settings.SettingsEffect
import com.stratocanvas.animekit.feature.settings.SettingsScreen
import com.stratocanvas.animekit.feature.settings.SettingsUiState
import com.stratocanvas.animekit.feature.settings.SettingsViewModel
import com.stratocanvas.animekit.feature.viewer.PhotoViewerEffect
import com.stratocanvas.animekit.feature.viewer.PhotoViewerScreen
import com.stratocanvas.animekit.feature.viewer.PhotoViewerUiState
import com.stratocanvas.animekit.feature.viewer.PhotoViewerViewModel
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.BottomSheetSceneStrategy
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentPurpose
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.PhotoViewerSource
import com.stratocanvas.animekit.navigation.toDomain
import com.stratocanvas.animekit.navigation.SettingsRoute
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute
import com.stratocanvas.animekit.navigation.rememberMaterialNavigationTransitions
import kotlinx.coroutines.flow.collect

@Composable
fun AnimeKitApp(appContainer: AppContainer) {
    val context = LocalContext.current
    val photoAccessRequestPreferences = remember(context) {
        context.getSharedPreferences(PHOTO_ACCESS_REQUEST_PREFERENCES, Context.MODE_PRIVATE)
    }
    val albumsViewModel: AlbumsViewModel = viewModel(
        factory = viewModelFactory {
            initializer {
                AlbumsViewModel(
                    albumsRepository = appContainer.repository,
                    photoRepository = appContainer.repository,
                    mediaSourceRepository = appContainer.mediaSourceRepository,
                    mediaLibraryCoordinator = appContainer.mediaLibraryCoordinator,
                    analysisCoordinator = appContainer.analysisCoordinator,
                    characterOrganizationService = appContainer.characterOrganizationService,
                )
            }
        },
    )
    val albumsUiState by albumsViewModel.uiState.collectAsStateWithLifecycle()
    val photoPicker = rememberLauncherForActivityResult(PickMultipleVisualMedia()) { uris ->
        albumsViewModel.onPickerResult(uris.map { uri -> uri.toString() })
    }
    val permissionLauncher = rememberLauncherForActivityResult(RequestMultiplePermissions()) {
        albumsViewModel.onPermissionResult()
    }
    val photos by appContainer.repository.photos.collectAsStateWithLifecycle(emptyList())
    val photosById = remember(photos) { photos.associateBy { photo -> photo.id } }
    var deletionSession by rememberSaveable(stateSaver = MediaDeletionSessionSaver) {
        mutableStateOf<MediaDeletionSession>(MediaDeletionSession.Idle)
    }
    var deletionOutcome by remember { mutableStateOf<MediaDeletionOutcome?>(null) }
    val currentPhotosById = rememberUpdatedState(photosById)
    val duplicateDeleteLauncher = rememberLauncherForActivityResult(
        StartIntentSenderForResult(),
    ) { result ->
        val awaiting = deletionSession as? MediaDeletionSession.AwaitingApproval ?: return@rememberLauncherForActivityResult
        deletionSession = when {
            result.resultCode == Activity.RESULT_OK -> MediaDeletionStateMachine.onApproved(awaiting)
            result.data?.hasExtra(StartIntentSenderForResult.EXTRA_SEND_INTENT_EXCEPTION) == true ->
                MediaDeletionStateMachine.onLauncherFailure(awaiting)
            else -> {
                val cancelled = MediaDeletionStateMachine.onCancelled(awaiting)
                if (cancelled is MediaDeletionSession.Idle) {
                    deletionOutcome = MediaDeletionOutcome.Cancelled(awaiting.requestId)
                }
                cancelled
            }
        }
    }
    LaunchedEffect(deletionSession) {
        when (val session = deletionSession) {
            is MediaDeletionSession.AwaitingApproval -> {
                val batchPhotos = session.currentBatchIds.mapNotNull(currentPhotosById.value::get)
                runCatching {
                    check(batchPhotos.size == session.currentBatchIds.size)
                    check(batchPhotos.all { photo -> photo.hasMediaStoreIdentity() })
                    createMediaStoreDeleteRequest(context.contentResolver, batchPhotos)
                }.onSuccess { intentSender ->
                    duplicateDeleteLauncher.launch(IntentSenderRequest.Builder(intentSender).build())
                }.onFailure {
                    deletionSession = MediaDeletionStateMachine.onRequestUnavailable(session)
                }
            }
            is MediaDeletionSession.Reconciling -> {
                if (session.confirmedIds.isNotEmpty()) {
                    albumsViewModel.onOriginalDeletionConfirmed(session.confirmedIds)
                }
                deletionOutcome = MediaDeletionStateMachine.outcome(session.requestId, session)
                deletionSession = MediaDeletionStateMachine.onReconciled()
            }
            is MediaDeletionSession.Failed -> {
                if (session.confirmedIds.isNotEmpty()) {
                    albumsViewModel.onOriginalDeletionConfirmed(session.confirmedIds)
                }
                if (session.reason != MediaDeletionFailureReason.EmptyRequest) {
                    albumsViewModel.onOriginalDeletionUnavailable()
                }
                deletionOutcome = MediaDeletionStateMachine.outcome(session.requestId, session)
                deletionSession = MediaDeletionStateMachine.onReconciled()
            }
            MediaDeletionSession.Idle -> Unit
        }
    }
    LaunchedEffect(albumsViewModel) {
        albumsViewModel.effects.collect { effect ->
            when (effect) {
                AlbumsEffect.OpenPhotoPicker -> {
                    photoPicker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
                }
                AlbumsEffect.OpenAppSettings -> {
                    context.startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", context.packageName, null),
                        ),
                    )
                }
                is AlbumsEffect.RequestPhotoAccess -> {
                    photoAccessRequestPreferences.edit {
                        effect.permissions.forEach { permission -> putBoolean(permission, true) }
                    }
                    permissionLauncher.launch(effect.permissions.toTypedArray())
                }
            }
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { albumsViewModel.onResume() }
    AnimeKitTheme {
        AnimeKitNavigation(
            initialBackStack = appContainer.initialBackStack,
            destinationViewModelFactories = appContainer.destinationViewModelFactories,
            albumsUiState = albumsUiState,
            onAddPhotos = albumsViewModel::onAddPhotosClicked,
            onRequestPhotoAccess = {
                val permission = appContainer.mediaSourceRepository
                    .permissionsForFullAccessRequest()
                    .first()
                albumsViewModel.onPhotoAccessClicked(
                    photoAccessRequestState(
                        wasRequested = photoAccessRequestPreferences.getBoolean(permission, false),
                        shouldShowRationale = context.findActivity()
                            ?.shouldShowRequestPermissionRationale(permission) == true,
                    ),
                )
            },
            onRetryMediaSync = albumsViewModel::onRetryMediaSync,
            onDismissAnalysisToolbar = albumsViewModel::onDismissAnalysisToolbar,
            onAssignUnresolvedGroup = albumsViewModel::onAssignUnresolvedGroup,
            onCreateCharacter = albumsViewModel::onCreateCharacter,
            deletionOutcome = deletionOutcome,
            onDeletionOutcomeConsumed = { deletionOutcome = null },
            onRequestOriginalDeletion = { request ->
                if (deletionSession is MediaDeletionSession.Idle) {
                    deletionSession = MediaDeletionStateMachine.start(request)
                } else {
                    deletionOutcome = MediaDeletionOutcome.Failed(
                        requestId = request.requestId,
                        confirmedIds = emptyList(),
                        failedIds = request.photoIds,
                        reason = MediaDeletionFailureKind.RequestUnavailable,
                    )
                }
            },
            onPhotoAvailabilityChanged = albumsViewModel::onPhotoAvailabilityChanged,
            onMessageShown = albumsViewModel::onMessageShown,
        )
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private const val PHOTO_ACCESS_REQUEST_PREFERENCES = "photo-access-requests"

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
internal fun AnimeKitNavigation(
    initialBackStack: List<AnimeKitRoute>,
    albumsUiState: AlbumsUiState = AlbumsUiState(),
    duplicatesUiState: DuplicateImagesUiState = DuplicateImagesUiState(),
    destinationViewModelFactories: DestinationViewModelFactories? = null,
    onAddPhotos: () -> Unit = {},
    onRequestPhotoAccess: () -> Unit = {},
    onRetryMediaSync: () -> Unit = {},
    onDismissAnalysisToolbar: () -> Unit = {},
    onAssignUnresolvedGroup: (String, Long, () -> Unit) -> Unit = { _, _, _ -> },
    onCreateCharacter: (String, String, () -> Unit) -> Unit = { _, _, _ -> },
    onRequestDuplicateMerge: (String) -> Unit = {},
    deletionOutcome: MediaDeletionOutcome? = null,
    onDeletionOutcomeConsumed: () -> Unit = {},
    onRequestOriginalDeletion: (MediaDeletionRequest) -> Unit = {},
    onPhotoAvailabilityChanged: (String, com.stratocanvas.animekit.core.domain.PhotoAvailability) -> Unit =
        { _, _ -> },
    onMessageShown: () -> Unit = {},
) {
    require(initialBackStack.isNotEmpty())

    val backStack = rememberNavBackStack(*initialBackStack.toTypedArray())
    val bottomSheetSceneStrategy = remember { BottomSheetSceneStrategy<NavKey>() }
    val materialNavigationTransitions = rememberMaterialNavigationTransitions<NavKey>()
    val currentAlbumsUiState = rememberUpdatedState(albumsUiState)
    val currentDuplicatesUiState = rememberUpdatedState(duplicatesUiState)
    val currentDeletionOutcome = rememberUpdatedState(deletionOutcome)
    var organizationCompletionId by rememberSaveable { mutableLongStateOf(0L) }

    SharedTransitionLayout {
        val sharedTransitionScope = this@SharedTransitionLayout
        NavDisplay(
            backStack = backStack,
            onBack = { backStack.popRoute() },
            entryDecorators = listOf(
                rememberSaveableStateHolderNavEntryDecorator(),
                rememberViewModelStoreNavEntryDecorator(),
            ),
            sceneStrategies = listOf(bottomSheetSceneStrategy),
            sharedTransitionScope = sharedTransitionScope,
            transitionSpec = materialNavigationTransitions.forward,
            popTransitionSpec = materialNavigationTransitions.backward,
            entryProvider = { key ->
                val entry = animeKitEntry(
                    key = key,
                    onBack = { backStack.popRoute() },
                    onNavigate = { route -> backStack.add(route) },
                    onOrganizationCompleted = {
                        organizationCompletionId += 1
                        backStack.closeOrganizationModals()
                    },
                    organizationCompletionId = organizationCompletionId,
                    albumsUiState = currentAlbumsUiState,
                    duplicatesUiState = currentDuplicatesUiState,
                    destinationViewModelFactories = destinationViewModelFactories,
                    onAddPhotos = onAddPhotos,
                    onRequestPhotoAccess = onRequestPhotoAccess,
                    onRetryMediaSync = onRetryMediaSync,
                    onDismissAnalysisToolbar = onDismissAnalysisToolbar,
                    onAssignUnresolvedGroup = onAssignUnresolvedGroup,
                    onCreateCharacter = onCreateCharacter,
                    onRequestDuplicateMerge = onRequestDuplicateMerge,
                    deletionOutcome = currentDeletionOutcome,
                    onDeletionOutcomeConsumed = onDeletionOutcomeConsumed,
                    onRequestOriginalDeletion = onRequestOriginalDeletion,
                    onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                    onMessageShown = onMessageShown,
                )
                NavEntry(navEntry = entry) {
                    AnimeKitSharedTransitionProvider(
                        sharedTransitionScope = sharedTransitionScope,
                        animatedVisibilityScope = LocalNavAnimatedContentScope.current,
                    ) {
                        entry.Content()
                    }
                }
            },
        )
    }
}

private fun animeKitEntry(
    key: NavKey,
    onBack: () -> Unit,
    onNavigate: (NavKey) -> Unit,
    onOrganizationCompleted: () -> Unit,
    organizationCompletionId: Long,
    albumsUiState: State<AlbumsUiState>,
    duplicatesUiState: State<DuplicateImagesUiState>,
    destinationViewModelFactories: DestinationViewModelFactories?,
    onAddPhotos: () -> Unit,
    onRequestPhotoAccess: () -> Unit,
    onRetryMediaSync: () -> Unit,
    onDismissAnalysisToolbar: () -> Unit,
    onAssignUnresolvedGroup: (String, Long, () -> Unit) -> Unit,
    onCreateCharacter: (String, String, () -> Unit) -> Unit,
    onRequestDuplicateMerge: (String) -> Unit,
    deletionOutcome: State<MediaDeletionOutcome?>,
    onDeletionOutcomeConsumed: () -> Unit,
    onRequestOriginalDeletion: (MediaDeletionRequest) -> Unit,
    onPhotoAvailabilityChanged: (String, com.stratocanvas.animekit.core.domain.PhotoAvailability) -> Unit,
    onMessageShown: () -> Unit,
): NavEntry<NavKey> = when (key) {
    AlbumsRoute -> NavEntry(key) {
        AlbumsScreen(
            uiState = albumsUiState.value,
            onOpenSettings = { onNavigate(SettingsRoute) },
            onAddPhotos = onAddPhotos,
            onRequestPhotoAccess = onRequestPhotoAccess,
            onOpenUnresolved = { onNavigate(UnresolvedRoute) },
            onOpenDuplicates = { onNavigate(DuplicateImagesRoute) },
            onOpenCharacter = { characterId ->
                onNavigate(CharacterDetailRoute(characterId))
            },
            onOpenAnalysisStatus = { onNavigate(AnalysisStatusRoute) },
            onDismissAnalysisToolbar = onDismissAnalysisToolbar,
            onRetryMediaSync = onRetryMediaSync,
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onMessageShown = onMessageShown,
        )
    }

    UnresolvedRoute -> NavEntry(key) {
        val reviewViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<ReviewViewModel>(factory = factories.review())
        }
        val state = reviewViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: ReviewUiState(
                groups = albumsUiState.value.unresolvedGroups,
                emptyState = if (albumsUiState.value.unresolvedGroups.isEmpty()) {
                    if (albumsUiState.value.analysisRun?.isActive == true) {
                        ReviewEmptyState.Loading
                    } else {
                        ReviewEmptyState.Empty
                    }
                } else {
                    null
                },
            )
        UnresolvedScreen(
            uiState = state,
            onNavigateBack = onBack,
            onOpenGroup = { group ->
                onNavigate(
                    UnresolvedClusterRoute(
                        sourceGroupId = group.id,
                        anchorHeadIds = group.members.map { it.id }.distinct().sorted(),
                    ),
                )
            },
            onMerge = { groupIds -> reviewViewModel?.merge(groupIds) },
            onRemove = { headIds -> reviewViewModel?.remove(headIds) },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { reviewViewModel?.onNoticeShown() },
        )
    }

    is UnresolvedClusterRoute -> containerTransformEntry(key) {
        val reviewViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<ReviewViewModel>(
                factory = factories.review(key.anchorHeadIds.toSet()),
            )
        }
        val fallbackGroup = albumsUiState.value.unresolvedGroups.mostOverlapping(
            key.anchorHeadIds.toSet(),
        )
        val state = reviewViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: ReviewUiState(
                groups = albumsUiState.value.unresolvedGroups,
                activeGroup = fallbackGroup,
                emptyState = if (fallbackGroup == null) ReviewEmptyState.Empty else null,
            )
        UnresolvedClusterScreen(
            uiState = state,
            hasCharacters = albumsUiState.value.overview.characters.isNotEmpty(),
            containerTransformGroupId = key.sourceGroupId,
            onNavigateBack = onBack,
            onOpenAssignment = { headIds ->
                onNavigate(
                    CharacterAssignmentRoute(
                        headIds = headIds.sorted(),
                        purpose = CharacterAssignmentPurpose.AddUnresolved,
                        sourceGroupId = state.activeGroup?.id ?: key.sourceGroupId,
                    ),
                )
            },
            onOpenNewCharacter = { headIds ->
                onNavigate(
                    NewCharacterRoute(
                        headIds = headIds.sorted(),
                        purpose = CharacterAssignmentPurpose.AddUnresolved,
                        sourceGroupId = state.activeGroup?.id ?: key.sourceGroupId,
                    ),
                )
            },
            onAcceptSuggestion = { reviewViewModel?.acceptSuggestion() },
            onSplit = { headIds -> reviewViewModel?.split(headIds) },
            onRemove = { headIds -> reviewViewModel?.remove(headIds) },
            onOpenPhoto = { headId ->
                val group = state.activeGroup
                if (group != null) {
                    onNavigate(
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Unresolved(
                                sourceGroupId = group.id,
                                anchorHeadIds = group.members.map { it.id }.distinct().sorted(),
                            ),
                            initialItemId = headId,
                        ),
                    )
                }
            },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { reviewViewModel?.onNoticeShown() },
        )
    }

    DuplicateImagesRoute -> NavEntry(key) {
        val duplicatesViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<DuplicateImagesViewModel>(factory = factories.duplicateImages())
        }
        val state = duplicatesViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: duplicatesUiState.value
        LaunchedEffect(duplicatesViewModel) {
            duplicatesViewModel?.effects?.collect { effect ->
                when (effect) {
                    is DuplicateImagesEffect.OpenComparison -> onNavigate(
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Duplicate(
                                groupId = effect.groupId,
                                anchorPhotoIds = effect.anchorPhotoIds,
                            ),
                            initialItemId = effect.initialPhotoId,
                        ),
                    )
                    is DuplicateImagesEffect.RequestDeletion ->
                        onRequestOriginalDeletion(effect.request)
                }
            }
        }
        val deletionOutcomeValue = deletionOutcome.value
        LaunchedEffect(deletionOutcomeValue) {
            val outcome = deletionOutcomeValue ?: return@LaunchedEffect
            if (duplicatesViewModel?.onDeletionOutcome(outcome) == true) {
                onDeletionOutcomeConsumed()
            }
        }
        DuplicateImagesScreen(
            uiState = state,
            onNavigateBack = onBack,
            onRefresh = { duplicatesViewModel?.refresh() },
            onOpenPhoto = { groupId, photoId ->
                duplicatesViewModel?.openPhoto(groupId, photoId)
            },
            onRequestMerge = { groupId ->
                if (duplicatesViewModel != null) {
                    duplicatesViewModel.requestRecommendedMerge(groupId)
                } else {
                    onRequestDuplicateMerge(groupId)
                }
            },
            onConfirmDeletion = { duplicatesViewModel?.confirmDeletion() },
            onDismissConfirmation = { duplicatesViewModel?.dismissConfirmation() },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { duplicatesViewModel?.onNoticeShown() },
        )
    }

    is CharacterDetailRoute -> containerTransformEntry(key) {
        var deletionRequestId by rememberSaveable(key.characterId) {
            mutableStateOf<String?>(null)
        }
        val detailViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<CharacterDetailViewModel>(factory = factories.characterDetail(key.characterId))
        }
        val state = detailViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: CharacterDetailUiState(
                character = albumsUiState.value.overview.characters
                    .firstOrNull { it.id == key.characterId },
            )
        CharacterDetailScreen(
            uiState = state,
            containerTransformCharacterId = key.characterId,
            onNavigateBack = onBack,
            onRename = { name -> detailViewModel?.rename(name) },
            onDeleteCharacter = { detailViewModel?.deleteCharacter() },
            onOpenAssignment = { headIds ->
                onNavigate(
                    CharacterAssignmentRoute(
                        headIds = headIds.sorted(),
                        purpose = CharacterAssignmentPurpose.Reassign,
                    ),
                )
            },
            onRemoveFromAlbum = { headIds -> detailViewModel?.removeFromAlbum(headIds) },
            onDeleteOriginal = { photoIds ->
                val requestId = java.util.UUID.randomUUID().toString()
                deletionRequestId = requestId
                onRequestOriginalDeletion(
                    MediaDeletionRequest(
                        requestId = requestId,
                        photoIds = photoIds,
                    ),
                )
            },
            onOpenPhoto = { photoId ->
                onNavigate(
                    PhotoViewerRoute(
                        source = PhotoViewerSource.Character(key.characterId),
                        initialItemId = photoId,
                    ),
                )
            },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { detailViewModel?.onNoticeShown() },
            organizationCompletionId = organizationCompletionId,
        )
        val deletionOutcomeValue = deletionOutcome.value
        LaunchedEffect(deletionOutcomeValue, deletionRequestId) {
            val outcome = deletionOutcomeValue ?: return@LaunchedEffect
            if (outcome.requestId == deletionRequestId) {
                deletionRequestId = null
                onDeletionOutcomeConsumed()
            }
        }
    }

    SettingsRoute -> bottomSheetEntry(key) {
        val settingsViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<SettingsViewModel>(factory = factories.settings())
        }
        val state = settingsViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: SettingsUiState()
        val importDocument = rememberLauncherForActivityResult(OpenDocument()) { uri ->
            settingsViewModel?.onImportDocumentSelected(uri?.toString())
        }
        val exportDocument = rememberLauncherForActivityResult(
            CreateDocument(CharacterDataArchiveContract.MIME_TYPE),
        ) { uri ->
            settingsViewModel?.onExportDocumentSelected(uri?.toString())
        }
        LaunchedEffect(settingsViewModel) {
            settingsViewModel?.effects?.collect { effect ->
                when (effect) {
                    SettingsEffect.OpenImportDocument ->
                        importDocument.launch(CharacterDataArchiveContract.IMPORT_MIME_TYPES)
                    is SettingsEffect.OpenExportDocument ->
                        exportDocument.launch(effect.fileName)
                }
            }
        }
        SettingsScreen(
            uiState = state,
            onImport = { settingsViewModel?.onImportClicked() },
            onExport = { settingsViewModel?.onExportClicked() },
            onReset = { settingsViewModel?.onResetClicked() },
            onSelectImportMode = { mode -> settingsViewModel?.onSelectImportMode(mode) },
            onConfirmImportMode = { mode -> settingsViewModel?.onConfirmImportMode(mode) },
            onDismissImportMode = { settingsViewModel?.onDismissImportMode() },
            onConfirmReset = { settingsViewModel?.onConfirmReset() },
            onDismissReset = { settingsViewModel?.onDismissReset() },
            onDismissError = { settingsViewModel?.onDismissError() },
        )
    }

    AnalysisStatusRoute -> bottomSheetEntry(key, stackId = ANALYSIS_STATUS_SHEET_STACK) {
        AnalysisStatusScreen(
            run = albumsUiState.value.analysisRun,
            currentPhoto = albumsUiState.value.currentPhoto,
            unresolvedGroups = albumsUiState.value.analysisUnresolvedGroups,
            characters = albumsUiState.value.analysisCharacters,
            onOpenUnresolvedGroup = { groupId ->
                onNavigate(AnalysisUnresolvedClusterRoute(groupId))
            },
            onOpenCurrentPhoto = { photoId ->
                photoViewerRouteForAnalysisPhoto(photoId, albumsUiState.value)?.let(onNavigate)
            },
            onOpenCharacterPhoto = { characterId, photoId ->
                onNavigate(
                    PhotoViewerRoute(
                        source = PhotoViewerSource.Character(characterId),
                        initialItemId = photoId,
                    ),
                )
            },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            currentPhotoViewerItemId = albumsUiState.value.currentPhoto?.let { photo ->
                photoViewerRouteForAnalysisPhoto(photo.id, albumsUiState.value)?.initialItemId
            },
        )
    }

    is AnalysisUnresolvedClusterRoute -> bottomSheetEntry(
        key,
        stackId = ANALYSIS_STATUS_SHEET_STACK,
    ) {
        AnalysisUnresolvedClusterScreen(
            group = albumsUiState.value.analysisUnresolvedGroups
                .firstOrNull { it.id == key.clusterId },
            onNavigateBack = onBack,
            onOpenPhoto = { headId, group ->
                onNavigate(
                    PhotoViewerRoute(
                        source = PhotoViewerSource.Unresolved(
                            sourceGroupId = group.id,
                            anchorHeadIds = group.members.map { it.id }.distinct().sorted(),
                        ),
                        initialItemId = headId,
                    ),
                )
            },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        )
    }

    is CharacterAssignmentRoute -> bottomSheetEntry(key) {
        val assignmentViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<AssignmentViewModel>(factory = factories.assignment(key.headIds.toSet()))
        }
        val fallbackState = AssignmentUiState(
            candidates = albumsUiState.value.overview.characters.map { character ->
                AssignmentCandidate(character, null)
            },
            sortOrder = CharacterSortOrder.Similarity,
            isLoading = false,
        )
        val state = assignmentViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: fallbackState
        CharacterAssignmentScreen(
            uiState = state,
            canUnregister = key.purpose == CharacterAssignmentPurpose.Reassign,
            onAssign = { characterId ->
                if (assignmentViewModel != null) {
                    assignmentViewModel.assign(characterId)
                } else if (characterId != null && key.sourceGroupId != null) {
                    onAssignUnresolvedGroup(key.sourceGroupId, characterId) {
                        onOrganizationCompleted()
                        onBack()
                    }
                }
            },
            onAddCharacter = {
                onNavigate(
                    NewCharacterRoute(
                        headIds = key.headIds,
                        purpose = key.purpose,
                        sourceGroupId = key.sourceGroupId,
                    ),
                )
            },
            onSortOrderChanged = { order -> assignmentViewModel?.setSortOrder(order) },
            onDismiss = onBack,
            onCompleted = onOrganizationCompleted,
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { assignmentViewModel?.onNoticeShown() },
        )
    }

    is NewCharacterRoute -> bottomSheetEntry(key) {
        val assignmentViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<AssignmentViewModel>(factory = factories.assignment(key.headIds.toSet()))
        }
        val state = assignmentViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: AssignmentUiState(isLoading = false)
        NewCharacterScreen(
            uiState = state,
            onCreate = { label ->
                if (assignmentViewModel != null) {
                    assignmentViewModel.createCharacter(label)
                } else if (key.sourceGroupId != null) {
                    onCreateCharacter(key.sourceGroupId, label) {
                        onOrganizationCompleted()
                        if (key.purpose == CharacterAssignmentPurpose.AddUnresolved) onBack()
                    }
                }
            },
            onDismiss = onBack,
            onCompleted = onOrganizationCompleted,
            onNoticeShown = { assignmentViewModel?.onNoticeShown() },
        )
    }

    is PhotoViewerRoute -> photoViewerFadeEntry(key) {
        val viewerViewModel = destinationViewModelFactories?.let { factories ->
            viewModel<PhotoViewerViewModel>(factory = factories.photoViewer(key.source.toDomain()))
        }
        val state = viewerViewModel?.uiState?.collectAsStateWithLifecycle()?.value
            ?: fallbackViewerUiState(key, albumsUiState.value)
        LaunchedEffect(viewerViewModel) {
            viewerViewModel?.effects?.collect { effect ->
                when (effect) {
                    PhotoViewerEffect.Close -> onBack()
                    is PhotoViewerEffect.OpenAssignment -> onNavigate(
                        assignmentRoute(effect.headIds, effect.source),
                    )
                    is PhotoViewerEffect.RequestOriginalDeletion ->
                        onRequestOriginalDeletion(effect.request)
                }
            }
        }
        val deletionOutcomeValue = deletionOutcome.value
        LaunchedEffect(deletionOutcomeValue) {
            val outcome = deletionOutcomeValue ?: return@LaunchedEffect
            if (viewerViewModel?.onDeletionOutcome(outcome) == true) {
                onDeletionOutcomeConsumed()
            }
        }
        PhotoViewerScreen(
            uiState = state,
            initialItemId = key.initialItemId,
            onNavigateBack = onBack,
            onChangeCharacter = { itemId ->
                if (viewerViewModel != null) {
                    viewerViewModel.changeCharacter(itemId)
                } else {
                    val item = state.snapshot?.items?.firstOrNull { item -> item.id == itemId }
                    if (item != null && item.actionHeadIds.isNotEmpty()) {
                        onNavigate(assignmentRoute(item.actionHeadIds, key.source.toDomain()))
                    }
                }
            },
            onRemove = { itemId -> viewerViewModel?.remove(itemId) },
            onReanalyze = { itemId -> viewerViewModel?.reanalyze(itemId) },
            onDeleteOriginal = { itemId ->
                if (viewerViewModel != null) {
                    viewerViewModel.deleteOriginal(itemId)
                } else {
                    val item = state.snapshot?.items?.firstOrNull { item -> item.id == itemId }
                    if (item?.canDeleteOriginal == true) {
                        onRequestOriginalDeletion(
                            MediaDeletionRequest(
                                requestId = java.util.UUID.randomUUID().toString(),
                                photoIds = listOf(item.photo.id),
                            ),
                        )
                    }
                }
            },
            onKeepCurrent = { itemId -> viewerViewModel?.keepCurrent(itemId) },
            onDecodeFailed = { viewerViewModel?.onDecodeFailed() },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { viewerViewModel?.onNoticeShown() },
        )
    }

    else -> error("Unsupported navigation key: $key")
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
private fun bottomSheetEntry(
    key: NavKey,
    stackId: String? = null,
    content: @Composable () -> Unit,
): NavEntry<NavKey> = NavEntry(
    key = key,
    metadata = BottomSheetSceneStrategy.bottomSheet(stackId = stackId),
) {
    content()
}

private const val ANALYSIS_STATUS_SHEET_STACK = "analysis-status"

private fun containerTransformEntry(
    key: NavKey,
    content: @Composable () -> Unit,
): NavEntry<NavKey> = NavEntry(
    key = key,
    metadata = NavDisplay.transitionSpec {
        (
            EnterTransition.None togetherWith ExitTransition.KeepUntilTransitionsFinished
            ).apply { targetContentZIndex = 1f } using null
    } + NavDisplay.popTransitionSpec {
        (
            EnterTransition.None togetherWith ExitTransition.KeepUntilTransitionsFinished
            ).apply { targetContentZIndex = 1f } using null
    },
) {
    content()
}

private fun photoViewerFadeEntry(
    key: NavKey,
    content: @Composable () -> Unit,
): NavEntry<NavKey> = NavEntry(
    key = key,
    metadata = NavDisplay.transitionSpec {
        (
            fadeIn(animationSpec = AnimeKitContainerTransformMotion.effectsSpec()) togetherWith
                ExitTransition.KeepUntilTransitionsFinished
            ).apply { targetContentZIndex = 1f } using null
    } + NavDisplay.popTransitionSpec {
        (
            EnterTransition.None togetherWith
                (fadeOut(animationSpec = AnimeKitContainerTransformMotion.effectsSpec()) +
                    ExitTransition.KeepUntilTransitionsFinished)
            ).apply { targetContentZIndex = 1f } using null
    },
) {
    content()
}

private fun MutableList<NavKey>.popRoute() {
    if (size > 1) removeAt(lastIndex)
}

private fun MutableList<NavKey>.closeOrganizationModals() {
    while (size > 1 && (last() is CharacterAssignmentRoute || last() is NewCharacterRoute)) {
        removeAt(lastIndex)
    }
}

private fun List<UnresolvedGroupSummary>.mostOverlapping(
    anchorHeadIds: Set<String>,
): UnresolvedGroupSummary? = map { group ->
    group to group.members.count { member -> member.id in anchorHeadIds }
}.filter { (_, overlap) -> overlap > 0 }
    .maxByOrNull { (_, overlap) -> overlap }
    ?.first

private fun assignmentRoute(
    headIds: List<String>,
    source: PhotoViewerSourceKey,
) = CharacterAssignmentRoute(
    headIds = headIds.distinct().sorted(),
    purpose = when (source) {
        is PhotoViewerSourceKey.Character -> CharacterAssignmentPurpose.Reassign
        is PhotoViewerSourceKey.Unresolved -> CharacterAssignmentPurpose.AddUnresolved
        is PhotoViewerSourceKey.Duplicate -> CharacterAssignmentPurpose.Reassign
    },
    sourceGroupId = (source as? PhotoViewerSourceKey.Unresolved)?.sourceGroupId,
)

private fun fallbackViewerUiState(
    route: PhotoViewerRoute,
    albumsUiState: AlbumsUiState,
): PhotoViewerUiState {
    val snapshot = when (val source = route.source) {
        is PhotoViewerSource.Character -> characterFallbackSnapshot(source, albumsUiState)
        is PhotoViewerSource.Unresolved -> unresolvedFallbackSnapshot(source, albumsUiState)
        is PhotoViewerSource.Duplicate -> PhotoViewerSnapshot(
            source = source.toDomain(),
            title = "",
            items = emptyList(),
            registeredCharacterCount = albumsUiState.overview.characters.size,
            analysisIsActive = albumsUiState.analysisRun?.isActive == true,
            mode = com.stratocanvas.animekit.core.domain.PhotoViewerMode.DuplicateComparison,
        )
    }
    return PhotoViewerUiState(snapshot = snapshot, isLoading = false)
}

private fun characterFallbackSnapshot(
    source: PhotoViewerSource.Character,
    albumsUiState: AlbumsUiState,
): PhotoViewerSnapshot {
    val character = albumsUiState.overview.characters.firstOrNull { it.id == source.characterId }
        ?: albumsUiState.analysisCharacters.firstOrNull { it.id == source.characterId }
        ?: return PhotoViewerSnapshot(
            source = source.toDomain(),
            title = "",
            items = emptyList(),
            registeredCharacterCount = albumsUiState.overview.characters.size,
            analysisIsActive = albumsUiState.analysisRun?.isActive == true,
        )
    val headsByPhotoId = character.heads.groupBy { head -> head.photo.id }
    return PhotoViewerSnapshot(
        source = source.toDomain(),
        title = character.name,
        items = character.photos.map { photo ->
            val heads = headsByPhotoId[photo.id].orEmpty()
            PhotoViewerItem(
                id = photo.id,
                photo = photo,
                title = character.name,
                actionHeadIds = heads.map(AlbumHeadSummary::id),
                annotationHeads = heads.map { head ->
                    PhotoViewerAnnotationHead(
                        id = head.id,
                        bounds = head.bounds,
                        characterId = character.id,
                        characterName = character.name,
                        isHighlighted = true,
                    )
                },
                highlightedCharacterId = character.id,
                canDeleteOriginal = photo.hasMediaStoreIdentity(),
                removeAction = PhotoViewerRemoveAction.RemoveFromAlbum,
            )
        },
        registeredCharacterCount = albumsUiState.overview.characters.size,
        analysisIsActive = albumsUiState.analysisRun?.isActive == true,
    )
}

private fun unresolvedFallbackSnapshot(
    source: PhotoViewerSource.Unresolved,
    albumsUiState: AlbumsUiState,
): PhotoViewerSnapshot {
    val groups = albumsUiState.unresolvedGroups + albumsUiState.analysisUnresolvedGroups
    val group = groups.mostOverlapping(source.anchorHeadIds.toSet())
        ?: groups.firstOrNull { unresolved -> unresolved.id == source.sourceGroupId }
    return PhotoViewerSnapshot(
        source = source.toDomain(),
        title = group?.let { "검토 필요" }.orEmpty(),
        items = group?.members.orEmpty().map { member ->
            PhotoViewerItem(
                id = member.id,
                photo = member.photo,
                title = "검토 필요",
                actionHeadIds = listOf(member.id),
                annotationHeads = listOf(
                    PhotoViewerAnnotationHead(
                        id = member.id,
                        bounds = member.bounds,
                        characterId = null,
                        characterName = null,
                        isHighlighted = true,
                    ),
                ),
                highlightedCharacterId = null,
                canDeleteOriginal = false,
                removeAction = PhotoViewerRemoveAction.RemoveFromReview,
            )
        },
        registeredCharacterCount = albumsUiState.overview.characters.size,
        analysisIsActive = albumsUiState.analysisRun?.isActive == true,
    )
}

private fun photoViewerRouteForAnalysisPhoto(
    photoId: String,
    albumsUiState: AlbumsUiState,
): PhotoViewerRoute? {
    val character = albumsUiState.analysisCharacters.firstOrNull { character ->
        character.photos.any { photo -> photo.id == photoId }
    } ?: albumsUiState.overview.characters.firstOrNull { character ->
        character.photos.any { photo -> photo.id == photoId }
    }
    if (character != null) {
        return PhotoViewerRoute(
            source = PhotoViewerSource.Character(character.id),
            initialItemId = photoId,
        )
    }
    val group = albumsUiState.analysisUnresolvedGroups.firstOrNull { unresolved ->
        unresolved.members.any { member -> member.photo.id == photoId }
    } ?: albumsUiState.unresolvedGroups.firstOrNull { unresolved ->
        unresolved.members.any { member -> member.photo.id == photoId }
    } ?: return null
    val headId = group.members.first { member -> member.photo.id == photoId }.id
    return PhotoViewerRoute(
        source = PhotoViewerSource.Unresolved(
            sourceGroupId = group.id,
            anchorHeadIds = group.members.map { it.id }.distinct().sorted(),
        ),
        initialItemId = headId,
    )
}

@Suppress("UNCHECKED_CAST")
private val MediaDeletionSessionSaver = listSaver<MediaDeletionSession, Any>(
    save = { session ->
        when (session) {
            MediaDeletionSession.Idle -> listOf("idle")
            is MediaDeletionSession.AwaitingApproval -> listOf(
                "awaiting",
                session.requestId,
                ArrayList(session.currentBatchIds),
                ArrayList(session.remainingIds),
                ArrayList(session.confirmedIds),
            )
            is MediaDeletionSession.Reconciling -> listOf(
                "reconciling",
                session.requestId,
                ArrayList(session.confirmedIds),
                ArrayList(session.remainingIds),
            )
            is MediaDeletionSession.Failed -> listOf(
                "failed",
                session.requestId,
                ArrayList(session.failedIds),
                ArrayList(session.confirmedIds),
                session.reason.name,
            )
        }
    },
    restore = { values ->
        when (values[0] as String) {
            "awaiting" -> MediaDeletionSession.AwaitingApproval(
                requestId = values[1] as String,
                currentBatchIds = values[2] as List<String>,
                remainingIds = values[3] as List<String>,
                confirmedIds = values[4] as List<String>,
            )
            "reconciling" -> MediaDeletionSession.Reconciling(
                requestId = values[1] as String,
                confirmedIds = values[2] as List<String>,
                remainingIds = values.getOrNull(3) as? List<String> ?: emptyList(),
            )
            "failed" -> MediaDeletionSession.Failed(
                requestId = values[1] as String,
                failedIds = values[2] as List<String>,
                confirmedIds = values[3] as List<String>,
                reason = MediaDeletionFailureReason.valueOf(values[4] as String),
            )
            else -> MediaDeletionSession.Idle
        }
    },
)
