@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.stratocanvas.animekit.feature.duplicates

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.RichTooltip
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.carousel.HorizontalUncontainedCarousel
import androidx.compose.material3.carousel.rememberCarouselState
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.pullToRefresh
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.stratocanvas.animekit.core.designsystem.AnimeKitContainerTransformState
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.designsystem.photoViewerSharedBounds
import com.stratocanvas.animekit.core.designsystem.plus
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.media.PhotoThumbnail
import kotlinx.coroutines.launch

@Composable
fun DuplicateImagesScreen(
    uiState: DuplicateImagesUiState,
    onNavigateBack: () -> Unit,
    onRefresh: () -> Unit,
    onOpenPhoto: (String, String) -> Unit,
    onRequestMerge: (String) -> Unit,
    onConfirmDeletion: () -> Unit,
    onDismissConfirmation: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
    onNoticeShown: () -> Unit = {},
) {
    val snackbarHostState = remember { SnackbarHostState() }
    val layoutDirection = LocalLayoutDirection.current
    val pullToRefreshState = rememberPullToRefreshState()
    val scanFailedMessage = stringResource(R.string.duplicates_unavailable)
    val staleGroupMessage = stringResource(R.string.duplicates_changed)
    val deletionFailedMessage = stringResource(R.string.duplicates_merge_failed)
    val partialDeletionMessage = stringResource(R.string.duplicates_partial_deletion)
    LaunchedEffect(uiState.notice?.id) {
        val notice = uiState.notice ?: return@LaunchedEffect
        val message = when (notice) {
            is DuplicateImagesNotice.ScanFailed -> scanFailedMessage
            is DuplicateImagesNotice.StaleGroup -> staleGroupMessage
            is DuplicateImagesNotice.DeletionFailed -> deletionFailedMessage
            is DuplicateImagesNotice.PartialDeletion -> partialDeletionMessage
        }
        snackbarHostState.showSnackbar(message)
        onNoticeShown()
    }

    Box(modifier = modifier.fillMaxSize()) {
        AnimeKitScreen(
            title = stringResource(R.string.duplicates_title),
            testTag = "duplicates",
            modifier = Modifier.pullToRefresh(
                isRefreshing = uiState.isRefreshing,
                state = pullToRefreshState,
                onRefresh = onRefresh,
            ),
            topAppBarSize = AnimeKitTopAppBarSize.Large,
            navigationAction = AnimeKitNavigationAction.Back,
            onNavigateBack = onNavigateBack,
        ) { padding ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .consumeWindowInsets(padding)
                    .padding(
                        start = padding.calculateStartPadding(layoutDirection),
                        top = padding.calculateTopPadding(),
                        end = padding.calculateEndPadding(layoutDirection),
                    ),
            ) {
                when {
                    uiState.isInitialLoading -> {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(Modifier.testTag("duplicates-loading"))
                        }
                    }
                    uiState.showError -> {
                        DuplicateUnavailable(
                            onRetry = onRefresh,
                            enabled = uiState.activeDeletionRequest == null,
                        )
                    }
                    uiState.showEmpty -> {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            Text(
                                text = stringResource(R.string.duplicates_empty),
                                modifier = Modifier.testTag("duplicates-empty"),
                                style = MaterialTheme.typography.bodyLarge,
                            )
                        }
                    }
                    else -> {
                        LazyColumn(
                            modifier = Modifier.fillMaxSize(),
                            contentPadding = PaddingValues(vertical = 16.dp) + PaddingValues(
                                bottom = padding.calculateBottomPadding(),
                            ),
                            verticalArrangement = Arrangement.spacedBy(24.dp),
                        ) {
                            items(uiState.groups, key = DuplicateGroupSummary::id) { group ->
                                DuplicateGroupSection(
                                    group = group,
                                    mergeEnabled = group.canDeleteOriginals &&
                                        group.recommendedKeeper != null &&
                                        uiState.activeDeletionRequest == null,
                                    confirmationGroupId = uiState.confirmation?.groupId,
                                    onOpenPhoto = { photoId -> onOpenPhoto(group.id, photoId) },
                                    onRequestMerge = { onRequestMerge(group.id) },
                                    onConfirmDeletion = onConfirmDeletion,
                                    onDismissConfirmation = onDismissConfirmation,
                                    onPhotoAvailabilityChanged = onPhotoAvailabilityChanged,
                                )
                            }
                        }
                    }
                }
                PullToRefreshDefaults.Indicator(
                    state = pullToRefreshState,
                    isRefreshing = uiState.isRefreshing,
                    modifier = Modifier.align(Alignment.TopCenter),
                )
            }
        }
        SnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier.align(Alignment.BottomCenter),
        )
    }
}

@Composable
private fun DuplicateUnavailable(
    onRetry: () -> Unit,
    enabled: Boolean,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .testTag("duplicates-error"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = stringResource(R.string.duplicates_unavailable),
            style = MaterialTheme.typography.bodyLarge,
        )
        TextButton(
            onClick = onRetry,
            enabled = enabled,
            modifier = Modifier.testTag("duplicates-retry"),
        ) {
            Text(stringResource(R.string.retry))
        }
    }
}

@Composable
private fun DuplicateGroupSection(
    group: DuplicateGroupSummary,
    mergeEnabled: Boolean,
    confirmationGroupId: String?,
    onOpenPhoto: (String) -> Unit,
    onRequestMerge: () -> Unit,
    onConfirmDeletion: () -> Unit,
    onDismissConfirmation: () -> Unit,
    onPhotoAvailabilityChanged: (String, PhotoAvailability) -> Unit,
) {
    val tooltipState = rememberTooltipState(isPersistent = true)
    val scope = rememberCoroutineScope()
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("duplicate-group-${group.id}"),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = stringResource(R.string.duplicate_count, group.orderedPhotos.size),
                style = MaterialTheme.typography.titleMedium,
            )
            Spacer(Modifier.weight(1f))
            TooltipBox(
                positionProvider = TooltipDefaults.rememberTooltipPositionProvider(
                    TooltipAnchorPosition.Above,
                ),
                tooltip = {
                    RichTooltip(
                        action = {
                            TextButton(
                                onClick = {
                                    onConfirmDeletion()
                                    scope.launch { tooltipState.dismiss() }
                                },
                                modifier = Modifier.testTag("duplicate-merge-confirm"),
                            ) {
                                Text(stringResource(R.string.merge_duplicates))
                            }
                        },
                        caretShape = TooltipDefaults.caretShape(),
                    ) {
                        Text(stringResource(R.string.merge_confirmation))
                    }
                },
                state = tooltipState,
                onDismissRequest = {
                    if (confirmationGroupId == group.id) onDismissConfirmation()
                    tooltipState.dismiss()
                },
                hasAction = true,
            ) {
                FilledTonalButton(
                    onClick = {
                        onRequestMerge()
                        scope.launch { tooltipState.show() }
                    },
                    enabled = mergeEnabled,
                    modifier = Modifier.testTag("duplicate-merge-${group.id}"),
                ) {
                    Text(stringResource(R.string.merge_duplicates))
                }
            }
        }
        HorizontalUncontainedCarousel(
            state = rememberCarouselState { group.orderedPhotos.size },
            itemWidth = 160.dp,
            modifier = Modifier
                .fillMaxWidth()
                .height(160.dp),
            itemSpacing = 8.dp,
            contentPadding = PaddingValues(horizontal = 16.dp),
        ) { index ->
            val photo = group.orderedPhotos[index]
            val openLabel = stringResource(R.string.view_duplicate)
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .maskClip(MaterialTheme.shapes.extraLarge)
                    .clickable { onOpenPhoto(photo.id) }
                    .semantics { contentDescription = openLabel }
                    .testTag("duplicate-photo-${photo.id}"),
            ) {
                PhotoThumbnail(
                    photo = photo,
                    onAvailabilityChanged = { availability ->
                        onPhotoAvailabilityChanged(photo.id, availability)
                    },
                    modifier = Modifier
                        .fillMaxSize()
                        .photoViewerSharedBounds(
                            itemId = photo.id,
                            state = AnimeKitContainerTransformState.Collapsed,
                        ),
                )
                PhotoResolutionOverlay(
                    width = photo.width,
                    height = photo.height,
                    modifier = Modifier.align(Alignment.BottomCenter),
                )
            }
        }
    }
}

@Composable
private fun PhotoResolutionOverlay(
    width: Int?,
    height: Int?,
    modifier: Modifier = Modifier,
) {
    if (width == null || height == null) return
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(48.dp)
            .background(
                Brush.verticalGradient(
                    colors = listOf(Color.Transparent, Color.Black.copy(alpha = 0.55f)),
                ),
            ),
    ) {
        Text(
            text = stringResource(R.string.photo_resolution, width, height),
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(horizontal = 8.dp, vertical = 7.dp),
            color = Color.White,
            maxLines = 1,
            style = MaterialTheme.typography.labelMedium.copy(
                fontWeight = FontWeight.SemiBold,
                fontFeatureSettings = "tnum",
                shadow = Shadow(
                    color = Color.Black.copy(alpha = 0.4f),
                    offset = Offset(0f, 1f),
                    blurRadius = 1f,
                ),
            ),
        )
    }
}
