package com.stratocanvas.animekit.core.designsystem

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LazyGridDragSelectionStateTest {
    private val itemKeys = List(9) { index -> "item-$index" }

    @Test
    fun draggingBetweenEndpointsSelectsTheContinuousItemRange() {
        val began = update(existing = null, currentIndex = 1, selection = emptySet())
        val expanded = update(
            existing = began.state,
            currentIndex = 7,
            selection = began.selection,
        )

        assertEquals(itemKeys.subList(1, 8).toSet(), expanded.selection)
    }

    @Test
    fun reversingTheDragRestoresItemsOutsideTheCurrentRange() {
        val began = update(existing = null, currentIndex = 1, selection = emptySet())
        val expanded = update(
            existing = began.state,
            currentIndex = 7,
            selection = began.selection,
        )
        val contracted = update(
            existing = expanded.state,
            currentIndex = 3,
            selection = expanded.selection,
        )

        assertEquals(itemKeys.subList(1, 4).toSet(), contracted.selection)
    }

    @Test
    fun draggingFromASelectedItemDeselectsOnlyTheCurrentRange() {
        val initialSelection = itemKeys.toSet()
        val began = update(existing = null, currentIndex = 1, selection = initialSelection)
        val expanded = update(
            existing = began.state,
            currentIndex = 7,
            selection = began.selection,
        )
        val contracted = update(
            existing = expanded.state,
            currentIndex = 3,
            selection = expanded.selection,
        )

        assertEquals(initialSelection - itemKeys.subList(1, 4).toSet(), contracted.selection)
    }

    @Test
    fun draggingPreservesTheInitialSelectionOutsideTheActiveRange() {
        val initialSelection = setOf(itemKeys.first(), itemKeys.last())
        val began = update(existing = null, currentIndex = 2, selection = initialSelection)
        val expanded = update(
            existing = began.state,
            currentIndex = 5,
            selection = began.selection,
        )

        assertEquals(
            initialSelection + itemKeys.subList(2, 6),
            expanded.selection,
        )
    }

    @Test
    fun stayingOnTheCurrentItemDoesNotProduceAnotherUpdate() {
        val began = update(existing = null, currentIndex = 2, selection = emptySet())

        assertNull(
            LazyGridDragSelectionState.update(
                existing = began.state,
                currentIndex = 2,
                itemKeys = itemKeys,
                selection = began.selection,
            ),
        )
    }

    private fun update(
        existing: LazyGridDragSelectionState?,
        currentIndex: Int,
        selection: Set<String>,
    ): LazyGridDragSelectionUpdate = requireNotNull(
        LazyGridDragSelectionState.update(
            existing = existing,
            currentIndex = currentIndex,
            itemKeys = itemKeys,
            selection = selection,
        ),
    )
}
