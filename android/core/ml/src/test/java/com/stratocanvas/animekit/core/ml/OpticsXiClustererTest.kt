package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OpticsXiClustererTest {
    private val distances = DistanceMatrix(
        listOf(
            floatArrayOf(0f, 0.1f, 0.8f, 0.9f, 0.9f),
            floatArrayOf(0.1f, 0f, 0.85f, 0.9f, 0.9f),
            floatArrayOf(0.8f, 0.85f, 0f, 0.1f, 0.9f),
            floatArrayOf(0.9f, 0.9f, 0.1f, 0f, 0.9f),
            floatArrayOf(0.9f, 0.9f, 0.9f, 0.9f, 0f),
        ),
    )

    @Test
    fun separatesTwoDenseGroupsAndNoiseWithPredecessorCorrection() {
        val labels = OpticsXiClusterer(maxEpsilon = 0.2f, minimumSamples = 2).labels(distances)
        assertEquals(labels[0], labels[1])
        assertEquals(labels[2], labels[3])
        assertNotEquals(labels[0], labels[2])
        assertEquals(-1, labels[4])
    }

    @Test
    fun noiseBecomesStableSingletonCluster() {
        val heads = (0 until 5).map { ClusterHead(it.toString(), floatArrayOf(it.toFloat(), 1f)) }
        val result = OpticsXiClusterer(maxEpsilon = 0.2f, minimumSamples = 2).cluster(heads, distances)
        assertEquals(listOf(listOf("0", "1"), listOf("2", "3"), listOf("4")), result.map { it.headIds })
        assertTrue(result.last().mergedEmbedding.contentEquals(floatArrayOf(4f, 1f)))
    }
}
