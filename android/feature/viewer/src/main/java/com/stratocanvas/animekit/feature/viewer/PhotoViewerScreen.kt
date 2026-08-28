@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class,
)

package com.stratocanvas.animekit.feature.viewer

import android.provider.Settings
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FabPosition
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.animateFloatingActionButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import coil3.request.ImageRequest
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenu
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenuItem
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.designsystem.animeKitSharedTransitionActive
import com.stratocanvas.animekit.core.designsystem.animeKitSharedTransitionOverlay
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerMode
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import java.io.FileNotFoundException
import me.saket.telephoto.zoomable.coil3.ZoomableAsyncImage
import me.saket.telephoto.zoomable.rememberZoomableImageState
import me.saket.telephoto.zoomable.rememberZoomableState

@Composable
fun PhotoViewerScreen(
    uiState: PhotoViewerUiState,
    initialItemId: String,
    onNavigateBack: () -> Unit,
    onChangeCharacter: (String) -> Unit,
    onRemove: (String) -> Unit,
    onReanalyze: (String) -> Unit,
    onDeleteOriginal: (String) -> Unit,
    onKeepCurrent: (String) -> Unit,
    onDecodeFailed: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val snapshot = uiState.snapshot
    val items = snapshot?.items.orEmpty()
    var currentItemId by rememberSaveable(initialItemId) { mutableStateOf(initialItemId) }
    var chromeVisible by rememberSaveable { mutableStateOf(true) }
    var overflowExpanded by rememberSaveable { mutableStateOf(false) }
    var isRemoveDialogVisible by rememberSaveable { mutableStateOf(false) }
    var isKeepDialogVisible by rememberSaveable { mutableStateOf(false) }
    var previousItems by remember { mutableStateOf(items) }
    val snackbarHostState = remember { SnackbarHostState() }
    val reduceMotion = reduceMotionEnabled()
    val staleMessage = when (snapshot?.source) {
        is PhotoViewerSourceKey.Unresolved -> stringResource(R.string.review_changed_elsewhere)
        else -> stringResource(R.string.character_changed_elsewhere)
    }
    val refreshFailureMessage = stringResource(R.string.viewer_review_refresh_failed)
    val mutationFailureMessage = stringResource(R.string.viewer_mutation_failed)
    val sourceAccessMessage = stringResource(R.string.viewer_original_unavailable)
    val decodeMessage = stringResource(R.string.viewer_original_unavailable)
    val reanalysisMessage = stringResource(R.string.viewer_reanalysis_failed)
    val deletionMessage = stringResource(R.string.viewer_deletion_failed)
    val partialDeletionMessage = stringResource(R.string.viewer_partial_deletion)

    LaunchedEffect(items.map { item -> item.id }) {
        if (uiState.isLoading) return@LaunchedEffect
        if (items.isEmpty()) {
            onNavigateBack()
            return@LaunchedEffect
        }
        val resolved = resolveCurrentItemId(previousItems, currentItemId, items)
        previousItems = items
        if (resolved == null) {
            onNavigateBack()
        } else {
            currentItemId = resolved
        }
    }
    LaunchedEffect(uiState.notice?.id) {
        val notice = uiState.notice ?: return@LaunchedEffect
        val message = when (notice) {
            is PhotoViewerNotice.Stale -> staleMessage
            is PhotoViewerNotice.ReviewRefreshFailed ->
                notice.message.ifBlank { refreshFailureMessage }
            is PhotoViewerNotice.Failed -> when (notice.kind) {
                PhotoViewerFailureKind.SourceAccess,
                PhotoViewerFailureKind.MissingOriginal,
                -> sourceAccessMessage
                PhotoViewerFailureKind.Decode -> decodeMessage
                PhotoViewerFailureKind.Reanalysis ->
                    notice.message?.takeIf(String::isNotBlank) ?: reanalysisMessage
                PhotoViewerFailureKind.Mutation ->
                    notice.message?.takeIf(String::isNotBlank) ?: mutationFailureMessage
                PhotoViewerFailureKind.Deletion -> deletionMessage
                PhotoViewerFailureKind.PartialDeletion -> partialDeletionMessage
            }
        }
        snackbarHostState.showSnackbar(message)
        onNoticeShown()
    }

    val currentItem = items.firstOrNull { item -> item.id == currentItemId }
    val isDuplicateComparison = snapshot?.mode == PhotoViewerMode.DuplicateComparison
    val currentIndex = items.indexOfFirst { item -> item.id == currentItemId }.coerceAtLeast(0)
    val pagerState = rememberPagerState(
        initialPage = currentIndex,
        pageCount = { items.size.coerceAtLeast(1) },
    )
    LaunchedEffect(currentItemId, items.size) {
        if (items.isEmpty()) return@LaunchedEffect
        val index = items.indexOfFirst { item -> item.id == currentItemId }
        if (index >= 0 && pagerState.currentPage != index) {
            pagerState.scrollToPage(index)
        }
    }
    LaunchedEffect(pagerState, items) {
        snapshotFlow { pagerState.settledPage }.collect { page ->
            items.getOrNull(page)?.let { item -> currentItemId = item.id }
        }
    }

    val sharedTransitionActive = animeKitSharedTransitionActive()
    val chromeEnter = if (reduceMotion) EnterTransition.None else fadeIn()
    val chromeExit = if (reduceMotion) ExitTransition.None else fadeOut()
    val bottomToolbarVisible = chromeVisible && currentItem != null

    Scaffold(
        modifier = modifier
            .fillMaxSize()
            .testTag("photo-viewer"),
        containerColor = MaterialTheme.colorScheme.background,
        floatingActionButton = {
            Box(
                modifier = Modifier
                    .animeKitSharedTransitionOverlay()
                    .animateFloatingActionButton(
                        visible = bottomToolbarVisible,
                        alignment = Alignment.BottomCenter,
                        scaleAnimationSpec = if (reduceMotion) snap() else null,
                        alphaAnimationSpec = if (reduceMotion) snap() else null,
                    ),
            ) {
                currentItem?.let { item ->
                    if (isDuplicateComparison) {
                        DuplicateComparisonToolbar(
                            enabled = item.canKeepAsDuplicateKeeper && !uiState.isBusy,
                            onKeepCurrent = { isKeepDialogVisible = true },
                        )
                    } else {
                        ViewerFloatingToolbar(
                            isBusy = uiState.isBusy,
                            onChangeCharacter = { onChangeCharacter(item.id) },
                            onRemoveOrDelete = { isRemoveDialogVisible = true },
                        )
                    }
                }
            }
        },
        floatingActionButtonPosition = FabPosition.Center,
        snackbarHost = { SnackbarHost(snackbarHostState) },
    ) { innerPadding ->
        Box(Modifier.fillMaxSize()) {
            Box(
                Modifier
                    .fillMaxSize()
                    .consumeWindowInsets(innerPadding),
            ) {
                when {
                    uiState.isLoading -> {
                        CircularProgressIndicator(Modifier.align(Alignment.Center))
                    }
                    items.isEmpty() -> Unit
                    else -> {
                        HorizontalPager(
                            state = pagerState,
                            modifier = Modifier.fillMaxSize(),
                            key = { page -> items[page].id },
                        ) { page ->
                            val item = items[page]
                            PhotoViewerPage(
                                item = item,
                                containerTransformItemId = initialItemId.takeIf { itemId ->
                                    itemId == item.id
                                },
                                showAnnotations = chromeVisible && !sharedTransitionActive,
                                showCharacterNames = (snapshot?.registeredCharacterCount ?: 0) >= 2,
                                onToggleChrome = { chromeVisible = !chromeVisible },
                                onDecodeFailed = onDecodeFailed,
                                onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                            )
                        }
                    }
                }
            }

            AnimatedVisibility(
                visible = chromeVisible,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .animeKitSharedTransitionOverlay(),
                enter = chromeEnter,
                exit = chromeExit,
            ) {
                ViewerTopBar(
                    title = currentItem?.title ?: snapshot?.title.orEmpty(),
                    subtitle = currentItem?.subtitle.orEmpty(),
                    position = if (items.isEmpty()) {
                        ""
                    } else {
                        stringResource(R.string.viewer_position, currentIndex + 1, items.size)
                    },
                    canReanalyze = currentItem != null &&
                        !isDuplicateComparison &&
                        snapshot?.analysisIsActive != true &&
                        !uiState.isBusy,
                    showOverflow = !isDuplicateComparison,
                    overflowExpanded = overflowExpanded,
                    onOverflowExpandedChange = { overflowExpanded = it },
                    onNavigateBack = onNavigateBack,
                    onReanalyze = { currentItemId.let(onReanalyze) },
                )
            }
        }
    }

    if (isRemoveDialogVisible && currentItem != null && currentItem.removeAction != null) {
        RemoveConfirmationDialog(
            item = currentItem,
            isBusy = uiState.isBusy,
            onRemove = {
                isRemoveDialogVisible = false
                onRemove(currentItem.id)
            },
            onDeleteOriginal = {
                isRemoveDialogVisible = false
                onDeleteOriginal(currentItem.id)
            },
            onDismiss = { isRemoveDialogVisible = false },
        )
    }
    if (isKeepDialogVisible && currentItem != null) {
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isKeepDialogVisible = false },
            title = { Text(stringResource(R.string.keep_current_confirmation)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        isKeepDialogVisible = false
                        onKeepCurrent(currentItem.id)
                    },
                    modifier = Modifier.testTag("viewer-keep-confirm"),
                ) {
                    Text(stringResource(R.string.merge_duplicates))
                }
            },
            dismissButton = {
                TextButton(onClick = { isKeepDialogVisible = false }) {
                    Text(stringResource(R.string.cancel))
                }
            },
        )
    }
}

@Composable
private fun ViewerTopBar(
    title: String,
    subtitle: String,
    position: String,
    canReanalyze: Boolean,
    showOverflow: Boolean,
    overflowExpanded: Boolean,
    onOverflowExpandedChange: (Boolean) -> Unit,
    onNavigateBack: () -> Unit,
    onReanalyze: () -> Unit,
) {
    TopAppBar(
        modifier = Modifier.testTag("viewer-chrome-top"),
        title = {
            Column(Modifier.semantics { contentDescription = "$title $subtitle $position" }) {
                Text(title)
                if (subtitle.isNotEmpty()) {
                    Text(
                        text = subtitle,
                        modifier = Modifier.testTag("viewer-subtitle"),
                        style = MaterialTheme.typography.labelMedium,
                    )
                }
                if (position.isNotEmpty()) {
                    Text(
                        text = position,
                        modifier = Modifier.testTag("viewer-position"),
                        style = MaterialTheme.typography.labelMedium,
                    )
                }
            }
        },
        navigationIcon = {
            IconButton(onClick = onNavigateBack) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_arrow_back_24),
                    contentDescription = stringResource(DesignSystemR.string.navigate_back),
                )
            }
        },
        actions = {
            if (showOverflow) {
                Box {
                    IconButton(onClick = { onOverflowExpandedChange(true) }) {
                        Icon(
                            painter = painterResource(DesignSystemR.drawable.material_symbol_more_vert_24),
                            contentDescription = stringResource(R.string.open_overflow),
                        )
                    }
                    AnimeKitDropdownMenu(
                        expanded = overflowExpanded,
                        onDismissRequest = { onOverflowExpandedChange(false) },
                    ) {
                        AnimeKitDropdownMenuItem(
                            index = 0,
                            count = 1,
                            text = { Text(stringResource(R.string.reanalyze)) },
                            onClick = {
                                onOverflowExpandedChange(false)
                                onReanalyze()
                            },
                            leadingIcon = {
                                Icon(
                                    painter = painterResource(
                                        DesignSystemR.drawable.material_symbol_refresh_24,
                                    ),
                                    contentDescription = null,
                                )
                            },
                            enabled = canReanalyze,
                        )
                    }
                }
            }
        },
    )
}

@Composable
private fun DuplicateComparisonToolbar(
    enabled: Boolean,
    onKeepCurrent: () -> Unit,
) {
    HorizontalFloatingToolbar(
        expanded = true,
        modifier = Modifier.testTag("viewer-chrome-bottom"),
    ) {
        TextButton(
            onClick = onKeepCurrent,
            enabled = enabled,
            modifier = Modifier.testTag("viewer-keep-current"),
        ) {
            Text(stringResource(R.string.keep_this_photo))
        }
    }
}

@Composable
private fun ViewerFloatingToolbar(
    isBusy: Boolean,
    onChangeCharacter: () -> Unit,
    onRemoveOrDelete: () -> Unit,
) {
    HorizontalFloatingToolbar(
        expanded = true,
        modifier = Modifier.testTag("viewer-chrome-bottom"),
    ) {
        IconButton(onClick = onChangeCharacter, enabled = !isBusy) {
            Icon(
                painter = painterResource(
                    DesignSystemR.drawable.material_symbol_drive_file_move_24,
                ),
                contentDescription = stringResource(R.string.change_character),
            )
        }
        IconButton(onClick = onRemoveOrDelete, enabled = !isBusy) {
            Icon(
                painter = painterResource(DesignSystemR.drawable.material_symbol_delete_24),
                contentDescription = stringResource(R.string.delete),
            )
        }
    }
}

@Composable
private fun RemoveConfirmationDialog(
    item: PhotoViewerItem,
    isBusy: Boolean,
    onRemove: () -> Unit,
    onDeleteOriginal: () -> Unit,
    onDismiss: () -> Unit,
) {
    val isAlbum = item.removeAction == PhotoViewerRemoveAction.RemoveFromAlbum
    AlertDialog(
        onDismissRequest = { if (!isBusy) onDismiss() },
        title = {
            Text(
                stringResource(
                    if (isAlbum) {
                        R.string.confirm_remove_or_delete
                    } else {
                        R.string.confirm_remove_from_review
                    },
                ),
            )
        },
        confirmButton = {
            if (isAlbum && item.canDeleteOriginal) {
                TextButton(onClick = onDeleteOriginal, enabled = !isBusy) {
                    Text(stringResource(R.string.delete))
                }
            }
            TextButton(onClick = onRemove, enabled = !isBusy) {
                Text(
                    stringResource(
                        if (isAlbum) R.string.remove_from_album else R.string.remove,
                    ),
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, enabled = !isBusy) {
                Text(stringResource(R.string.cancel))
            }
        },
    )
}

@Composable
private fun PhotoViewerPage(
    item: PhotoViewerItem,
    containerTransformItemId: String?,
    showAnnotations: Boolean,
    showCharacterNames: Boolean,
    onToggleChrome: () -> Unit,
    onDecodeFailed: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    val context = LocalContext.current
    val zoomableState = rememberZoomableState()
    val imageState = rememberZoomableImageState(zoomableState)
    val request = remember(item.photo.contentUri) {
        ImageRequest.Builder(context)
            .data(item.photo.contentUri)
            .listener(
                onError = { _, result ->
                    val availability = imageLoadFailureAvailability(result.throwable)
                    if (availability != null) {
                        onPhotoAvailabilityChanged(item.photo.id, availability)
                    } else {
                        onDecodeFailed()
                    }
                },
            )
            .build()
    }
    Box(
        Modifier
            .fillMaxSize()
            .testTag("photo-viewer-page-${item.id}"),
    ) {
        ZoomableAsyncImage(
            model = request,
            contentDescription = item.title,
            modifier = Modifier
                .fillMaxSize()
                .then(
                    if (containerTransformItemId != null) {
                        Modifier.photoViewerSharedBounds(
                            itemId = containerTransformItemId,
                            state = AnimeKitContainerTransformState.Expanded,
                        )
                    } else {
                        Modifier
                    },
                ),
            state = imageState,
            contentScale = ContentScale.Fit,
            onClick = { onToggleChrome() },
        )
        if (showAnnotations) {
            PhotoViewerHeadAnnotations(
                heads = item.annotationHeads,
                showCharacterNames = showCharacterNames,
                zoomableState = zoomableState,
            )
        }
    }
}

@Composable
private fun reduceMotionEnabled(): Boolean {
    val context = LocalContext.current
    return Settings.Global.getFloat(
        context.contentResolver,
        Settings.Global.ANIMATOR_DURATION_SCALE,
        1f,
    ) == 0f
}

private fun imageLoadFailureAvailability(error: Throwable): PhotoAvailability? {
    var current: Throwable? = error
    while (current != null) {
        when (current) {
            is SecurityException -> return PhotoAvailability.PermissionRevoked
            is FileNotFoundException -> return PhotoAvailability.Missing
        }
        current = current.cause
    }
    return null
}
