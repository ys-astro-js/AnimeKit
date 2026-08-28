package com.stratocanvas.animekit.feature.review

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FabPosition
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FloatingToolbarDefaults
import androidx.compose.material3.HorizontalFloatingToolbar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedListItem
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenu
import com.stratocanvas.animekit.core.designsystem.AnimeKitDropdownMenuItem
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaGridDefaults
import com.stratocanvas.animekit.core.designsystem.AnimeKitMediaMetadataOverlay
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.designsystem.animeKitContainerTransform
import com.stratocanvas.animekit.core.designsystem.lazyGridDragSelection
import com.stratocanvas.animekit.core.designsystem.longPressSelectionAction
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.plus
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.PhotoThumbnail

private val FloatingToolbarFabGap = 8.dp

private enum class UnresolvedClusterToolbarMode {
    AcceptSuggestion,
    Default,
    Selection,
}

internal fun isSplitActionEnabled(
    isSelecting: Boolean,
    selectedHeadCount: Int,
    totalHeadCount: Int,
    isBusy: Boolean,
): Boolean = isSelecting && selectedHeadCount > 0 && totalHeadCount > 1 && !isBusy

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
    val groupKeys = uiState.groups.map(UnresolvedGroupSummary::id)
    val availableGroupIds = groupKeys.toSet()
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)
    val gridState = rememberLazyGridState()
    val hasSelection = isSelecting && selectedGroupIds.isNotEmpty() && !uiState.isBusy
    val updateGroupSelection: (String, Boolean) -> Unit = { groupId, selected ->
        isSelecting = true
        selectedGroupIds = if (selected) {
            selectedGroupIds + groupId
        } else {
            selectedGroupIds - groupId
        }
    }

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
                        selectedGroupIds = emptyList()
                    },
                    enabled = !uiState.isBusy,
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
        floatingActionButton = {
            val canMerge = selectedGroupIds.size > 1
            HorizontalFloatingToolbar(
                expanded = true,
                modifier = Modifier
                    .testTag("unresolved-selection-toolbar")
                    .animateFloatingActionButton(
                        visible = hasSelection,
                        alignment = Alignment.BottomCenter,
                    ),
            ) {
                IconButton(
                    onClick = { onMerge(selectedGroupIds.toSet()) },
                    enabled = canMerge && !uiState.isBusy,
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_merge_24),
                        contentDescription = stringResource(R.string.merge_groups),
                    )
                }
                IconButton(
                    onClick = { isDeleteDialogVisible = true },
                    enabled = hasSelection,
                ) {
                    Icon(
                        painterResource(DesignSystemR.drawable.material_symbol_delete_24),
                        contentDescription = stringResource(R.string.remove_from_review),
                    )
                }
            }
        },
        floatingActionButtonPosition = FabPosition.Center,
        snackbarHostState = snackbarHostState,
    ) { padding ->
        if (uiState.groups.isEmpty()) {
            ReviewEmptyState(uiState.emptyState, Modifier.fillMaxSize().padding(padding))
        } else {
            val gridContentPadding = padding + PaddingValues(16.dp)
            LazyVerticalGrid(
                columns = GridCells.Fixed(2),
                state = gridState,
                modifier = Modifier
                    .fillMaxSize()
                    .consumeWindowInsets(padding)
                    .lazyGridDragSelection(
                        state = gridState,
                        itemKeys = groupKeys,
                        selectedKeys = selectedGroupIds.toSet(),
                        contentPadding = gridContentPadding,
                        enabled = !uiState.isBusy,
                        onSelectionChange = { selection ->
                            isSelecting = true
                            selectedGroupIds = selection.toList()
                        },
                    ),
                contentPadding = gridContentPadding,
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
                        selectionEnabled = !uiState.isBusy,
                        onOpen = { onOpenGroup(group) },
                        onSelectionChange = { selected ->
                            updateGroupSelection(group.id, selected)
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
    val headKeys = group?.members.orEmpty().map { it.id }
    val allHeadIds = headKeys.toSet()
    val targetHeadIds = if (isSelecting) selectedHeadIds.toSet() else allHeadIds
    val canActOnTarget = targetHeadIds.isNotEmpty() && !uiState.isBusy
    val recommendedCharacterName = group?.recommendedCharacterName
        ?.takeIf { group.recommendedCharacterId != null }
    val acceptsSuggestion = !isSelecting && recommendedCharacterName != null
    val toolbarMode = when {
        acceptsSuggestion -> UnresolvedClusterToolbarMode.AcceptSuggestion
        isSelecting -> UnresolvedClusterToolbarMode.Selection
        else -> UnresolvedClusterToolbarMode.Default
    }
    val staleMessage = stringResource(R.string.review_changed_elsewhere)
    val refreshFailureMessage = stringResource(R.string.review_refresh_failed)
    val failureMessage = stringResource(R.string.review_mutation_failed)
    val gridState = rememberLazyGridState()
    val updateHeadSelection: (String, Boolean) -> Unit = { headId, selected ->
        isSelecting = true
        selectedHeadIds = if (selected) {
            selectedHeadIds + headId
        } else {
            selectedHeadIds - headId
        }
    }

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
            }
        } else {
            null
        },
        actions = {
            if (isSelecting) {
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
        },
        floatingActionButton = {
            if (group != null) {
                val canSplit = isSplitActionEnabled(
                    isSelecting = isSelecting,
                    selectedHeadCount = selectedHeadIds.size,
                    totalHeadCount = allHeadIds.size,
                    isBusy = uiState.isBusy,
                )
                Row(
                    modifier = Modifier.animateFloatingActionButton(
                        visible = canActOnTarget,
                        alignment = Alignment.BottomCenter,
                    ),
                    horizontalArrangement = Arrangement.spacedBy(FloatingToolbarFabGap),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    HorizontalFloatingToolbar(
                        expanded = true,
                        modifier = Modifier.testTag("unresolved-cluster-toolbar"),
                    ) {
                        AnimatedContent(
                            targetState = toolbarMode,
                            label = "unresolved cluster toolbar actions",
                        ) { mode ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                if (mode == UnresolvedClusterToolbarMode.AcceptSuggestion) {
                                    IconButton(
                                        onClick = { onOpenNewCharacter(targetHeadIds) },
                                        enabled = canActOnTarget,
                                    ) {
                                        Icon(
                                            painterResource(
                                                DesignSystemR.drawable.material_symbol_person_add_24,
                                            ),
                                            contentDescription = stringResource(
                                                R.string.add_character,
                                            ),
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
                                        contentDescription = stringResource(
                                            R.string.move_character,
                                        ),
                                    )
                                }
                                if (mode == UnresolvedClusterToolbarMode.Selection) {
                                    IconButton(
                                        onClick = { onSplit(selectedHeadIds.toSet()) },
                                        enabled = canSplit,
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
                                            painterResource(
                                                DesignSystemR.drawable.material_symbol_delete_24,
                                            ),
                                            contentDescription = stringResource(
                                                R.string.remove_from_review,
                                            ),
                                        )
                                    }
                                }
                            }
                        }
                    }
                    ExtendedFloatingActionButton(
                        onClick = {
                            if (canActOnTarget) {
                                if (toolbarMode ==
                                    UnresolvedClusterToolbarMode.AcceptSuggestion
                                ) {
                                    onAcceptSuggestion()
                                } else {
                                    onOpenNewCharacter(targetHeadIds)
                                }
                            }
                        },
                        expanded = toolbarMode ==
                            UnresolvedClusterToolbarMode.AcceptSuggestion,
                        modifier = Modifier.testTag("accept-suggestion-fab"),
                        icon = {
                            AnimatedContent(
                                targetState = toolbarMode ==
                                    UnresolvedClusterToolbarMode.AcceptSuggestion,
                                label = "unresolved cluster fab icon",
                            ) { acceptsSuggestionAction ->
                                Icon(
                                    painterResource(
                                        if (acceptsSuggestionAction) {
                                            DesignSystemR.drawable.material_symbol_person_check_24
                                        } else {
                                            DesignSystemR.drawable.material_symbol_person_add_24
                                        },
                                    ),
                                    contentDescription = stringResource(
                                        if (acceptsSuggestionAction) {
                                            R.string.accept_suggestion
                                        } else {
                                            R.string.add_character
                                        },
                                    ),
                                )
                            }
                        },
                        text = {
                            Text(
                                text = recommendedCharacterName.orEmpty(),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        },
                    )
                }
            }
        },
        floatingActionButtonPosition = FabPosition.Center,
        snackbarHostState = snackbarHostState,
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
                    enabled = allHeadIds.isNotEmpty() && !uiState.isBusy,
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
                        .longPressSelectionAction(enabled = !uiState.isBusy) {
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

    Column(
        modifier = modifier
            .fillMaxWidth()
            .fillMaxHeight()
            .testTag("character-assignment"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        SnackbarHost(snackbarHostState)
        val sortLabel = stringResource(
            if (uiState.sortOrder == CharacterSortOrder.Similarity) {
                R.string.sort_similarity
            } else {
                R.string.sort_alphabetical
            },
        )
        val addCharacterLabel = stringResource(R.string.add_character)
        val unregisterLabel = stringResource(R.string.unregister_character)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = stringResource(R.string.character_assignment_title),
                modifier = Modifier.weight(1f),
                style = MaterialTheme.typography.headlineSmall,
            )
            if (!uiState.isBusy && !uiState.isLoading) {
                Row(
                    modifier = Modifier.testTag("character-assignment-actions"),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box {
                        IconButton(
                            onClick = { isSortMenuExpanded = true },
                            modifier = Modifier.testTag("character-assignment-sort"),
                        ) {
                            Icon(
                                painterResource(
                                    DesignSystemR.drawable.material_symbol_sort_24,
                                ),
                                contentDescription = sortLabel,
                            )
                        }
                        AnimeKitDropdownMenu(
                            expanded = isSortMenuExpanded,
                            onDismissRequest = { isSortMenuExpanded = false },
                        ) {
                            val sortOrders = CharacterSortOrder.entries
                            sortOrders.forEachIndexed { index, order ->
                                AnimeKitDropdownMenuItem(
                                    index = index,
                                    count = sortOrders.size,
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
                    if (canUnregister) {
                        IconButton(
                            onClick = { onAssign(null) },
                            enabled = uiState.canUnregister,
                            modifier = Modifier.testTag("character-assignment-unregister"),
                        ) {
                            Icon(
                                painterResource(
                                    DesignSystemR.drawable.material_symbol_person_alert_24,
                                ),
                                contentDescription = unregisterLabel,
                            )
                        }
                    }
                    FilledIconButton(
                        onClick = onAddCharacter,
                        modifier = Modifier.testTag("character-assignment-add"),
                    ) {
                        Icon(
                            painterResource(
                                DesignSystemR.drawable.material_symbol_person_add_24,
                            ),
                            contentDescription = addCharacterLabel,
                        )
                    }
                }
            }
        }
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f),
            contentPadding = PaddingValues(
                start = 24.dp,
                top = 12.dp,
                end = 24.dp,
                bottom = 24.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(ListItemDefaults.SegmentedGap),
        ) {
            if (uiState.isLoading) {
                item {
                    Box(
                        modifier = Modifier.fillMaxWidth(),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(Modifier.padding(16.dp))
                    }
                }
            }
            itemsIndexed(
                items = uiState.candidates,
                key = { _, candidate -> candidate.character.id },
            ) { index, candidate ->
                val character = candidate.character
                SegmentedListItem(
                    selected = uiState.selectedCharacterId == character.id,
                    onClick = { onAssign(character.id) },
                    shapes = ListItemDefaults.segmentedShapes(
                        index = index,
                        count = uiState.candidates.size,
                    ),
                    enabled = !uiState.isBusy,
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("assign-character-${character.id}"),
                    supportingContent = candidate.matchPercentage?.let { match ->
                        { Text(stringResource(R.string.match_percentage, match)) }
                    },
                    leadingContent = {
                        Box(
                            Modifier
                                .size(56.dp)
                                .clip(MaterialTheme.shapes.small),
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
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NewCharacterScreen(
    uiState: AssignmentUiState,
    onCreate: (String) -> Unit,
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

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("new-character")
            .padding(horizontal = 24.dp, vertical = 12.dp),
    ) {
        Text(
            text = stringResource(R.string.new_character_title),
            modifier = Modifier.padding(bottom = 16.dp),
            style = MaterialTheme.typography.headlineSmall,
        )
        OutlinedTextField(
            value = label,
            onValueChange = { label = it },
            modifier = Modifier.fillMaxWidth(),
            label = { Text(stringResource(R.string.character_name)) },
            enabled = !uiState.isBusy,
            singleLine = true,
        )
        Button(
            onClick = { onCreate(label.trim()) },
            modifier = Modifier.align(Alignment.End).padding(top = 16.dp),
            enabled = label.isNotBlank() && !uiState.isBusy && !uiState.isLoading,
        ) {
            Text(stringResource(R.string.create_character))
        }
        SnackbarHost(snackbarHostState)
    }
}

@Composable
private fun UnresolvedGroupCard(
    group: UnresolvedGroupSummary,
    isSelecting: Boolean,
    isSelected: Boolean,
    selectionEnabled: Boolean,
    onOpen: () -> Unit,
    onSelectionChange: (Boolean) -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    val modifier = Modifier
        .animeKitContainerTransform(
            key = "unresolved-cluster-${group.id}",
            state = AnimeKitContainerTransformState.Collapsed,
        )
        .longPressSelectionAction(enabled = selectionEnabled) {
            onSelectionChange(!isSelected)
        }
        .testTag("unresolved-group-${group.id}")
    if (isSelecting) {
        Card(
            modifier = modifier.toggleable(
                value = isSelected,
                enabled = selectionEnabled,
                role = Role.Checkbox,
                onValueChange = onSelectionChange,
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
