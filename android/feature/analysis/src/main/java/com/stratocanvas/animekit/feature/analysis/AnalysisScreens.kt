package com.stratocanvas.animekit.feature.analysis

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Badge
import androidx.compose.material3.Card
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.PhotoThumbnail
import kotlin.math.roundToInt

@Composable
fun AnalysisStatusScreen(
    run: AnalysisRun?,
    currentPhoto: PhotoAsset?,
    unresolvedGroups: List<UnresolvedGroupSummary>,
    characters: List<CharacterAlbumSummary>,
    onOpenUnresolvedGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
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
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when {
                run?.state == AnalysisRunState.Completed -> Icon(
                    painter = painterResource(
                        DesignSystemR.drawable.material_symbol_check_circle_filled_24,
                    ),
                    contentDescription = null,
                    modifier = Modifier
                        .size(24.dp)
                        .testTag("analysis-completed-icon"),
                )
                run?.isActive == true -> CircularWavyProgressIndicator(
                    progress = { fraction.coerceIn(0f, 1f) },
                    modifier = Modifier.size(24.dp),
                )
            }
            Text(
                text = statusTitle(run?.state),
                modifier = Modifier.weight(1f),
                style = MaterialTheme.typography.titleLarge,
            )
            Column(horizontalAlignment = Alignment.End) {
                Text(
                    text = stringResource(
                        R.string.analysis_percentage,
                        (fraction * 100).roundToInt(),
                    ),
                    style = MaterialTheme.typography.titleMedium,
                )
                Text(
                    text = "$processed/$total",
                    style = MaterialTheme.typography.labelMedium,
                )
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
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedHeadIds by rememberSaveable { mutableStateOf(emptyList<String>()) }

    AnimeKitScreen(
        title = stringResource(R.string.unresolved_cluster_title),
        testTag = "analysis-unresolved-cluster",
        modifier = modifier,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = {
            TextButton(
                onClick = {
                    isSelecting = !isSelecting
                    if (!isSelecting) selectedHeadIds = emptyList()
                },
                enabled = group?.members?.isNotEmpty() == true,
            ) {
                Text(stringResource(R.string.select_photos))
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
                val isSelected = head.id in selectedHeadIds
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .then(
                            if (isSelecting) {
                                Modifier.toggleable(
                                    value = isSelected,
                                    role = Role.Checkbox,
                                    onValueChange = { selected ->
                                        selectedHeadIds = if (selected) {
                                            selectedHeadIds + head.id
                                        } else {
                                            selectedHeadIds - head.id
                                        }
                                    },
                                )
                            } else {
                                Modifier
                            },
                        ),
                ) {
                    PhotoThumbnail(
                        photo = head.photo,
                        onAvailabilityChanged = { availability ->
                            onPhotoAvailabilityChanged(head.photo.id, availability)
                        },
                        modifier = Modifier.fillMaxSize(),
                        cropBounds = head.bounds,
                    )
                    if (isSelecting) {
                        Checkbox(
                            checked = isSelected,
                            onCheckedChange = null,
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .padding(4.dp),
                        )
                    }
                }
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
    Card(
        onClick = { onOpen(group.id) },
        modifier = Modifier
            .width(132.dp)
            .aspectRatio(1f)
            .testTag("analysis-unresolved-${group.id}"),
    ) {
        Box(Modifier.fillMaxSize()) {
            PhotoThumbnail(
                photo = group.representative.photo,
                onAvailabilityChanged = { availability ->
                    onPhotoAvailabilityChanged(group.representative.photo.id, availability)
                },
                modifier = Modifier.fillMaxSize(),
                cropBounds = group.representative.bounds,
            )
            Badge(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(8.dp),
            ) {
                Text(group.members.size.toString())
            }
        }
    }
}
