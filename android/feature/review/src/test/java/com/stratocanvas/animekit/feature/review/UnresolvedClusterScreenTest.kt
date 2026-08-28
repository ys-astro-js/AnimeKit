package com.stratocanvas.animekit.feature.review

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UnresolvedClusterScreenTest {
    @Test
    fun splitActionIsEnabledForOneSelectedHeadInMultiHeadCluster() {
        assertTrue(
            isSplitActionEnabled(
                isSelecting = true,
                selectedHeadCount = 1,
                totalHeadCount = 3,
                isBusy = false,
            ),
        )
    }

    @Test
    fun splitActionRequiresSelectionAndMultiHeadCluster() {
        assertFalse(
            isSplitActionEnabled(
                isSelecting = true,
                selectedHeadCount = 0,
                totalHeadCount = 3,
                isBusy = false,
            ),
        )
        assertFalse(
            isSplitActionEnabled(
                isSelecting = true,
                selectedHeadCount = 1,
                totalHeadCount = 1,
                isBusy = false,
            ),
        )
        assertFalse(
            isSplitActionEnabled(
                isSelecting = false,
                selectedHeadCount = 1,
                totalHeadCount = 3,
                isBusy = false,
            ),
        )
        assertFalse(
            isSplitActionEnabled(
                isSelecting = true,
                selectedHeadCount = 1,
                totalHeadCount = 3,
                isBusy = true,
            ),
        )
    }
}
