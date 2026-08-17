@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.stratocanvas.animekit.feature.analysis

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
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
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformScale
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaMetadataOverlay
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBoundsKey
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
            run?.isTerminal == true && unresolvedGroups.isNotEmpty() -> {
                Text(
                    text = stringResource(R.string.analysis_review_required),
                    modifier = Modifier.padding(top = 24.dp, bottom = 12.dp),
                    style = MaterialTheme.typography.titleLarge,
                )
                HorizontalUncontainedCarousel(
                    state = rememberCarouselState { unresolvedGroups.size },
                    itemWidth = 104.dp,
                    modifier = Modifier.fillMaxWidth().height(104.dp),
                    itemSpacing = 12.dp,
                    contentPadding = PaddingValues(end = 24.dp),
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
            characters.forEach { character ->
                AnalysisCharacterResults(
                    character = character,
                    onOpenPhoto = { photoId -> onOpenCharacterPhoto(character.id, photoId) },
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
    onOpenPhoto: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Text(
        text = character.name,
        modifier = Modifier
            .padding(top = 24.dp, bottom = 12.dp)
            .testTag("analysis-character-${character.id}"),
        style = MaterialTheme.typography.titleLarge,
    )
    HorizontalUncontainedCarousel(
        state = rememberCarouselState { character.heads.size },
        itemWidth = 104.dp,
        modifier = Modifier.fillMaxWidth().height(104.dp),
        itemSpacing = 12.dp,
        contentPadding = PaddingValues(end = 24.dp),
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

    AnimeKitScreen(
        title = stringResource(R.string.unresolved_cluster_title),
        testTag = "analysis-unresolved-cluster",
        modifier = group?.let {
            modifier.animeKitContainerTransform(
                key = "analysis-unresolved-cluster-${it.id}",
                state = AnimeKitContainerTransformState.Expanded,
                scale = AnimeKitContainerTransformScale.PartialScreen,
            )
        } ?: modifier,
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
            columns = GridCells.Fixed(3),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(vertical = AnimeKitMediaGridDefaults.PhotoSpacing),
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
        modifier = modifier
            .animeKitContainerTransform(
                key = "analysis-unresolved-cluster-${group.id}",
                state = AnimeKitContainerTransformState.Collapsed,
                scale = AnimeKitContainerTransformScale.PartialScreen,
            )
            .testTag("analysis-unresolved-${group.id}"),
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
