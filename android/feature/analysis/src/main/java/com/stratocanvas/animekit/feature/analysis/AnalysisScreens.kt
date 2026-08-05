package com.stratocanvas.animekit.feature.analysis

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.PhotoThumbnail

@Composable
fun AnalysisStatusScreen(
    run: AnalysisRun?,
    currentPhoto: PhotoAsset?,
    unresolvedGroups: List<UnresolvedGroupSummary>,
    characters: List<CharacterAlbumSummary>,
    onOpenUnresolvedGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
    onCancelAnalysis: () -> Unit = {},
) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.analysis_status_title),
        testTag = "analysis-status",
        modifier = modifier,
    ) {
        val processed = run?.processedPhotos ?: 0
        val total = run?.totalPhotos ?: 0
        val fraction = run?.progressFraction ?: 0f
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = statusTitle(run?.state),
                modifier = Modifier.weight(1f),
                style = MaterialTheme.typography.titleLarge,
            )
            Text(
                text = "$processed/$total",
                style = MaterialTheme.typography.labelLarge,
            )
        }
        LinearProgressIndicator(
            progress = { fraction.coerceIn(0f, 1f) },
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 16.dp),
        )
        Text(
            text = stringResource(R.string.analysis_percentage, (fraction * 100).toInt()),
            style = MaterialTheme.typography.headlineMedium,
        )
        if (run?.isActive == true) {
            FilledTonalButton(
                onClick = onCancelAnalysis,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 16.dp)
                    .testTag("analysis-status-cancel"),
            ) {
                Text(stringResource(R.string.cancel_analysis))
            }
        }
        when {
            run?.isActive == true && currentPhoto != null -> {
                PhotoThumbnail(
                    photo = currentPhoto,
                    onAvailabilityChanged = { availability ->
                        onPhotoAvailabilityChanged(currentPhoto.id, availability)
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 20.dp)
                        .aspectRatio(1.25f)
                        .clip(RoundedCornerShape(20.dp))
                        .testTag("analysis-current-photo"),
                    contentScale = ContentScale.Crop,
                )
            }
            run?.isTerminal == true && unresolvedGroups.isNotEmpty() -> {
                Text(
                    text = stringResource(R.string.analysis_review_required),
                    modifier = Modifier.padding(top = 24.dp, bottom = 12.dp),
                    style = MaterialTheme.typography.titleLarge,
                )
                LazyRow(
                    contentPadding = PaddingValues(end = 24.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    items(unresolvedGroups, key = UnresolvedGroupSummary::id) { group ->
                        AnalysisUnresolvedCard(
                            group = group,
                            onOpen = onOpenUnresolvedGroup,
                            onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                        )
                    }
                }
            }
        }
        if (run?.isTerminal == true) {
            characters.forEach { character ->
                AnalysisCharacterResults(
                    character = character,
                    onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                )
            }
        }
        run?.lastError?.takeIf(String::isNotBlank)?.let { error ->
            Text(
                text = error,
                modifier = Modifier.padding(top = 16.dp),
                color = MaterialTheme.colorScheme.error,
                style = MaterialTheme.typography.bodyMedium,
            )
        }
    }
}

@Composable
private fun AnalysisCharacterResults(
    character: CharacterAlbumSummary,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Text(
        text = character.name,
        modifier = Modifier
            .padding(top = 24.dp, bottom = 12.dp)
            .testTag("analysis-character-${character.id}"),
        style = MaterialTheme.typography.titleLarge,
    )
    LazyRow(
        contentPadding = PaddingValues(end = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        items(character.heads, key = { head -> head.id }) { head ->
            PhotoThumbnail(
                photo = head.photo,
                onAvailabilityChanged = { availability ->
                    onPhotoAvailabilityChanged(head.photo.id, availability)
                },
                modifier = Modifier
                    .width(132.dp)
                    .aspectRatio(1f)
                    .clip(RoundedCornerShape(16.dp)),
                cropBounds = head.bounds,
            )
        }
    }
}

@Composable
private fun statusTitle(state: AnalysisRunState?): String = when (state) {
    AnalysisRunState.Queued, null -> stringResource(R.string.analysis_preparing)
    AnalysisRunState.Running,
    AnalysisRunState.Retrying,
    -> stringResource(R.string.analysis_running)
    AnalysisRunState.Completed -> stringResource(R.string.analysis_completed)
    AnalysisRunState.Failed -> stringResource(R.string.analysis_failed)
    AnalysisRunState.Cancelled -> stringResource(R.string.analysis_cancelled)
}

@Composable
fun AnalysisUnresolvedClusterScreen(
    group: UnresolvedGroupSummary?,
    onNavigateBack: () -> Unit,
    onAssign: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.unresolved_cluster_title),
        testTag = "analysis-unresolved-cluster",
        modifier = modifier,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = {
            FilledTonalButton(
                onClick = { group?.id?.let(onAssign) },
                enabled = group != null,
            ) {
                Text(stringResource(R.string.assign_character))
            }
        },
    ) { padding ->
        LazyVerticalGrid(
            columns = GridCells.Adaptive(112.dp),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(group?.members.orEmpty(), key = { head -> head.id }) { head ->
                PhotoThumbnail(
                    photo = head.photo,
                    onAvailabilityChanged = { availability ->
                        onPhotoAvailabilityChanged(head.photo.id, availability)
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clip(RoundedCornerShape(12.dp)),
                    cropBounds = head.bounds,
                )
            }
        }
    }
}

@Composable
private fun AnalysisUnresolvedCard(
    group: UnresolvedGroupSummary,
    onOpen: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Box(
        modifier = Modifier
            .width(132.dp)
            .aspectRatio(1f)
            .clip(RoundedCornerShape(16.dp))
            .clickable { onOpen(group.id) }
            .testTag("analysis-unresolved-${group.id}"),
    ) {
        PhotoThumbnail(
            photo = group.representative.photo,
            onAvailabilityChanged = { availability ->
                onPhotoAvailabilityChanged(group.representative.photo.id, availability)
            },
            modifier = Modifier.fillMaxSize(),
            cropBounds = group.representative.bounds,
        )
        Text(
            text = group.members.size.toString(),
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(8.dp),
            color = Color.White,
            fontWeight = FontWeight.Bold,
            style = MaterialTheme.typography.labelLarge,
        )
    }
}
