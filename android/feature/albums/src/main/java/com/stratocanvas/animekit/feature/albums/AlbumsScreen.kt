package com.stratocanvas.animekit.feature.albums

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import com.stratocanvas.animekit.core.media.PhotoThumbnail
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR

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
    onCancelAnalysis: () -> Unit = {},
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
        title = stringResource(R.string.albums_title),
        testTag = "albums",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationIcon = {
            IconButton(onClick = onOpenSettings) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_settings_24),
                    contentDescription = stringResource(R.string.open_settings),
                )
            }
        },
        actions = {
            IconButton(onClick = onAddPhotos) {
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
                        onCancel = onCancelAnalysis,
                        onDismiss = onDismissAnalysisToolbar,
                    )
                }
            }
        },
        snackbarHostState = snackbarHostState,
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            AlbumsGrid(
                uiState = uiState,
                onRequestPhotoAccess = onRequestPhotoAccess,
                onOpenUnresolved = onOpenUnresolved,
                onOpenDuplicates = onOpenDuplicates,
                onOpenCharacter = onOpenCharacter,
                onRetryMediaSync = onRetryMediaSync,
                onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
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
    modifier: Modifier = Modifier,
) {
    LazyVerticalGrid(
        columns = GridCells.Adaptive(150.dp),
        modifier = modifier,
        contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (uiState.permission != PhotoLibraryAccess.Full) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                PhotoPermissionRow(
                    access = uiState.permission,
                    onClick = onRequestPhotoAccess,
                )
            }
        }

        if (uiState.overview.unresolvedGroupCount > 0) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                ReviewRow(
                    title = stringResource(R.string.review_required),
                    count = uiState.overview.unresolvedGroupCount,
                    testTag = "unresolved-review-row",
                    onClick = onOpenUnresolved,
                )
            }
        }
        if (uiState.overview.duplicateGroupCount > 0) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                ReviewRow(
                    title = stringResource(R.string.duplicates),
                    count = uiState.overview.duplicateGroupCount,
                    testTag = "duplicate-review-row",
                    onClick = onOpenDuplicates,
                )
            }
        }
        if (uiState.mediaStatus is MediaLibraryStatus.Failed &&
            uiState.overview.characters.isNotEmpty()
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                AlbumsSyncFailureRow(onRetry = onRetryMediaSync)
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
    Card(modifier = Modifier.fillMaxWidth()) {
        TextButton(
            onClick = onClick,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
        ) {
            Text(text = action, style = MaterialTheme.typography.bodyLarge)
        }
    }
}

@Composable
private fun ReviewRow(
    title: String,
    count: Int,
    testTag: String,
    onClick: () -> Unit,
) {
    Card(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, modifier = Modifier.weight(1f))
            Text(
                text = count.toString(),
                style = MaterialTheme.typography.labelLarge,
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
private fun AlbumsSyncFailureRow(onRetry: () -> Unit) {
    Card(modifier = Modifier.fillMaxWidth()) {
        TextButton(
            onClick = onRetry,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
        ) {
            Text(
                text = stringResource(R.string.photo_sync_failed),
                modifier = Modifier.weight(1f),
            )
            Text(stringResource(R.string.retry))
        }
    }
}

@Composable
private fun CharacterAlbumCard(
    character: CharacterAlbumSummary,
    onClick: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    val shape = RoundedCornerShape(16.dp)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(180.dp)
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceContainerHighest)
            .clickable(onClick = onClick)
            .semantics { contentDescription = character.name }
            .testTag("character-card-${character.id}"),
    ) {
        character.representativePhoto?.let { photo ->
            PhotoThumbnail(
                photo = photo,
                onAvailabilityChanged = { availability ->
                    onPhotoAvailabilityChanged(photo.id, availability)
                },
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Crop,
                cropBounds = character.representativeHeadBounds,
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(72.dp)
                .align(Alignment.BottomCenter)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(Color.Transparent, Color.Black.copy(alpha = 0.62f)),
                    ),
                ),
        )
        Text(
            text = character.name,
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(start = 16.dp, end = 12.dp, bottom = 12.dp),
            color = Color.White,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.titleMedium,
        )
    }
}

@Composable
private fun AnalysisStatusToolbar(
    run: AnalysisRun,
    onOpen: () -> Unit,
    onCancel: () -> Unit,
    onDismiss: () -> Unit,
) {
    HorizontalFloatingToolbar(
        expanded = true,
        modifier = Modifier.testTag("analysis-toolbar"),
    ) {
        TextButton(onClick = onOpen) {
            if (run.state in ACTIVE_ANALYSIS_STATES) {
                CircularProgressIndicator(
                    progress = { run.progressFraction },
                    modifier = Modifier.size(20.dp),
                    strokeWidth = 2.dp,
                )
                Spacer(Modifier.size(10.dp))
            }
            Text(analysisStatusTitle(run.state))
            if (run.state == AnalysisRunState.Running || run.state == AnalysisRunState.Retrying) {
                Text(
                    text = "  ${run.processedPhotos}/${run.totalPhotos}",
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
        if (run.isActive) {
            TextButton(
                onClick = onCancel,
                modifier = Modifier.testTag("analysis-cancel"),
            ) {
                Text(stringResource(R.string.cancel_analysis))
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
