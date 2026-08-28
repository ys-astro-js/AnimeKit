package com.stratocanvas.animekit.core.designsystem

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Test

class PaddingValuesTest {
    @Test
    fun combinedPaddingAddsEveryPhysicalEdge() {
        val scaffoldPadding = PaddingValues(start = 1.dp, top = 2.dp, end = 3.dp, bottom = 4.dp)
        val contentPadding = PaddingValues(start = 5.dp, top = 6.dp, end = 7.dp, bottom = 8.dp)

        val combined = scaffoldPadding + contentPadding

        assertEquals(6.dp, combined.calculateLeftPadding(LayoutDirection.Ltr))
        assertEquals(8.dp, combined.calculateTopPadding())
        assertEquals(10.dp, combined.calculateRightPadding(LayoutDirection.Ltr))
        assertEquals(12.dp, combined.calculateBottomPadding())
    }

    @Test
    fun combinedPaddingPreservesStartAndEndInRightToLeftLayouts() {
        val scaffoldPadding = PaddingValues(start = 1.dp, end = 2.dp)
        val contentPadding = PaddingValues(start = 3.dp, end = 4.dp)

        val combined = scaffoldPadding + contentPadding

        assertEquals(6.dp, combined.calculateLeftPadding(LayoutDirection.Rtl))
        assertEquals(4.dp, combined.calculateRightPadding(LayoutDirection.Rtl))
    }
}
