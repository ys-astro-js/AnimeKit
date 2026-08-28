package com.stratocanvas.animekit.feature.albums

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FabPosition
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.animateFloatingActionButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenu
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenuItem
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.lazyGridDragSelection
import com.stratocanvas.animekit.core.designsystem.longPressSelectionAction
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.plus
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.media.PhotoThumbnail
import com.stratocanvas.animekit.core.media.hasMediaStoreIdentity

data class CharacterDetailUiState(
    val character: CharacterAlbumSummary? = null,
    val isBusy: Boolean = false,
    val notice: CharacterDetailNotice? = null,
)

enum class CharacterDetailOperation {
    Rename,
    DeleteCharacter,
    Reassign,
    RemoveFromAlbum,
}

sealed interface CharacterDetailNotice {
    val id: Long
    val operation: CharacterDetailOperation

    data class Succeeded(
        override val id: Long,
        override val operation: CharacterDetailOperation,
    ) : CharacterDetailNotice

    data class ReviewRefreshFailed(
        override val id: Long,
        override val operation: CharacterDetailOperation,
        val message: String,
    ) : CharacterDetailNotice

    data class Stale(
        override val id: Long,
        override val operation: CharacterDetailOperation,
    ) : CharacterDetailNotice

    data class Failed(
        override val id: Long,
        override val operation: CharacterDetailOperation,
        val message: String?,
    ) : CharacterDetailNotice
}

@Composable
fun CharacterDetailScreen(
    uiState: CharacterDetailUiState,
    onNavigateBack: () -> Unit,
    onRename: (String) -> Unit,
    onDeleteCharacter: () -> Unit,
    onOpenAssignment: (Set<String>) -> Unit,
    onRemoveFromAlbum: (Set<String>) -> Unit,
    onDeleteOriginal: (List<String>) -> Unit,
    onOpenPhoto: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
    organizationCompletionId: Long = 0,
    containerTransformCharacterId: Long? = uiState.character?.id,
) {
    val character = uiState.character
    val photos = character?.photos.orEmpty()
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedPhotoIds by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var isMenuExpanded by rememberSaveable { mutableStateOf(false) }
    var isRenameDialogVisible by rememberSaveable { mutableStateOf(false) }
    var isDeleteDialogVisible by rememberSaveable { mutableStateOf(false) }
    var isRemoveDialogVisible by rememberSaveable { mutableStateOf(false) }
    var renameLabel by rememberSaveable(character?.id) { mutableStateOf(character?.name.orEmpty()) }
    val snackbarHostState = remember { androidx.compose.material3.SnackbarHostState() }
    val staleMessage = stringResource(R.string.character_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.character_review_refresh_failed)
    val mutationFailureMessage = stringResource(R.string.character_mutation_failed)
    val selectedHeadIds = character?.heads.orEmpty()
        .filter { head -> head.photo.id in selectedPhotoIds }
        .mapTo(mutableSetOf()) { head -> head.id }
    val allPhotoIds = photos.mapTo(mutableSetOf(), PhotoAsset::id)

    LaunchedEffect(allPhotoIds) {
        selectedPhotoIds = selectedPhotoIds.filter(allPhotoIds::contains)
        if (allPhotoIds.isEmpty()) isSelecting = false
    }
    LaunchedEffect(organizationCompletionId) {
        if (organizationCompletionId > 0) {
            selectedPhotoIds = emptyList()
            isSelecting = false
        }
    }
    LaunchedEffect(uiState.notice?.id) {
        val notice = uiState.notice ?: return@LaunchedEffect
        val completed = notice is CharacterDetailNotice.Succeeded ||
            notice is CharacterDetailNotice.ReviewRefreshFailed
        if (completed) {
            selectedPhotoIds = emptyList()
            isSelecting = false
            isRenameDialogVisible = false
            isDeleteDialogVisible = false
            isRemoveDialogVisible = false
        }
        when (notice) {
            is CharacterDetailNotice.ReviewRefreshFailed ->
                snackbarHostState.showSnackbar(
                    notice.message.ifBlank { refreshFailureMessage },
                )
            is CharacterDetailNotice.Stale -> snackbarHostState.showSnackbar(staleMessage)
            is CharacterDetailNotice.Failed -> snackbarHostState.showSnackbar(
                notice.message?.takeIf(String::isNotBlank) ?: mutationFailureMessage,
            )
            is CharacterDetailNotice.Succeeded -> Unit
        }
        if (completed && notice.operation == CharacterDetailOperation.DeleteCharacter) {
            onNavigateBack()
        }
        onNoticeShown()
    }

    CharacterDetailContent(
        character = character,
        photos = photos,
        isBusy = uiState.isBusy,
        isSelecting = isSelecting,
        selectedPhotoIds = selectedPhotoIds.toSet(),
        isMenuExpanded = isMenuExpanded,
        snackbarHostState = snackbarHostState,
        onNavigateBack = onNavigateBack,
        onExitSelection = {
            isSelecting = false
            selectedPhotoIds = emptyList()
        },
        onToggleAll = {
            selectedPhotoIds = if (selectedPhotoIds.size == photos.size) {
                emptyList()
            } else {
                photos.map(PhotoAsset::id)
            }
        },
        onMenuExpandedChange = { isMenuExpanded = it },
        onShowRename = {
            renameLabel = character?.name.orEmpty()
            isRenameDialogVisible = true
        },
        onShowDelete = { isDeleteDialogVisible = true },
        onOpenAssignment = { onOpenAssignment(selectedHeadIds) },
        onShowRemove = { isRemoveDialogVisible = true },
        onSelectionChange = { selection ->
            isSelecting = true
            selectedPhotoIds = selection.toList()
        },
        onOpenPhoto = onOpenPhoto,
        onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
        modifier = containerTransformCharacterId?.let { characterId ->
            modifier.animeKitContainerTransform(
                key = "character-album-$characterId",
                state = AnimeKitContainerTransformState.Expanded,
            )
        } ?: modifier,
    )

    if (isRenameDialogVisible) {
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isRenameDialogVisible = false },
            title = { Text(stringResource(R.string.rename_character)) },
            text = {
                OutlinedTextField(
                    value = renameLabel,
                    onValueChange = { renameLabel = it },
                    label = { Text(stringResource(R.string.character_name)) },
                    enabled = !uiState.isBusy,
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = { onRename(renameLabel.trim()) },
                    enabled = renameLabel.isNotBlank() && !uiState.isBusy,
                ) { Text(stringResource(R.string.save)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { isRenameDialogVisible = false },
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
    if (isDeleteDialogVisible) {
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isDeleteDialogVisible = false },
            title = { Text(stringResource(R.string.confirm_delete_character)) },
            confirmButton = {
                TextButton(
                    onClick = onDeleteCharacter,
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.delete_character)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { isDeleteDialogVisible = false },
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
    if (isRemoveDialogVisible) {
        val selectedPhotos = photos.filter { photo -> photo.id in selectedPhotoIds }
        val canDeleteOriginal = selectedPhotos.any(PhotoAsset::hasMediaStoreIdentity)
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isRemoveDialogVisible = false },
            title = { Text(stringResource(R.string.confirm_remove_or_delete)) },
            confirmButton = {
                if (canDeleteOriginal) {
                    TextButton(
                        onClick = {
                            onDeleteOriginal(
                                selectedPhotos.filter(PhotoAsset::hasMediaStoreIdentity)
                                    .map(PhotoAsset::id),
                            )
                            isRemoveDialogVisible = false
                        },
                        enabled = selectedPhotoIds.isNotEmpty() && !uiState.isBusy,
                    ) { Text(stringResource(R.string.delete)) }
                }
                TextButton(
                    onClick = { onRemoveFromAlbum(selectedHeadIds) },
                    enabled = selectedHeadIds.isNotEmpty() && !uiState.isBusy,
                ) { Text(stringResource(R.string.remove_from_album)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { isRemoveDialogVisible = false },
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CharacterDetailContent(
    character: CharacterAlbumSummary?,
    photos: List<PhotoAsset>,
    isBusy: Boolean,
    isSelecting: Boolean,
    selectedPhotoIds: Set<String>,
    isMenuExpanded: Boolean,
    snackbarHostState: androidx.compose.material3.SnackbarHostState,
    onNavigateBack: () -> Unit,
    onExitSelection: () -> Unit,
    onToggleAll: () -> Unit,
    onMenuExpandedChange: (Boolean) -> Unit,
    onShowRename: () -> Unit,
    onShowDelete: () -> Unit,
    onOpenAssignment: () -> Unit,
    onShowRemove: () -> Unit,
    onSelectionChange: (Set<String>) -> Unit,
    onOpenPhoto: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier,
) {
    val gridState = rememberLazyGridState()
    val photoKeys = photos.map(PhotoAsset::id)
    val hasSelection = isSelecting && selectedPhotoIds.isNotEmpty() && !isBusy

    AnimeKitScreen(
        title = character?.name.orEmpty(),
        testTag = "character-detail",
        modifier = modifier,
        navigationAction = if (isSelecting) {
            AnimeKitNavigationAction.None
        } else {
            AnimeKitNavigationAction.Back
        },
        onNavigateBack = onNavigateBack,
        navigationIcon = if (isSelecting) {
            {
                IconButton(onClick = onExitSelection, enabled = !isBusy) {
                    Icon(
                        painter = painterResource(DesignSystemR.drawable.material_symbol_close_24),
                        contentDescription = stringResource(R.string.close_selection),
                    )
                }
            }
        } else {
            null
        },
        actions = {
            if (isSelecting) {
                TextButton(onClick = onToggleAll, enabled = photos.isNotEmpty() && !isBusy) {
                    Text(
                        stringResource(
                            if (selectedPhotoIds.size == photos.size) {
                                R.string.clear_selection
                            } else {
                                R.string.select_all
                            },
                        ),
                    )
                }
            } else {
                Box {
                    IconButton(
                        onClick = { onMenuExpandedChange(true) },
                        enabled = character != null && !isBusy,
                    ) {
                        Icon(
                            painter = painterResource(
                                DesignSystemR.drawable.material_symbol_more_vert_24,
                            ),
                            contentDescription = stringResource(R.string.open_character_menu),
                        )
                    }
                    AnimeKitDropdownMenu(
                        expanded = isMenuExpanded,
                        onDismissRequest = { onMenuExpandedChange(false) },
                    ) {
                        AnimeKitDropdownMenuItem(
                            index = 0,
                            count = 2,
                            text = { Text(stringResource(R.string.rename_character)) },
                            onClick = {
                                onMenuExpandedChange(false)
                                onShowRename()
                            },
                            leadingIcon = {
                                Icon(
                                    painterResource(DesignSystemR.drawable.material_symbol_edit_24),
                                    contentDescription = null,
                                )
                            },
                        )
                        AnimeKitDropdownMenuItem(
                            index = 1,
                            count = 2,
                            text = { Text(stringResource(R.string.delete_character)) },
                            onClick = {
                                onMenuExpandedChange(false)
                                onShowDelete()
                            },
                            leadingIcon = {
                                Icon(
                                    painterResource(DesignSystemR.drawable.material_symbol_delete_24),
                                    contentDescription = null,
                                )
                            },
                        )
                    }
                }
            }
        },
        floatingActionButton = {
            HorizontalFloatingToolbar(
                expanded = true,
                modifier = Modifier
                    .testTag("character-selection-toolbar")
                    .animateFloatingActionButton(
                        visible = hasSelection,
                        alignment = Alignment.BottomCenter,
                    ),
            ) {
                IconButton(
                    onClick = { if (hasSelection) onOpenAssignment() },
                    enabled = hasSelection,
                ) {
                    Icon(
                        painterResource(
                            DesignSystemR.drawable.material_symbol_drive_file_move_24,
                        ),
                        contentDescription = stringResource(R.string.change_character),
                    )
                }
                IconButton(
                    onClick = onShowRemove,
                    enabled = hasSelection,
                ) {
                    Icon(
                        painterResource(
                            DesignSystemR.drawable.material_symbol_person_remove_24,
                        ),
                        contentDescription = stringResource(R.string.remove_from_album),
                    )
                }
            }
        },
        floatingActionButtonPosition = FabPosition.Center,
        snackbarHostState = snackbarHostState,
    ) { padding ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(3),
            state = gridState,
            modifier = Modifier
                .fillMaxSize()
                .consumeWindowInsets(padding)
                .lazyGridDragSelection(
                    state = gridState,
                    itemKeys = photoKeys,
                    selectedKeys = selectedPhotoIds,
                    enabled = photoKeys.isNotEmpty() && !isBusy,
                    onSelectionChange = onSelectionChange,
                ),
            contentPadding = padding + PaddingValues(
                vertical = AnimeKitMediaGridDefaults.PhotoSpacing,
            ),
            horizontalArrangement = Arrangement.spacedBy(AnimeKitMediaGridDefaults.PhotoSpacing),
            verticalArrangement = Arrangement.spacedBy(AnimeKitMediaGridDefaults.PhotoSpacing),
        ) {
            character?.representativePhoto?.let { representative ->
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        PhotoThumbnail(
                            photo = representative,
                            onAvailabilityChanged = { availability ->
                                onPhotoAvailabilityChanged(representative.id, availability)
                            },
                            modifier = Modifier
                                .fillMaxWidth()
                                .aspectRatio(1.5f)
                                .then(
                                    if (photos.none { it.id == representative.id }) {
                                        Modifier.photoViewerSharedBounds(
                                            itemId = representative.id,
                                            state = AnimeKitContainerTransformState.Collapsed,
                                        )
                                    } else {
                                        Modifier
                                    },
                                )
                                .then(
                                    if (isSelecting) {
                                        Modifier
                                    } else {
                                        Modifier.clickable { onOpenPhoto(representative.id) }
                                    },
                                )
                                .testTag("character-hero"),
                            contentScale = ContentScale.Crop,
                            cropBounds = character.representativeHeadBounds,
                        )
                        Text(
                            text = character.name,
                            modifier = Modifier.padding(horizontal = 16.dp),
                            style = MaterialTheme.typography.headlineMedium,
                        )
                    }
                }
            }
            items(photos, key = PhotoAsset::id) { photo ->
                val isSelected = photo.id in selectedPhotoIds
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .photoViewerSharedBounds(
                            itemId = photo.id,
                            state = AnimeKitContainerTransformState.Collapsed,
                        )
                        .longPressSelectionAction(enabled = !isBusy) {
                            onSelectionChange(
                                if (isSelected) {
                                    selectedPhotoIds - photo.id
                                } else {
                                    selectedPhotoIds + photo.id
                                },
                            )
                        }
                        .then(
                            if (isSelecting) {
                                Modifier.toggleable(
                                    value = isSelected,
                                    role = Role.Checkbox,
                                    onValueChange = { selected ->
                                        onSelectionChange(
                                            if (selected) {
                                                selectedPhotoIds + photo.id
                                            } else {
                                                selectedPhotoIds - photo.id
                                            },
                                        )
                                    },
                                )
                            } else {
                                Modifier.clickable { onOpenPhoto(photo.id) }
                            },
                        )
                        .testTag("character-photo-${photo.id}"),
                ) {
                    Box(Modifier.fillMaxSize()) {
                        PhotoThumbnail(
                            photo = photo,
                            onAvailabilityChanged = { availability ->
                                onPhotoAvailabilityChanged(photo.id, availability)
                            },
                            modifier = Modifier.fillMaxSize(),
                            contentScale = ContentScale.Crop,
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
}
