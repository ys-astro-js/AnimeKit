package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class YoloPostprocessorTest {
    @Test
    fun decodeMapsChannelFirstOutputBackThroughLetterbox() {
        val predictions = YoloPostprocessor.decode(
            values = floatArrayOf(320f, 240f, 100f, 80f, MlContract.DETECTOR_CONFIDENCE),
            shape = longArrayOf(1, 5, 1),
            transform = LetterboxTransform(
                scale = 2f,
                padX = 20,
                padY = 40,
                originalWidth = 300,
                originalHeight = 200,
            ),
        )

        assertEquals(1, predictions.size)
        assertEquals(150f, predictions.single().centerX, 0.0001f)
        assertEquals(100f, predictions.single().centerY, 0.0001f)
        assertEquals(50f, predictions.single().width, 0.0001f)
        assertEquals(40f, predictions.single().height, 0.0001f)
    }

    @Test
    fun nmsRemovesOnlyOverlapAboveExclusiveBoundary() {
        val first = YoloPrediction(50f, 50f, 40f, 40f, 0.9f)
        val same = YoloPrediction(50f, 50f, 40f, 40f, 0.8f)
        val separate = YoloPrediction(150f, 150f, 20f, 20f, 0.7f)

        assertEquals(
            listOf(first, separate),
            YoloPostprocessor.nonMaximumSuppression(listOf(same, separate, first), iouThreshold = 0.5f),
        )
        assertEquals(
            listOf(first, same, separate),
            YoloPostprocessor.nonMaximumSuppression(listOf(first, same, separate), iouThreshold = 1f),
        )
    }

    @Test
    fun confidenceThresholdIsInclusive() {
        val boundary = YoloPrediction(0f, 0f, 10f, 10f, MlContract.DETECTOR_CONFIDENCE)
        assertEquals(listOf(boundary), YoloPostprocessor.nonMaximumSuppression(listOf(boundary)))
        assertTrue(
            YoloPostprocessor.nonMaximumSuppression(
                listOf(boundary.copy(confidence = MlContract.DETECTOR_CONFIDENCE - 0.0001f)),
            ).isEmpty(),
        )
    }
}
