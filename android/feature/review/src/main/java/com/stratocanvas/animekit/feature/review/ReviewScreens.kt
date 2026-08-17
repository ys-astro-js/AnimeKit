package com.stratocanvas.animekit.feature.review

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaMetadataOverlay
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.PhotoThumbnail

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UnresolvedScreen(
    uiState: ReviewUiState,
    onNavigateBack: () -> Unit,
    onOpenGroup: (UnresolvedGroupSummary) -> Unit,
    onMerge: (Set<String>) -> Unit,
    onRemove: (Set<String>) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedGroupIds by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var isDeleteDialogVisible by rememberSaveable { mutableStateOf(false) }
    val snackbarHostState = remember { SnackbarHostState() }
    val availableGroupIds = uiState.groups.mapTo(mutableSetOf(), UnresolvedGroupSummary::id)
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)

    LaunchedEffect(availableGroupIds) {
        selectedGroupIds = selectedGroupIds.filter(availableGroupIds::contains)
    }
    LaunchedEffect(uiState.notice?.id) {
        val notice = uiState.notice ?: return@LaunchedEffect
        if (notice is ReviewNotice.Succeeded || notice is ReviewNotice.ReviewRefreshFailed) {
            selectedGroupIds = emptyList()
            isSelecting = false
            isDeleteDialogVisible = false
        }
        when (notice) {
            is ReviewNotice.Succeeded -> Unit
            is ReviewNotice.ReviewRefreshFailed -> snackbarHostState.showSnackbar(
                notice.message.ifBlank { refreshFailureMessage },
            )
            is ReviewNotice.Stale -> snackbarHostState.showSnackbar(staleMessage)
            is ReviewNotice.Failed -> snackbarHostState.showSnackbar(
                notice.message?.takeIf(String::isNotBlank) ?: failureMessage,
            )
        }
        onNoticeShown()
    }

    AnimeKitScreen(
        title = stringResource(R.string.unresolved_title),
        testTag = "unresolved",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = {
            if (isSelecting) {
                IconButton(
                    onClick = {
                        isSelecting = false
                        selectedGroupIds = emptyList()
                    },
                    enabled = !uiState.isBusy,
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_close_24),
                        contentDescription = stringResource(R.string.close_selection),
                    )
                }
            } else {
                TextButton(
                    onClick = { isSelecting = true },
                    enabled = uiState.groups.isNotEmpty() && !uiState.isBusy,
                ) { Text(stringResource(R.string.select_photos)) }
            }
        },
        floatingActionButton = {
            if (isSelecting) {
                val canMerge = selectedGroupIds.size > 1
                HorizontalFloatingToolbar(
                    expanded = canMerge,
                    modifier = Modifier.testTag("unresolved-selection-toolbar"),
                    trailingContent = {
                        IconButton(
                            onClick = { isDeleteDialogVisible = true },
                            enabled = selectedGroupIds.isNotEmpty() && !uiState.isBusy,
                        ) {
                            Icon(
                                painterResource(DesignSystemR.drawable.material_symbol_delete_24),
                                contentDescription = stringResource(R.string.remove_from_review),
                            )
                        }
                    },
                ) {
                    FilledIconButton(
                        onClick = {
                            if (canMerge) {
                                onMerge(selectedGroupIds.toSet())
                            } else {
                                isDeleteDialogVisible = true
                            }
                        },
                        enabled = selectedGroupIds.isNotEmpty() && !uiState.isBusy,
                    ) {
                        Icon(
                            painterResource(
                                if (canMerge) {
                                    DesignSystemR.drawable.material_symbol_merge_24
                                } else {
                                    DesignSystemR.drawable.material_symbol_delete_24
                                },
                            ),
                            contentDescription = stringResource(
                                if (canMerge) {
                                    R.string.merge_groups
                                } else {
                                    R.string.remove_from_review
                                },
                            ),
                        )
                    }
                }
            }
        },
        snackbarHostState = snackbarHostState,
    ) { padding ->
        if (uiState.groups.isEmpty()) {
            ReviewEmptyState(uiState.emptyState, Modifier.fillMaxSize().padding(padding))
        } else {
            LazyVerticalGrid(
                columns = GridCells.Fixed(2),
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(16.dp),
                horizontalArrangement = Arrangement.spacedBy(
                    AnimeKitMediaGridDefaults.AlbumColumnSpacing,
                ),
                verticalArrangement = Arrangement.spacedBy(
                    AnimeKitMediaGridDefaults.AlbumRowSpacing,
                ),
            ) {
                items(uiState.groups, key = UnresolvedGroupSummary::id) { group ->
                    UnresolvedGroupCard(
                        group = group,
                        isSelecting = isSelecting,
                        isSelected = group.id in selectedGroupIds,
                        onOpen = { onOpenGroup(group) },
                        onToggle = {
                            selectedGroupIds = if (group.id in selectedGroupIds) {
                                selectedGroupIds - group.id
                            } else {
                                selectedGroupIds + group.id
                            }
                        },
                        onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                    )
                }
            }
        }
    }

    if (isDeleteDialogVisible) {
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isDeleteDialogVisible = false },
            title = { Text(stringResource(R.string.confirm_remove_groups)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        val headIds = uiState.groups
                            .filter { it.id in selectedGroupIds }
                            .flatMapTo(mutableSetOf()) { group -> group.members.map { it.id } }
                        onRemove(headIds)
                    },
                    enabled = selectedGroupIds.isNotEmpty() && !uiState.isBusy,
                ) { Text(stringResource(R.string.remove_from_review)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { isDeleteDialogVisible = false },
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UnresolvedClusterScreen(
    uiState: ReviewUiState,
    hasCharacters: Boolean,
    onNavigateBack: () -> Unit,
    onOpenAssignment: (Set<String>) -> Unit,
    onOpenNewCharacter: (Set<String>) -> Unit,
    onAcceptSuggestion: () -> Unit,
    onSplit: (Set<String>) -> Unit,
    onRemove: (Set<String>) -> Unit,
    onOpenPhoto: (String) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
    containerTransformGroupId: String? = uiState.activeGroup?.id,
) {
    val group = uiState.activeGroup
    var isSelecting by rememberSaveable { mutableStateOf(false) }
    var selectedHeadIds by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var isDeleteDialogVisible by rememberSaveable { mutableStateOf(false) }
    var hasRequestedDismissal by rememberSaveable { mutableStateOf(false) }
    val snackbarHostState = remember { SnackbarHostState() }
    val allHeadIds = group?.members.orEmpty().mapTo(mutableSetOf()) { it.id }
    val targetHeadIds = if (isSelecting) selectedHeadIds.toSet() else allHeadIds
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)

    LaunchedEffect(allHeadIds) {
        selectedHeadIds = selectedHeadIds.filter(allHeadIds::contains)
        if (group == null && !hasRequestedDismissal && uiState.emptyState != ReviewEmptyState.Loading) {
            hasRequestedDismissal = true
            onNavigateBack()
        }
    }
    LaunchedEffect(uiState.notice?.id) {
        val notice = uiState.notice ?: return@LaunchedEffect
        if (notice is ReviewNotice.Succeeded || notice is ReviewNotice.ReviewRefreshFailed) {
            selectedHeadIds = emptyList()
            isSelecting = false
            isDeleteDialogVisible = false
        }
        when (notice) {
            is ReviewNotice.Succeeded -> Unit
            is ReviewNotice.ReviewRefreshFailed -> snackbarHostState.showSnackbar(
                notice.message.ifBlank { refreshFailureMessage },
            )
            is ReviewNotice.Stale -> snackbarHostState.showSnackbar(staleMessage)
            is ReviewNotice.Failed -> snackbarHostState.showSnackbar(
                notice.message?.takeIf(String::isNotBlank) ?: failureMessage,
            )
        }
        onNoticeShown()
    }

    AnimeKitScreen(
        title = group?.recommendedCharacterName ?: stringResource(R.string.unresolved_title),
        testTag = "unresolved-cluster",
        modifier = containerTransformGroupId?.let { groupId ->
            modifier.animeKitContainerTransform(
                key = "unresolved-cluster-$groupId",
                state = AnimeKitContainerTransformState.Expanded,
            )
        } ?: modifier,
        navigationAction = if (isSelecting) {
            AnimeKitNavigationAction.None
        } else {
            AnimeKitNavigationAction.Back
        },
        onNavigateBack = onNavigateBack,
        navigationIcon = if (isSelecting) {
            {
                TextButton(
                    onClick = {
                        selectedHeadIds = if (selectedHeadIds.size == allHeadIds.size) {
                            emptyList()
                        } else {
                            allHeadIds.toList()
                        }
                    },
                    enabled = allHeadIds.isNotEmpty() && !uiState.isBusy,
                ) {
                    Text(
                        stringResource(
                            if (selectedHeadIds.size == allHeadIds.size) {
                                R.string.clear_selection
                            } else {
                                R.string.select_all
                            },
                        ),
                    )
                }
            }
        } else {
            null
        },
        actions = {
            if (isSelecting) {
                IconButton(
                    onClick = {
                        isSelecting = false
                        selectedHeadIds = emptyList()
                    },
                    enabled = !uiState.isBusy,
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_close_24),
                        contentDescription = stringResource(R.string.close_selection),
                    )
                }
            } else {
                if (group?.recommendedCharacterId != null) {
                    FilledIconButton(
                        onClick = onAcceptSuggestion,
                        enabled = !uiState.isBusy,
                        modifier = Modifier.testTag("accept-suggestion-top-app-bar"),
                    ) {
                        Icon(
                            painterResource(
                                DesignSystemR.drawable.material_symbol_person_check_24,
                            ),
                            contentDescription = stringResource(R.string.accept_suggestion),
                        )
                    }
                }
                TextButton(
                    onClick = { isSelecting = true },
                    enabled = allHeadIds.isNotEmpty() && !uiState.isBusy,
                ) { Text(stringResource(R.string.select_photos)) }
            }
        },
        floatingActionButton = {
            if (group != null) {
                val canActOnTarget = targetHeadIds.isNotEmpty() && !uiState.isBusy
                val addCharacterIsPrimary = isSelecting || group.recommendedCharacterId == null
                HorizontalFloatingToolbar(
                    expanded = isSelecting,
                    modifier = Modifier.testTag("unresolved-cluster-toolbar"),
                    trailingContent = {
                        IconButton(
                            onClick = { onSplit(selectedHeadIds.toSet()) },
                            enabled = canActOnTarget && allHeadIds.size > 1,
                        ) {
                            Icon(
                                painterResource(
                                    DesignSystemR.drawable.material_symbol_call_split_24,
                                ),
                                contentDescription = stringResource(R.string.split_group),
                            )
                        }
                        IconButton(
                            onClick = { isDeleteDialogVisible = true },
                            enabled = canActOnTarget,
                        ) {
                            Icon(
                                painterResource(DesignSystemR.drawable.material_symbol_delete_24),
                                contentDescription = stringResource(R.string.remove_from_review),
                            )
                        }
                    },
                ) {
                    if (addCharacterIsPrimary) {
                        FilledIconButton(
                            onClick = { onOpenNewCharacter(targetHeadIds) },
                            enabled = canActOnTarget,
                        ) {
                            Icon(
                                painterResource(DesignSystemR.drawable.material_symbol_person_add_24),
                                contentDescription = stringResource(R.string.add_character),
                            )
                        }
                    } else {
                        IconButton(
                            onClick = { onOpenNewCharacter(targetHeadIds) },
                            enabled = canActOnTarget,
                        ) {
                            Icon(
                                painterResource(DesignSystemR.drawable.material_symbol_person_add_24),
                                contentDescription = stringResource(R.string.add_character),
                            )
                        }
                    }
                    IconButton(
                        onClick = { onOpenAssignment(targetHeadIds) },
                        enabled = canActOnTarget && hasCharacters,
                    ) {
                        Icon(
                            painterResource(
                                DesignSystemR.drawable.material_symbol_drive_file_move_24,
                            ),
                            contentDescription = stringResource(R.string.move_character),
                        )
                    }
                }
            }
        },
        snackbarHostState = snackbarHostState,
    ) { padding ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(3),
            modifier = Modifier.fillMaxSize().padding(padding),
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
                                    onValueChange = {
                                        selectedHeadIds = if (isSelected) {
                                            selectedHeadIds - head.id
                                        } else {
                                            selectedHeadIds + head.id
                                        }
                                    },
                                )
                            } else {
                                Modifier.clickable { onOpenPhoto(head.id) }
                            },
                        )
                        .testTag("unresolved-photo-${head.id}"),
                ) {
                    Box(Modifier.fillMaxSize()) {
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
                                modifier = Modifier.align(Alignment.TopEnd).padding(4.dp),
                            )
                        }
                    }
                }
            }
        }
    }

    if (isDeleteDialogVisible) {
        AlertDialog(
            onDismissRequest = { if (!uiState.isBusy) isDeleteDialogVisible = false },
            title = { Text(stringResource(R.string.confirm_remove_heads)) },
            confirmButton = {
                TextButton(
                    onClick = { onRemove(selectedHeadIds.toSet()) },
                    enabled = selectedHeadIds.isNotEmpty() && !uiState.isBusy,
                ) { Text(stringResource(R.string.remove_from_review)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { isDeleteDialogVisible = false },
                    enabled = !uiState.isBusy,
                ) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CharacterAssignmentScreen(
    uiState: AssignmentUiState,
    canUnregister: Boolean,
    onAssign: (Long?) -> Unit,
    onAddCharacter: () -> Unit,
    onSortOrderChanged: (CharacterSortOrder) -> Unit,
    onDismiss: () -> Unit,
    onCompleted: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var isSortMenuExpanded by rememberSaveable { mutableStateOf(false) }
    val snackbarHostState = remember { SnackbarHostState() }
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)

    LaunchedEffect(uiState.notice?.id) {
        when (val notice = uiState.notice ?: return@LaunchedEffect) {
            is AssignmentNotice.Succeeded -> onCompleted()
            is AssignmentNotice.ReviewRefreshFailed -> {
                snackbarHostState.showSnackbar(notice.message.ifBlank { refreshFailureMessage })
                onCompleted()
            }
            is AssignmentNotice.Stale -> snackbarHostState.showSnackbar(staleMessage)
            is AssignmentNotice.Failed -> snackbarHostState.showSnackbar(
                notice.message?.takeIf(String::isNotBlank) ?: failureMessage,
            )
        }
        onNoticeShown()
    }

    Scaffold(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(max = 560.dp)
            .testTag("character-assignment"),
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.character_assignment_title)) },
                navigationIcon = {
                    IconButton(onClick = onDismiss, enabled = !uiState.isBusy) {
                        Icon(
                            painterResource(DesignSystemR.drawable.material_symbol_close_24),
                            contentDescription = stringResource(R.string.close_selection),
                        )
                    }
                },
            )
        },
        floatingActionButton = {
            HorizontalFloatingToolbar(
                expanded = true,
                modifier = Modifier.testTag("character-assignment-toolbar"),
                leadingContent = {
                    if (canUnregister) {
                        IconButton(
                            onClick = { onAssign(null) },
                            enabled = uiState.canUnregister &&
                                !uiState.isBusy &&
                                !uiState.isLoading,
                        ) {
                            Icon(
                                painterResource(
                                    DesignSystemR.drawable.material_symbol_person_remove_24,
                                ),
                                contentDescription = stringResource(R.string.unregister_character),
                            )
                        }
                    }
                },
                trailingContent = {
                    Box {
                        IconButton(
                            onClick = { isSortMenuExpanded = true },
                            enabled = !uiState.isBusy && !uiState.isLoading,
                        ) {
                            Icon(
                                painterResource(
                                    DesignSystemR.drawable.material_symbol_sort_24,
                                ),
                                contentDescription = stringResource(
                                    if (uiState.sortOrder == CharacterSortOrder.Similarity) {
                                        R.string.sort_similarity
                                    } else {
                                        R.string.sort_alphabetical
                                    },
                                ),
                            )
                        }
                        DropdownMenu(
                            expanded = isSortMenuExpanded,
                            onDismissRequest = { isSortMenuExpanded = false },
                        ) {
                            CharacterSortOrder.entries.forEach { order ->
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            stringResource(
                                                if (order == CharacterSortOrder.Similarity) {
                                                    R.string.sort_similarity
                                                } else {
                                                    R.string.sort_alphabetical
                                                },
                                            ),
                                        )
                                    },
                                    onClick = {
                                        isSortMenuExpanded = false
                                        onSortOrderChanged(order)
                                    },
                                )
                            }
                        }
                    }
                },
            ) {
                FilledIconButton(
                    onClick = onAddCharacter,
                    enabled = !uiState.isBusy && !uiState.isLoading,
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_person_add_24),
                        contentDescription = stringResource(R.string.add_character),
                    )
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbarHostState) },
    ) { padding ->
        Box(Modifier.fillMaxWidth().padding(padding)) {
            LazyColumn(
                modifier = Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(start = 24.dp, end = 24.dp, bottom = 96.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(uiState.candidates, key = { it.character.id }) { candidate ->
                    val character = candidate.character
                    Card(
                        onClick = { onAssign(character.id) },
                        enabled = !uiState.isBusy,
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("assign-character-${character.id}"),
                    ) {
                        ListItem(
                            supportingContent = candidate.matchPercentage?.let { match ->
                                { Text(stringResource(R.string.match_percentage, match)) }
                            },
                            leadingContent = {
                                Box(Modifier.size(52.dp)) {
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
                            },
                            trailingContent = {
                                if (uiState.selectedCharacterId == character.id) {
                                    Icon(
                                        painterResource(
                                            DesignSystemR.drawable.material_symbol_done_24,
                                        ),
                                        contentDescription = null,
                                    )
                                }
                            },
                        ) {
                            Text(character.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            }
            if (uiState.isLoading) {
                CircularProgressIndicator(Modifier.align(Alignment.Center).padding(16.dp))
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NewCharacterScreen(
    uiState: AssignmentUiState,
    onCreate: (String) -> Unit,
    onDismiss: () -> Unit,
    onCompleted: () -> Unit,
    onNoticeShown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var label by rememberSaveable { mutableStateOf("") }
    val snackbarHostState = remember { SnackbarHostState() }
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)

    LaunchedEffect(uiState.notice?.id) {
        when (val notice = uiState.notice ?: return@LaunchedEffect) {
            is AssignmentNotice.Succeeded -> onCompleted()
            is AssignmentNotice.ReviewRefreshFailed -> {
                snackbarHostState.showSnackbar(notice.message.ifBlank { refreshFailureMessage })
                onCompleted()
            }
            is AssignmentNotice.Stale -> snackbarHostState.showSnackbar(staleMessage)
            is AssignmentNotice.Failed -> snackbarHostState.showSnackbar(
                notice.message?.takeIf(String::isNotBlank) ?: failureMessage,
            )
        }
        onNoticeShown()
    }

    Scaffold(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(max = 240.dp)
            .testTag("new-character"),
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.new_character_title)) },
                navigationIcon = {
                    IconButton(onClick = onDismiss, enabled = !uiState.isBusy) {
                        Icon(
                            painterResource(DesignSystemR.drawable.material_symbol_close_24),
                            contentDescription = stringResource(R.string.cancel),
                        )
                    }
                },
                actions = {
                    FilledIconButton(
                        onClick = { onCreate(label.trim()) },
                        enabled = label.isNotBlank() && !uiState.isBusy && !uiState.isLoading,
                    ) {
                        Icon(
                            painterResource(DesignSystemR.drawable.material_symbol_done_24),
                            contentDescription = stringResource(R.string.create_character),
                        )
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbarHostState) },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(padding)
                .padding(horizontal = 24.dp, vertical = 12.dp),
        ) {
            OutlinedTextField(
                value = label,
                onValueChange = { label = it },
                modifier = Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.character_name)) },
                enabled = !uiState.isBusy,
                singleLine = true,
            )
        }
    }
}

@Composable
private fun UnresolvedGroupCard(
    group: UnresolvedGroupSummary,
    isSelecting: Boolean,
    isSelected: Boolean,
    onOpen: () -> Unit,
    onToggle: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    val modifier = Modifier
        .animeKitContainerTransform(
            key = "unresolved-cluster-${group.id}",
            state = AnimeKitContainerTransformState.Collapsed,
        )
        .testTag("unresolved-group-${group.id}")
    if (isSelecting) {
        Card(
            modifier = modifier.toggleable(
                value = isSelected,
                role = Role.Checkbox,
                onValueChange = { onToggle() },
            ),
            shape = AnimeKitMediaGridDefaults.AlbumItemShape,
        ) {
            UnresolvedGroupCardContent(group, true, isSelected, onPhotoAvailabilityChanged)
        }
    } else {
        Card(
            onClick = onOpen,
            modifier = modifier,
            shape = AnimeKitMediaGridDefaults.AlbumItemShape,
        ) {
            UnresolvedGroupCardContent(group, false, false, onPhotoAvailabilityChanged)
        }
    }
}

@Composable
private fun UnresolvedGroupCardContent(
    group: UnresolvedGroupSummary,
    isSelecting: Boolean,
    isSelected: Boolean,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    Box(modifier = Modifier.fillMaxWidth()) {
        PhotoThumbnail(
            photo = group.representative.photo,
            onAvailabilityChanged = { availability ->
                onPhotoAvailabilityChanged(group.representative.photo.id, availability)
            },
            modifier = Modifier.fillMaxWidth().aspectRatio(1f),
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
        if (isSelecting) {
            Checkbox(
                checked = isSelected,
                onCheckedChange = null,
                modifier = Modifier.align(Alignment.TopEnd).padding(4.dp),
            )
        }
    }
}

@Composable
private fun ReviewEmptyState(state: ReviewEmptyState?, modifier: Modifier = Modifier) {
    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        when (state) {
            ReviewEmptyState.Loading, null -> CircularProgressIndicator()
            ReviewEmptyState.GenerationFailed -> Text(
                stringResource(R.string.review_generation_failed),
                style = MaterialTheme.typography.titleMedium,
            )
            ReviewEmptyState.Empty -> Text(
                stringResource(R.string.review_empty),
                style = MaterialTheme.typography.titleMedium,
            )
        }
    }
}
