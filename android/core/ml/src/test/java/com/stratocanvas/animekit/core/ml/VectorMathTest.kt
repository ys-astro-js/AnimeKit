package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import kotlin.math.sqrt

class VectorMathTest {
    @Test
    fun mergeCcipPreservesAverageMagnitudeAndDirection() {
        val merged = VectorMath.mergeCcip(listOf(floatArrayOf(2f, 0f), floatArrayOf(0f, 2f)))
        assertArrayEquals(floatArrayOf(sqrt(2f), sqrt(2f)), merged, 0.0001f)
        assertEquals(2f, VectorMath.l2Norm(merged), 0.0001f)
    }

    @Test
    fun ccipDistanceMatchesOfficialMapping() {
        assertEquals(0f, VectorMath.ccipDistance(floatArrayOf(1f, 0f), floatArrayOf(1f, 0f)), 0.0001f)
        assertEquals(0.5f, VectorMath.ccipDistance(floatArrayOf(1f, 0f), floatArrayOf(0f, 1f)), 0.0001f)
        assertEquals(1f, VectorMath.ccipDistance(floatArrayOf(1f, 0f), floatArrayOf(-1f, 0f)), 0.0001f)
    }

    @Test
    fun medoidUsesMinimumTotalDistance() {
        val distances = DistanceMatrix(
            listOf(
                floatArrayOf(0f, 1f, 4f),
                floatArrayOf(1f, 0f, 2f),
                floatArrayOf(4f, 2f, 0f),
            ),
        )
        assertEquals(1, VectorMath.medoidIndex(listOf(0, 1, 2), distances))
    }

    @Test
    fun vectorsRejectMismatchedDimensionsAndNonFiniteValues() {
        assertThrows(IllegalArgumentException::class.java) {
            VectorMath.cosineDistance(floatArrayOf(1f), floatArrayOf(1f, 2f))
        }
        assertThrows(IllegalArgumentException::class.java) {
            VectorMath.l2Norm(floatArrayOf(Float.NaN))
        }
        assertThrows(IllegalArgumentException::class.java) {
            DistanceMatrix(1, floatArrayOf(Float.POSITIVE_INFINITY))
        }
    }
}
