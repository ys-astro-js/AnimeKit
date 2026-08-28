package com.stratocanvas.animekit.core.designsystem

import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.grid.LazyGridItemInfo
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

private val AutoScrollEdgeHeight = 72.dp
private val MinimumAutoScrollSpeed = 48.dp
private val MaximumAutoScrollSpeed = 360.dp

internal data class LazyGridDragSelectionState(
    val anchorIndex: Int,
    val initialSelection: Set<String>,
    val shouldSelect: Boolean,
    val currentIndex: Int?,
) {
    companion object {
        fun update(
            existing: LazyGridDragSelectionState?,
            currentIndex: Int,
            itemKeys: List<String>,
            selection: Set<String>,
        ): LazyGridDragSelectionUpdate? {
            if (currentIndex !in itemKeys.indices) return null
            val state = existing ?: LazyGridDragSelectionState(
                anchorIndex = currentIndex,
                initialSelection = selection,
                shouldSelect = itemKeys[currentIndex] !in selection,
                currentIndex = null,
            )
            if (state.anchorIndex !in itemKeys.indices || state.currentIndex == currentIndex) {
                return null
            }

            val activeRange = itemKeys.subList(
                fromIndex = minOf(state.anchorIndex, currentIndex),
                toIndex = maxOf(state.anchorIndex, currentIndex) + 1,
            ).toSet()
            val nextSelection = state.initialSelection.toMutableSet().apply {
                if (state.shouldSelect) addAll(activeRange) else removeAll(activeRange)
            }
            return LazyGridDragSelectionUpdate(
                state = state.copy(currentIndex = currentIndex),
                selection = nextSelection,
            )
        }
    }
}

internal data class LazyGridDragSelectionUpdate(
    val state: LazyGridDragSelectionState,
    val selection: Set<String>,
)

@Composable
fun Modifier.lazyGridDragSelection(
    state: LazyGridState,
    itemKeys: List<String>,
    selectedKeys: Set<String>,
    contentPadding: PaddingValues = PaddingValues(),
    enabled: Boolean = true,
    onSelectionChange: (Set<String>) -> Unit,
): Modifier {
    val currentSelectedKeys by rememberUpdatedState(selectedKeys)
    val currentOnSelectionChange by rememberUpdatedState(onSelectionChange)
    val hapticFeedback = LocalHapticFeedback.current
    val layoutDirection = LocalLayoutDirection.current
    val contentOffset = with(LocalDensity.current) {
        Offset(
            x = contentPadding.calculateLeftPadding(layoutDirection).toPx(),
            y = contentPadding.calculateTopPadding().toPx(),
        )
    }

    return pointerInput(state, itemKeys, contentOffset, enabled) {
        if (!enabled) return@pointerInput
        val itemIndices = itemKeys.withIndex().associate { (index, key) -> key to index }
        val edgeHeight = AutoScrollEdgeHeight.toPx()
        val minimumSpeed = MinimumAutoScrollSpeed.toPx()
        val maximumSpeed = MaximumAutoScrollSpeed.toPx()
        var dragSelectionState: LazyGridDragSelectionState? = null
        var lastPosition: Offset? = null
        var autoScrollJob: Job? = null

        fun updateSelection(position: Offset): Boolean {
            val currentIndex = state.layoutInfo.visibleItemsInfo
                .itemIndexAt(position - contentOffset, itemIndices)
                ?: return false
            val update = LazyGridDragSelectionState.update(
                existing = dragSelectionState,
                currentIndex = currentIndex,
                itemKeys = itemKeys,
                selection = currentSelectedKeys,
            ) ?: return dragSelectionState != null
            dragSelectionState = update.state
            if (update.selection != currentSelectedKeys) {
                currentOnSelectionChange(update.selection)
            }
            return true
        }

        coroutineScope {
            fun stopAutoScroll() {
                autoScrollJob?.cancel()
                autoScrollJob = null
            }

            fun startAutoScroll() {
                if (autoScrollJob != null) return
                autoScrollJob = launch {
                    var previousFrameNanos = withFrameNanos { it }
                    while (isActive) {
                        val frameNanos = withFrameNanos { it }
                        val durationSeconds =
                            (frameNanos - previousFrameNanos).coerceAtLeast(0L) / 1_000_000_000f
                        previousFrameNanos = frameNanos
                        val position = lastPosition ?: continue
                        val speed = autoScrollSpeed(
                            pointerY = position.y,
                            viewportHeight = size.height.toFloat(),
                            edgeHeight = edgeHeight,
                            minimumSpeed = minimumSpeed,
                            maximumSpeed = maximumSpeed,
                        )
                        if (speed == 0f) continue
                        if (state.scrollBy(speed * durationSeconds) != 0f) {
                            updateSelection(position)
                        }
                    }
                }
            }

            detectDragGesturesAfterLongPress(
                onDragStart = { position ->
                    lastPosition = position
                    if (!updateSelection(position)) {
                        lastPosition = null
                        return@detectDragGesturesAfterLongPress
                    }
                    hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                },
                onDrag = { change, _ ->
                    if (dragSelectionState == null) return@detectDragGesturesAfterLongPress
                    change.consume()
                    lastPosition = change.position
                    updateSelection(change.position)
                    startAutoScroll()
                },
                onDragEnd = {
                    stopAutoScroll()
                    dragSelectionState = null
                    lastPosition = null
                },
                onDragCancel = {
                    stopAutoScroll()
                    dragSelectionState = null
                    lastPosition = null
                },
            )
        }
    }
}

fun Modifier.longPressSelectionAction(
    enabled: Boolean = true,
    onLongPress: () -> Unit,
): Modifier = semantics {
    if (enabled) {
        onLongClick {
            onLongPress()
            true
        }
    }
}

private fun List<LazyGridItemInfo>.itemIndexAt(
    position: Offset,
    itemIndices: Map<String, Int>,
): Int? {
    val key = firstOrNull { item ->
        item.key in itemIndices &&
            position.x >= item.offset.x &&
            position.x < item.offset.x + item.size.width &&
            position.y >= item.offset.y &&
            position.y < item.offset.y + item.size.height
    }?.key as? String
    return key?.let(itemIndices::get)
}

private fun autoScrollSpeed(
    pointerY: Float,
    viewportHeight: Float,
    edgeHeight: Float,
    minimumSpeed: Float,
    maximumSpeed: Float,
): Float {
    if (viewportHeight <= 0f || edgeHeight <= 0f) return 0f
    val topDepth = (edgeHeight - pointerY).coerceAtLeast(0f)
    val bottomDepth = (pointerY - (viewportHeight - edgeHeight)).coerceAtLeast(0f)
    if (topDepth == 0f && bottomDepth == 0f) return 0f

    val direction = if (bottomDepth > topDepth) 1f else -1f
    val progress = maxOf(topDepth, bottomDepth).coerceAtMost(edgeHeight) / edgeHeight
    return direction * (minimumSpeed + (maximumSpeed - minimumSpeed) * progress)
}
