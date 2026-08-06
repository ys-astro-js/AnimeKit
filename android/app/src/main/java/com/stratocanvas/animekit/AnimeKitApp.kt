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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SharedTransitionLayout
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
import com.stratocanvas.animekit.core.designsystem.AnimeKitSharedTransitionProvider
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.feature.albums.AlbumsScreen
import com.stratocanvas.animekit.feature.albums.AlbumsEffect
import com.stratocanvas.animekit.feature.albums.AlbumsUiState
import com.stratocanvas.animekit.feature.albums.AlbumsViewModel
import com.stratocanvas.animekit.core.media.photoAccessRequestState
import com.stratocanvas.animekit.core.media.createMediaStoreDeleteRequest
import com.stratocanvas.animekit.core.media.MEDIA_STORE_DELETE_REQUEST_MAX_URIS
import com.stratocanvas.animekit.feature.albums.CharacterDetailScreen
import com.stratocanvas.animekit.feature.albums.CharacterDetailUiState
import com.stratocanvas.animekit.feature.albums.CharacterDetailViewModel
import com.stratocanvas.animekit.feature.analysis.AnalysisStatusScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisUnresolvedClusterScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesScreen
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
import com.stratocanvas.animekit.feature.settings.SettingsScreen
import com.stratocanvas.animekit.feature.viewer.PhotoViewerScreen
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
    var pendingDuplicateDeletion by rememberSaveable {
        mutableStateOf<List<String>>(emptyList())
    }
    var remainingDuplicateDeletion by rememberSaveable {
        mutableStateOf<List<String>>(emptyList())
    }
    val currentDuplicatePhotos = rememberUpdatedState(
        albumsUiState.duplicateGroups.flatMap { group -> group.photos }.associateBy { it.id },
    )
    val duplicateDeleteLauncher = rememberLauncherForActivityResult(
        StartIntentSenderForResult(),
    ) { result ->
        val deletedPhotoIds = pendingDuplicateDeletion
        pendingDuplicateDeletion = emptyList()
        when {
            result.resultCode == Activity.RESULT_OK -> {
                albumsViewModel.onDuplicateDeletionConfirmed(deletedPhotoIds)
            }
            result.data?.hasExtra(StartIntentSenderForResult.EXTRA_SEND_INTENT_EXCEPTION) == true -> {
                remainingDuplicateDeletion = emptyList()
                albumsViewModel.onDuplicateDeletionUnavailable()
            }
            else -> remainingDuplicateDeletion = emptyList()
        }
    }
    LaunchedEffect(pendingDuplicateDeletion, remainingDuplicateDeletion) {
        if (pendingDuplicateDeletion.isNotEmpty() || remainingDuplicateDeletion.isEmpty()) {
            return@LaunchedEffect
        }
        val batchIds = remainingDuplicateDeletion.take(MEDIA_STORE_DELETE_REQUEST_MAX_URIS)
        val batchPhotos = batchIds.mapNotNull(currentDuplicatePhotos.value::get)
        runCatching {
            check(batchPhotos.size == batchIds.size)
            createMediaStoreDeleteRequest(context.contentResolver, batchPhotos)
        }.onSuccess { intentSender ->
            pendingDuplicateDeletion = batchIds
            remainingDuplicateDeletion = remainingDuplicateDeletion.drop(batchIds.size)
            duplicateDeleteLauncher.launch(IntentSenderRequest.Builder(intentSender).build())
        }.onFailure {
            pendingDuplicateDeletion = emptyList()
            remainingDuplicateDeletion = emptyList()
            albumsViewModel.onDuplicateDeletionUnavailable()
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
            onMergeDuplicateGroup = { groupId ->
                val group = albumsUiState.duplicateGroups.firstOrNull { it.id == groupId }
                val keeperId = group?.recommendedKeeper?.id
                val photoIdsToDelete = group?.photos.orEmpty()
                    .filter { photo -> photo.id != keeperId }
                    .map { photo -> photo.id }
                if (photoIdsToDelete.isEmpty()) {
                    albumsViewModel.onDuplicateDeletionUnavailable()
                } else {
                    remainingDuplicateDeletion = photoIdsToDelete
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
    destinationViewModelFactories: DestinationViewModelFactories? = null,
    onAddPhotos: () -> Unit = {},
    onRequestPhotoAccess: () -> Unit = {},
    onRetryMediaSync: () -> Unit = {},
    onDismissAnalysisToolbar: () -> Unit = {},
    onAssignUnresolvedGroup: (String, Long, () -> Unit) -> Unit = { _, _, _ -> },
    onCreateCharacter: (String, String, () -> Unit) -> Unit = { _, _, _ -> },
    onMergeDuplicateGroup: (String) -> Unit = {},
    onPhotoAvailabilityChanged: (String, com.stratocanvas.animekit.core.domain.PhotoAvailability) -> Unit =
        { _, _ -> },
    onMessageShown: () -> Unit = {},
) {
    require(initialBackStack.isNotEmpty())

    val backStack = rememberNavBackStack(*initialBackStack.toTypedArray())
    val bottomSheetSceneStrategy = remember { BottomSheetSceneStrategy<NavKey>() }
    val materialNavigationTransitions = rememberMaterialNavigationTransitions<NavKey>()
    val currentAlbumsUiState = rememberUpdatedState(albumsUiState)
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
                    destinationViewModelFactories = destinationViewModelFactories,
                    onAddPhotos = onAddPhotos,
                    onRequestPhotoAccess = onRequestPhotoAccess,
                    onRetryMediaSync = onRetryMediaSync,
                    onDismissAnalysisToolbar = onDismissAnalysisToolbar,
                    onAssignUnresolvedGroup = onAssignUnresolvedGroup,
                    onCreateCharacter = onCreateCharacter,
                    onMergeDuplicateGroup = onMergeDuplicateGroup,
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
    destinationViewModelFactories: DestinationViewModelFactories?,
    onAddPhotos: () -> Unit,
    onRequestPhotoAccess: () -> Unit,
    onRetryMediaSync: () -> Unit,
    onDismissAnalysisToolbar: () -> Unit,
    onAssignUnresolvedGroup: (String, Long, () -> Unit) -> Unit,
    onCreateCharacter: (String, String, () -> Unit) -> Unit,
    onMergeDuplicateGroup: (String) -> Unit,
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
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { reviewViewModel?.onNoticeShown() },
        )
    }

    DuplicateImagesRoute -> NavEntry(key) {
        DuplicateImagesScreen(
            groups = albumsUiState.value.duplicateGroups,
            onNavigateBack = onBack,
            onMergeGroup = onMergeDuplicateGroup,
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        )
    }

    is CharacterDetailRoute -> containerTransformEntry(key) {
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
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onNoticeShown = { detailViewModel?.onNoticeShown() },
            organizationCompletionId = organizationCompletionId,
        )
    }

    SettingsRoute -> bottomSheetEntry(key) {
        SettingsScreen()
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
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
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

    is PhotoViewerRoute -> bottomSheetEntry(key) {
        PhotoViewerScreen()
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
