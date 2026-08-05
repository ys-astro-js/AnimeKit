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
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.edit
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.ui.NavDisplay
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.analysis.CharacterAssignmentService
import com.stratocanvas.animekit.feature.albums.AlbumsScreen
import com.stratocanvas.animekit.feature.albums.AlbumsEffect
import com.stratocanvas.animekit.feature.albums.AlbumsUiState
import com.stratocanvas.animekit.feature.albums.AlbumsViewModel
import com.stratocanvas.animekit.core.media.photoAccessRequestState
import com.stratocanvas.animekit.core.media.createMediaStoreDeleteRequest
import com.stratocanvas.animekit.core.media.MEDIA_STORE_DELETE_REQUEST_MAX_URIS
import com.stratocanvas.animekit.feature.albums.CharacterDetailScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisStatusScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisUnresolvedClusterScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesScreen
import com.stratocanvas.animekit.feature.review.CharacterAssignmentScreen
import com.stratocanvas.animekit.feature.review.NewCharacterScreen
import com.stratocanvas.animekit.feature.review.UnresolvedClusterScreen
import com.stratocanvas.animekit.feature.review.UnresolvedScreen
import com.stratocanvas.animekit.feature.settings.SettingsScreen
import com.stratocanvas.animekit.feature.viewer.PhotoViewerScreen
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.BottomSheetPresentation
import com.stratocanvas.animekit.navigation.BottomSheetSceneStrategy
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.SettingsRoute
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute
import kotlinx.coroutines.flow.collect

@Composable
fun AnimeKitApp(appContainer: AppContainer) {
    val context = LocalContext.current
    val characterAssignmentService = remember(appContainer) {
        CharacterAssignmentService(appContainer.repository, appContainer.inferenceEngine)
    }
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
                    characterAssignmentService = characterAssignmentService,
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
            onCancelAnalysis = albumsViewModel::onCancelAnalysis,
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

@Composable
internal fun AnimeKitNavigation(
    initialBackStack: List<AnimeKitRoute>,
    albumsUiState: AlbumsUiState = AlbumsUiState(),
    onAddPhotos: () -> Unit = {},
    onRequestPhotoAccess: () -> Unit = {},
    onRetryMediaSync: () -> Unit = {},
    onDismissAnalysisToolbar: () -> Unit = {},
    onCancelAnalysis: () -> Unit = {},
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
    val currentAlbumsUiState = rememberUpdatedState(albumsUiState)

    NavDisplay(
        backStack = backStack,
        onBack = { backStack.popRoute() },
        sceneStrategies = listOf(bottomSheetSceneStrategy),
        entryProvider = { key ->
            animeKitEntry(
                key = key,
                onBack = { backStack.popRoute() },
                onNavigate = { route -> backStack.add(route) },
                albumsUiState = currentAlbumsUiState,
                onAddPhotos = onAddPhotos,
                onRequestPhotoAccess = onRequestPhotoAccess,
                onRetryMediaSync = onRetryMediaSync,
                onDismissAnalysisToolbar = onDismissAnalysisToolbar,
                onCancelAnalysis = onCancelAnalysis,
                onAssignUnresolvedGroup = onAssignUnresolvedGroup,
                onCreateCharacter = onCreateCharacter,
                onMergeDuplicateGroup = onMergeDuplicateGroup,
                onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                onMessageShown = onMessageShown,
            )
        },
    )
}

private fun animeKitEntry(
    key: NavKey,
    onBack: () -> Unit,
    onNavigate: (NavKey) -> Unit,
    albumsUiState: State<AlbumsUiState>,
    onAddPhotos: () -> Unit,
    onRequestPhotoAccess: () -> Unit,
    onRetryMediaSync: () -> Unit,
    onDismissAnalysisToolbar: () -> Unit,
    onCancelAnalysis: () -> Unit,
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
            onCancelAnalysis = onCancelAnalysis,
            onRetryMediaSync = onRetryMediaSync,
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onMessageShown = onMessageShown,
        )
    }

    UnresolvedRoute -> NavEntry(key) {
        UnresolvedScreen(
            groups = albumsUiState.value.unresolvedGroups,
            onNavigateBack = onBack,
            onOpenGroup = { groupId -> onNavigate(UnresolvedClusterRoute(groupId)) },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        )
    }

    is UnresolvedClusterRoute -> NavEntry(key) {
        UnresolvedClusterScreen(
            group = albumsUiState.value.unresolvedGroups.firstOrNull { it.id == key.clusterId },
            onNavigateBack = onBack,
            onAssign = { groupId -> onNavigate(CharacterAssignmentRoute(groupId)) },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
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

    is CharacterDetailRoute -> NavEntry(key) {
        CharacterDetailScreen(onNavigateBack = onBack)
    }

    SettingsRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        SettingsScreen()
    }

    AnalysisStatusRoute -> bottomSheetEntry(key, BottomSheetPresentation.Expanded) {
        AnalysisStatusScreen(
            run = albumsUiState.value.analysisRun,
            currentPhoto = albumsUiState.value.currentPhoto,
            unresolvedGroups = albumsUiState.value.analysisUnresolvedGroups,
            characters = albumsUiState.value.analysisCharacters,
            onOpenUnresolvedGroup = { groupId ->
                onNavigate(AnalysisUnresolvedClusterRoute(groupId))
            },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
            onCancelAnalysis = onCancelAnalysis,
        )
    }

    is AnalysisUnresolvedClusterRoute -> NavEntry(key) {
        AnalysisUnresolvedClusterScreen(
            group = albumsUiState.value.analysisUnresolvedGroups
                .firstOrNull { it.id == key.clusterId },
            onNavigateBack = onBack,
            onAssign = { groupId -> onNavigate(CharacterAssignmentRoute(groupId)) },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        )
    }

    is CharacterAssignmentRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        CharacterAssignmentScreen(
            characters = albumsUiState.value.overview.characters,
            onAssign = { characterId ->
                onAssignUnresolvedGroup(key.selectionId, characterId) {
                    onBack()
                    onBack()
                }
            },
            onAddCharacter = { onNavigate(NewCharacterRoute(key.selectionId)) },
            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        )
    }

    is NewCharacterRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        NewCharacterScreen(
            onCreate = { label ->
                onCreateCharacter(key.selectionId, label) {
                    onBack()
                    onBack()
                    onBack()
                }
            },
        )
    }

    is PhotoViewerRoute -> bottomSheetEntry(key, BottomSheetPresentation.Expanded) {
        PhotoViewerScreen()
    }

    else -> error("Unsupported navigation key: $key")
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
private fun bottomSheetEntry(
    key: NavKey,
    presentation: BottomSheetPresentation,
    content: @Composable () -> Unit,
): NavEntry<NavKey> = NavEntry(
    key = key,
    metadata = BottomSheetSceneStrategy.bottomSheet(presentation),
) {
    content()
}

private fun MutableList<NavKey>.popRoute() {
    if (size > 1) removeAt(lastIndex)
}
