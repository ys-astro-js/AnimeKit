package com.stratocanvas.animekit.feature.duplicates

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.media.PhotoThumbnail

@Composable
fun DuplicateImagesScreen(
    groups: List<DuplicateGroupSummary>,
    onNavigateBack: () -> Unit,
    onMergeGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.duplicates_title),
        testTag = "duplicates",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
    ) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            items(groups, key = DuplicateGroupSummary::id) { group ->
                DuplicateGroup(group, onMergeGroup, onPhotoAvailabilityChanged)
            }
        }
    }
}

@Composable
private fun DuplicateGroup(
    group: DuplicateGroupSummary,
    onMergeGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("duplicate-group-${group.id}"),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = stringResource(R.string.duplicate_count, group.photos.size),
            modifier = Modifier.padding(horizontal = 16.dp),
            style = MaterialTheme.typography.titleMedium,
        )
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(group.photos, key = { photo -> photo.id }) { photo ->
                Box {
                    PhotoThumbnail(
                        photo = photo,
                        onAvailabilityChanged = { availability ->
                            onPhotoAvailabilityChanged(photo.id, availability)
                        },
                        modifier = Modifier
                            .fillParentMaxWidth(0.42f)
                            .aspectRatio(1f)
                            .clip(RoundedCornerShape(12.dp)),
                    )
                    if (photo.id == group.recommendedKeeper?.id) {
                        Text(
                            text = stringResource(R.string.recommended_keeper),
                            modifier = Modifier
                                .align(Alignment.BottomStart)
                                .padding(8.dp),
                            color = Color.White,
                            style = MaterialTheme.typography.labelMedium,
                        )
                    }
                }
            }
        }
        FilledTonalButton(
            onClick = { onMergeGroup(group.id) },
            enabled = group.recommendedKeeper != null && group.photos.size >= 2,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
        ) {
            Text(stringResource(R.string.merge_duplicates))
        }
    }
}
