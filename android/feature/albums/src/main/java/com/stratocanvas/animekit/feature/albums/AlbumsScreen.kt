package com.stratocanvas.animekit.feature.albums

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FabPosition
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedListItem
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaMetadataOverlay
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.plus
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import com.stratocanvas.animekit.core.media.PhotoThumbnail
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AlbumsScreen(
    uiState: AlbumsUiState,
    onOpenSettings: () -> Unit,
    onAddPhotos: () -> Unit,
    onRequestPhotoAccess: () -> Unit,
    onOpenUnresolved: () -> Unit,
    onOpenDuplicates: () -> Unit,
    onOpenCharacter: (Long) -> Unit,
    onOpenAnalysisStatus: () -> Unit,
    onDismissAnalysisToolbar: () -> Unit,
    onRetryMediaSync: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onMessageShown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val snackbarHostState = remember { SnackbarHostState() }
    val messageText = when (val message = uiState.message) {
        is AlbumsMessage.PickerImportFailed -> stringResource(
            R.string.picker_import_failed,
            message.failureCount,
        )
        AlbumsMessage.PickerImportFailedCompletely ->
            stringResource(R.string.picker_import_failed_completely)
        AlbumsMessage.CharacterAssignmentFailed ->
            stringResource(R.string.character_assignment_failed)
        AlbumsMessage.CharacterCreationFailed ->
            stringResource(R.string.character_creation_failed)
        AlbumsMessage.AnalysisCancellationFailed ->
            stringResource(R.string.analysis_cancellation_failed)
        AlbumsMessage.DuplicateDeletionUnavailable ->
            stringResource(R.string.duplicate_deletion_unavailable)
        AlbumsMessage.DuplicateDeletionFailed ->
            stringResource(R.string.duplicate_deletion_failed)
        null -> ""
    }
    LaunchedEffect(uiState.message) {
        if (uiState.message != null) {
            snackbarHostState.showSnackbar(messageText)
            onMessageShown()
        }
    }

    AnimeKitScreen(
        title = "",
        testTag = "albums",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Small,
        actions = {
            IconButton(onClick = onOpenSettings) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_settings_24),
                    contentDescription = stringResource(R.string.open_settings),
                )
            }
            FilledIconButton(onClick = onAddPhotos) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_add_24),
                    contentDescription = stringResource(R.string.add_photos),
                )
            }
        },
        floatingActionButton = {
            if (uiState.isAnalysisToolbarVisible) {
                uiState.analysisRun?.let { run ->
                    AnalysisStatusToolbar(
                        run = run,
                        onOpen = onOpenAnalysisStatus,
                        onDismiss = onDismissAnalysisToolbar,
                    )
                }
            }
        },
        floatingActionButtonPosition = FabPosition.Center,
        snackbarHostState = snackbarHostState,
    ) { padding ->
        Box(
            modifier = Modifier.fillMaxSize(),
        ) {
            AlbumsGrid(
                uiState = uiState,
                onRequestPhotoAccess = onRequestPhotoAccess,
                onOpenUnresolved = onOpenUnresolved,
                onOpenDuplicates = onOpenDuplicates,
                onOpenCharacter = onOpenCharacter,
                onRetryMediaSync = onRetryMediaSync,
                onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                scaffoldPadding = padding,
                modifier = Modifier
                    .widthIn(max = 1200.dp)
                    .fillMaxSize()
                    .align(Alignment.TopCenter),
            )
        }
    }
}

@Composable
private fun AlbumsGrid(
    uiState: AlbumsUiState,
    onRequestPhotoAccess: () -> Unit,
    onOpenUnresolved: () -> Unit,
    onOpenDuplicates: () -> Unit,
    onOpenCharacter: (Long) -> Unit,
    onRetryMediaSync: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    scaffoldPadding: PaddingValues,
    modifier: Modifier = Modifier,
) {
    val showSyncFailureRow = uiState.mediaStatus is MediaLibraryStatus.Failed &&
        uiState.overview.characters.isNotEmpty()
    val showActionList = uiState.overview.unresolvedGroupCount > 0 ||
        uiState.overview.duplicateGroupCount > 0 ||
        showSyncFailureRow

    LazyVerticalGrid(
        columns = GridCells.Adaptive(150.dp),
        modifier = modifier.consumeWindowInsets(scaffoldPadding),
        contentPadding = scaffoldPadding + PaddingValues(16.dp),
        horizontalArrangement = Arrangement.spacedBy(
            AnimeKitMediaGridDefaults.AlbumColumnSpacing,
        ),
        verticalArrangement = Arrangement.spacedBy(AnimeKitMediaGridDefaults.AlbumRowSpacing),
    ) {
        if (uiState.permission != PhotoLibraryAccess.Full) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                PhotoPermissionRow(
                    access = uiState.permission,
                    onClick = onRequestPhotoAccess,
                )
            }
        }

        if (showActionList) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                AlbumsActionList(
                    unresolvedGroupCount = uiState.overview.unresolvedGroupCount,
                    duplicateGroupCount = uiState.overview.duplicateGroupCount,
                    showSyncFailure = showSyncFailureRow,
                    onOpenUnresolved = onOpenUnresolved,
                    onOpenDuplicates = onOpenDuplicates,
                    onRetryMediaSync = onRetryMediaSync,
                )
            }
        }

        when {
            uiState.mediaStatus == MediaLibraryStatus.InitialSyncing &&
                uiState.overview.characters.isEmpty() -> {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(320.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier.testTag("albums-initial-progress"),
                        )
                    }
                }
            }
            uiState.mediaStatus is MediaLibraryStatus.Failed &&
                uiState.overview.characters.isEmpty() -> {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    AlbumsSyncFailure(onRetry = onRetryMediaSync)
                }
            }
            uiState.overview.characters.isEmpty() -> {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(320.dp)
                            .testTag("albums-empty"),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = stringResource(R.string.no_albums_yet),
                            style = MaterialTheme.typography.titleLarge,
                        )
                    }
                }
            }
            else -> items(
                items = uiState.overview.characters,
                key = CharacterAlbumSummary::id,
            ) { character ->
                CharacterAlbumCard(
                    character = character,
                    onClick = { onOpenCharacter(character.id) },
                    onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                )
            }
        }
    }
}

@Composable
private fun PhotoPermissionRow(
    access: PhotoLibraryAccess,
    onClick: () -> Unit,
) {
    val action = if (access == PhotoLibraryAccess.Partial) {
        stringResource(R.string.manage_photo_access)
    } else {
        stringResource(R.string.allow_photo_access)
    }
    Button(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Text(text = action)
    }
}

@Composable
private fun ReviewRow(
    index: Int,
    itemCount: Int,
    @DrawableRes leadingIconRes: Int,
    title: String,
    trailingCount: Int,
    testTag: String,
    onClick: () -> Unit,
) {
    SegmentedListItem(
        onClick = onClick,
        shapes = ListItemDefaults.segmentedShapes(index = index, count = itemCount),
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag),
        leadingContent = {
            Icon(
                painter = painterResource(leadingIconRes),
                contentDescription = null,
            )
        },
        trailingContent = {
            Text(
                text = trailingCount.toString(),
                style = MaterialTheme.typography.labelLarge,
            )
        },
    ) {
        Text(title)
    }
}

@Composable
private fun AlbumsActionList(
    unresolvedGroupCount: Int,
    duplicateGroupCount: Int,
    showSyncFailure: Boolean,
    onOpenUnresolved: () -> Unit,
    onOpenDuplicates: () -> Unit,
    onRetryMediaSync: () -> Unit,
) {
    val hasUnresolvedGroups = unresolvedGroupCount > 0
    val hasDuplicateGroups = duplicateGroupCount > 0
    val itemCount = listOf(hasUnresolvedGroups, hasDuplicateGroups, showSyncFailure).count { it }
    val duplicateIndex = if (hasUnresolvedGroups) 1 else 0
    val syncFailureIndex = duplicateIndex + if (hasDuplicateGroups) 1 else 0

    Column(
        verticalArrangement = Arrangement.spacedBy(ListItemDefaults.SegmentedGap),
    ) {
        if (unresolvedGroupCount > 0) {
            ReviewRow(
                index = 0,
                itemCount = itemCount,
                leadingIconRes = DesignSystemR.drawable.material_symbol_person_alert_24,
                title = stringResource(R.string.review_required),
                trailingCount = unresolvedGroupCount,
                testTag = "unresolved-review-row",
                onClick = onOpenUnresolved,
            )
        }
        if (duplicateGroupCount > 0) {
            ReviewRow(
                index = duplicateIndex,
                itemCount = itemCount,
                leadingIconRes = DesignSystemR.drawable.material_symbol_content_copy_24,
                title = stringResource(R.string.duplicates),
                trailingCount = duplicateGroupCount,
                testTag = "duplicate-review-row",
                onClick = onOpenDuplicates,
            )
        }
        if (showSyncFailure) {
            AlbumsSyncFailureRow(
                index = syncFailureIndex,
                count = itemCount,
                onRetry = onRetryMediaSync,
            )
        }
    }
}

@Composable
private fun AlbumsSyncFailure(onRetry: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .height(320.dp)
            .testTag("albums-sync-failed"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(
            text = stringResource(R.string.photo_sync_failed),
            style = MaterialTheme.typography.titleLarge,
        )
        Spacer(Modifier.height(16.dp))
        Button(onClick = onRetry) { Text(stringResource(R.string.retry)) }
    }
}

@Composable
private fun AlbumsSyncFailureRow(
    index: Int,
    count: Int,
    onRetry: () -> Unit,
) {
    SegmentedListItem(
        onClick = onRetry,
        shapes = ListItemDefaults.segmentedShapes(index = index, count = count),
        modifier = Modifier.fillMaxWidth(),
        trailingContent = { Text(stringResource(R.string.retry)) },
    ) {
        Text(stringResource(R.string.photo_sync_failed))
    }
}

@Composable
private fun CharacterAlbumCard(
    character: CharacterAlbumSummary,
    onClick: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Card(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .height(180.dp)
            .animeKitContainerTransform(
                key = "character-album-${character.id}",
                state = AnimeKitContainerTransformState.Collapsed,
            )
            .semantics { contentDescription = character.name }
            .testTag("character-card-${character.id}"),
        shape = AnimeKitMediaGridDefaults.AlbumItemShape,
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            character.representativePhoto?.let { photo ->
                PhotoThumbnail(
                    photo = photo,
                    onAvailabilityChanged = { availability ->
                        onPhotoAvailabilityChanged(photo.id, availability)
                    },
                    modifier = Modifier
                        .fillMaxSize(),
                    contentScale = ContentScale.Crop,
                    cropBounds = character.representativeHeadBounds,
                )
            }
            AnimeKitMediaMetadataOverlay(
                title = character.name,
                trailingText = null,
                modifier = Modifier.align(Alignment.BottomStart),
            )
        }
    }
}

@Composable
private fun AnalysisStatusToolbar(
    run: AnalysisRun,
    onOpen: () -> Unit,
    onDismiss: () -> Unit,
) {
    HorizontalFloatingToolbar(
        expanded = true,
        modifier = Modifier.testTag("analysis-toolbar"),
    ) {
        TextButton(onClick = onOpen) {
            when {
                run.state == AnalysisRunState.Completed -> Icon(
                    painter = painterResource(
                        DesignSystemR.drawable.material_symbol_check_circle_filled_24,
                    ),
                    contentDescription = null,
                    modifier = Modifier
                        .size(24.dp)
                        .testTag("analysis-completed-icon"),
                )
                run.state in ACTIVE_ANALYSIS_STATES -> CircularWavyProgressIndicator(
                    progress = { run.progressFraction },
                    modifier = Modifier.size(24.dp),
                )
            }
            if (run.state == AnalysisRunState.Completed || run.state in ACTIVE_ANALYSIS_STATES) {
                Spacer(Modifier.size(10.dp))
            }
            Text(analysisStatusTitle(run.state))
            if (run.state in ACTIVE_ANALYSIS_STATES || run.state == AnalysisRunState.Completed) {
                Text(
                    text = "  ${analysisToolbarProgress(run)}",
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
        IconButton(onClick = onDismiss) {
            Icon(
                painter = painterResource(DesignSystemR.drawable.material_symbol_close_24),
                contentDescription = stringResource(R.string.dismiss_analysis_status),
            )
        }
    }
}

@Composable
private fun analysisToolbarProgress(run: AnalysisRun): String = if (run.totalPhotos > 0) {
    stringResource(R.string.analysis_percentage, (run.progressFraction * 100).roundToInt())
} else {
    stringResource(R.string.analysis_preparing)
}

@Composable
internal fun analysisStatusTitle(state: AnalysisRunState): String = when (state) {
    AnalysisRunState.Queued -> stringResource(R.string.analysis_preparing)
    AnalysisRunState.Running,
    AnalysisRunState.Retrying,
    -> stringResource(R.string.analysis_running)
    AnalysisRunState.Completed -> stringResource(R.string.analysis_completed)
    AnalysisRunState.Failed -> stringResource(R.string.analysis_failed)
    AnalysisRunState.Cancelled -> stringResource(R.string.analysis_cancelled)
}

private val ACTIVE_ANALYSIS_STATES = setOf(
    AnalysisRunState.Queued,
    AnalysisRunState.Running,
    AnalysisRunState.Retrying,
)
