@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.stratocanvas.animekit.feature.analysis

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.carousel.HorizontalUncontainedCarousel
import androidx.compose.material3.carousel.rememberCarouselState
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
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaMetadataOverlay
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.lazyGridDragSelection
import com.stratocanvas.animekit.core.designsystem.longPressSelectionAction
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBoundsKey
import com.stratocanvas.animekit.core.designsystem.plus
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
    onOpenCurrentPhoto: (String) -> Unit,
    onOpenCharacterPhoto: (Long, String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    currentPhotoViewerItemId: String?,
    modifier: Modifier = Modifier,
) {
    val processed = run?.processedPhotos ?: 0
    val total = run?.totalPhotos ?: 0
    val fraction = run?.progressFraction ?: 0f
    LazyColumn(
        modifier = modifier
            .fillMaxWidth()
            .testTag("analysis-status"),
        contentPadding = PaddingValues(vertical = 12.dp),
    ) {
        item {
            Text(
                text = stringResource(R.string.analysis_status_title),
                modifier = Modifier.padding(start = 24.dp, end = 24.dp, bottom = 16.dp),
                style = MaterialTheme.typography.headlineSmall,
            )
        }
        item {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 24.dp),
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
        }
        if (run?.isActive == true && currentPhoto != null) {
            item {
                PhotoThumbnail(
                    photo = currentPhoto,
                    onAvailabilityChanged = { availability ->
                        onPhotoAvailabilityChanged(currentPhoto.id, availability)
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 24.dp, top = 20.dp, end = 24.dp)
                        .aspectRatio(1.25f)
                        .then(
                            if (currentPhotoViewerItemId != null) {
                                Modifier.animeKitContainerTransform(
                                    key = photoViewerSharedBoundsKey(currentPhotoViewerItemId),
                                    state = AnimeKitContainerTransformState.Collapsed,
                                    collapsedCornerRadius = 20.dp,
                                )
                            } else {
                                Modifier
                            },
                        )
                        .clip(RoundedCornerShape(20.dp))
                        .clickable { onOpenCurrentPhoto(currentPhoto.id) }
                        .testTag("analysis-current-photo"),
                    contentScale = ContentScale.Crop,
                )
            }
        } else if (run?.isTerminal == true && unresolvedGroups.isNotEmpty()) {
            item {
                Text(
                    text = stringResource(R.string.analysis_review_required),
                    modifier = Modifier.padding(
                        start = 24.dp,
                        top = 24.dp,
                        end = 24.dp,
                        bottom = 12.dp,
                    ),
                    style = MaterialTheme.typography.titleLarge,
                )
            }
            item {
                HorizontalUncontainedCarousel(
                    state = rememberCarouselState { unresolvedGroups.size },
                    itemWidth = 104.dp,
                    modifier = Modifier.fillMaxWidth().height(104.dp),
                    itemSpacing = 12.dp,
                    contentPadding = PaddingValues(horizontal = 24.dp),
                ) { index ->
                    val group = unresolvedGroups[index]
                    AnalysisUnresolvedCard(
                        group = group,
                        onOpen = onOpenUnresolvedGroup,
                        onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                        modifier = Modifier
                            .fillMaxSize()
                            .maskClip(AnimeKitMediaGridDefaults.AlbumItemShape),
                    )
                }
            }
        }
        if (run?.isTerminal == true) {
            items(characters, key = CharacterAlbumSummary::id) { character ->
                AnalysisCharacterResults(
                    character = character,
                    onOpenPhoto = { photoId -> onOpenCharacterPhoto(character.id, photoId) },
                    onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                )
            }
        }
        run?.lastError?.takeIf(String::isNotBlank)?.let { error ->
            item {
                Text(
                    text = error,
                    modifier = Modifier.padding(start = 24.dp, top = 16.dp, end = 24.dp),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
        }
    }
}

@Composable
private fun AnalysisCharacterResults(
    character: CharacterAlbumSummary,
    onOpenPhoto: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Text(
        text = character.name,
        modifier = Modifier
            .padding(start = 24.dp, top = 24.dp, end = 24.dp, bottom = 12.dp)
            .testTag("analysis-character-${character.id}"),
        style = MaterialTheme.typography.titleLarge,
    )
    HorizontalUncontainedCarousel(
        state = rememberCarouselState { character.heads.size },
        itemWidth = 104.dp,
        modifier = Modifier.fillMaxWidth().height(104.dp),
        itemSpacing = 12.dp,
        contentPadding = PaddingValues(horizontal = 24.dp),
    ) { index ->
        val head = character.heads[index]
        PhotoThumbnail(
            photo = head.photo,
            onAvailabilityChanged = { availability ->
                onPhotoAvailabilityChanged(head.photo.id, availability)
            },
            modifier = Modifier
                .fillMaxSize()
                .animeKitContainerTransform(
                    key = photoViewerSharedBoundsKey(head.photo.id),
                    state = AnimeKitContainerTransformState.Collapsed,
                )
                .clickable { onOpenPhoto(head.photo.id) }
                .maskClip(AnimeKitMediaGridDefaults.AlbumItemShape),
            cropBounds = head.bounds,
        )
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
    onOpenPhoto: (String, UnresolvedGroupSummary) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedHeadIds by rememberSaveable { mutableStateOf(emptyList<String>()) }
    val headKeys = group?.members.orEmpty().map { head -> head.id }
    val allHeadIds = headKeys.toSet()
    val gridState = rememberLazyGridState()
    val updateHeadSelection: (String, Boolean) -> Unit = { headId, selected ->
        isSelecting = true
        selectedHeadIds = if (selected) {
            selectedHeadIds + headId
        } else {
            selectedHeadIds - headId
        }
    }

    AnimeKitScreen(
        title = stringResource(R.string.unresolved_cluster_title),
        testTag = "analysis-unresolved-cluster",
        modifier = modifier,
        navigationAction = if (isSelecting) {
            AnimeKitNavigationAction.None
        } else {
            AnimeKitNavigationAction.Back
        },
        onNavigateBack = onNavigateBack,
        navigationIcon = if (isSelecting) {
            {
                IconButton(
                    onClick = {
                        isSelecting = false
                        selectedHeadIds = emptyList()
                    },
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_close_24),
                        contentDescription = stringResource(R.string.close_selection),
                    )
                }
            }
        } else {
            null
        },
    ) { padding ->
        val gridContentPadding = padding + PaddingValues(
            vertical = AnimeKitMediaGridDefaults.PhotoSpacing,
        )
        LazyVerticalGrid(
            columns = GridCells.Fixed(3),
            state = gridState,
            modifier = Modifier
                .fillMaxSize()
                .consumeWindowInsets(padding)
                .lazyGridDragSelection(
                    state = gridState,
                    itemKeys = headKeys,
                    selectedKeys = selectedHeadIds.toSet(),
                    contentPadding = gridContentPadding,
                    enabled = allHeadIds.isNotEmpty(),
                    onSelectionChange = { selection ->
                        isSelecting = true
                        selectedHeadIds = selection.toList()
                    },
                ),
            contentPadding = gridContentPadding,
            horizontalArrangement = Arrangement.spacedBy(AnimeKitMediaGridDefaults.PhotoSpacing),
            verticalArrangement = Arrangement.spacedBy(AnimeKitMediaGridDefaults.PhotoSpacing),
        ) {
            items(group?.members.orEmpty(), key = { head -> head.id }) { head ->
                val isSelected = head.id in selectedHeadIds
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .photoViewerSharedBounds(
                            itemId = head.id,
                            state = AnimeKitContainerTransformState.Collapsed,
                        )
                        .longPressSelectionAction {
                            updateHeadSelection(head.id, !isSelected)
                        }
                        .then(
                            if (isSelecting) {
                                Modifier.toggleable(
                                    value = isSelected,
                                    role = Role.Checkbox,
                                    onValueChange = { selected ->
                                        updateHeadSelection(head.id, selected)
                                    },
                                )
                            } else {
                                Modifier.clickable {
                                    group?.let { onOpenPhoto(head.id, it) }
                                }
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
    modifier: Modifier = Modifier,
) {
    Card(
        onClick = { onOpen(group.id) },
        modifier = modifier.testTag("analysis-unresolved-${group.id}"),
        shape = AnimeKitMediaGridDefaults.AlbumItemShape,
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
            val hasSuggestedCharacter =
                group.recommendedCharacterName != null && group.matchPercentage != null
            AnimeKitMediaMetadataOverlay(
                title = group.recommendedCharacterName.takeIf { hasSuggestedCharacter },
                trailingText = if (hasSuggestedCharacter) {
                    "${group.matchPercentage}%"
                } else {
                    group.members.size.toString()
                },
                modifier = Modifier.align(Alignment.BottomStart),
            )
        }
    }
}
