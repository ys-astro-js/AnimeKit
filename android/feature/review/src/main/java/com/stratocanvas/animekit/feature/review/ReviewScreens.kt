package com.stratocanvas.animekit.feature.review

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Badge
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.PhotoThumbnail

@Composable
fun UnresolvedScreen(
    groups: List<UnresolvedGroupSummary>,
    onNavigateBack: () -> Unit,
    onOpenGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.unresolved_title),
        testTag = "unresolved",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
    ) { padding ->
        LazyVerticalGrid(
            columns = GridCells.Adaptive(132.dp),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(groups, key = UnresolvedGroupSummary::id) { group ->
                UnresolvedGroupCard(group, onOpenGroup, onPhotoAvailabilityChanged)
            }
        }
    }
}

@Composable
fun UnresolvedClusterScreen(
    group: UnresolvedGroupSummary?,
    onNavigateBack: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedHeadIds by rememberSaveable { mutableStateOf(emptyList<String>()) }

    AnimeKitScreen(
        title = stringResource(R.string.unresolved_title),
        testTag = "unresolved-cluster",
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
                        contentScale = ContentScale.Crop,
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
fun CharacterAssignmentScreen(
    characters: List<CharacterAlbumSummary>,
    onAssign: (Long) -> Unit,
    onAddCharacter: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.character_assignment_title),
        testTag = "character-assignment",
        modifier = modifier,
    ) {
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 360.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(characters, key = CharacterAlbumSummary::id) { character ->
                Card(
                    onClick = { onAssign(character.id) },
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("assign-character-${character.id}"),
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillParentMaxWidth(0.18f)
                                .aspectRatio(1f)
                                .clip(RoundedCornerShape(10.dp)),
                        ) {
                            character.representativePhoto?.let { photo ->
                                PhotoThumbnail(
                                    photo = photo,
                                    onAvailabilityChanged = { availability ->
                                        onPhotoAvailabilityChanged(photo.id, availability)
                                    },
                                    modifier = Modifier.fillMaxSize(),
                                    cropBounds = character.representativeHeadBounds,
                                )
                            }
                        }
                        Text(
                            text = character.name,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            style = MaterialTheme.typography.titleMedium,
                        )
                    }
                }
            }
        }
        FilledTonalButton(
            onClick = onAddCharacter,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 12.dp),
        ) {
            Text(stringResource(R.string.add_character))
        }
    }
}

@Composable
fun NewCharacterScreen(
    onCreate: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    var label by rememberSaveable { mutableStateOf("") }
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.new_character_title),
        testTag = "new-character",
        modifier = modifier,
    ) {
        OutlinedTextField(
            value = label,
            onValueChange = { label = it },
            modifier = Modifier.fillMaxWidth(),
            label = { Text(stringResource(R.string.character_name)) },
            singleLine = true,
        )
        FilledTonalButton(
            onClick = { onCreate(label.trim()) },
            enabled = label.isNotBlank(),
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 12.dp),
        ) {
            Text(stringResource(R.string.create_character))
        }
    }
}

@Composable
private fun UnresolvedGroupCard(
    group: UnresolvedGroupSummary,
    onOpenGroup: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Card(
        onClick = { onOpenGroup(group.id) },
        modifier = Modifier.testTag("unresolved-group-${group.id}"),
    ) {
        Box(modifier = Modifier.fillMaxWidth()) {
            PhotoThumbnail(
                photo = group.representative.photo,
                onAvailabilityChanged = { availability ->
                    onPhotoAvailabilityChanged(group.representative.photo.id, availability)
                },
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f),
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
