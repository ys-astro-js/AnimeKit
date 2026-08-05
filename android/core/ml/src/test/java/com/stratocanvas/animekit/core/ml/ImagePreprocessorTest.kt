package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertEquals
import org.junit.Test

class ImagePreprocessorTest {
    @Test
    fun detectorValuesUseRgbNchwNormalization() {
        val values = ImagePreprocessor.detectorValues(
            PixelImage(
                width = 2,
                height = 1,
                argb = intArrayOf(0xffff8000.toInt(), 0xff0040ff.toInt()),
            ),
        )

        assertEquals(1f, values[0], 0.000_001f)
        assertEquals(0f, values[1], 0.000_001f)
        assertEquals(128f / 255f, values[2], 0.000_001f)
        assertEquals(64f / 255f, values[3], 0.000_001f)
        assertEquals(0f, values[4], 0.000_001f)
        assertEquals(1f, values[5], 0.000_001f)
    }

    @Test
    fun letterboxCentersAspectFitImage() {
        val transform = ImagePreprocessor.letterboxTransform(width = 2, height = 1, size = 4)

        assertEquals(2f, transform.scale, 0f)
        assertEquals(0, transform.padX)
        assertEquals(1, transform.padY)
    }

    @Test
    fun featureValuesUseCcipNormalization() {
        val values = ImagePreprocessor.featureValues(
            PixelImage(
                1,
                1,
                intArrayOf(0xffff8000.toInt()),
            ),
        )

        assertEquals((1f - 0.48145466f) / 0.26862954f, values[0], 0.000_001f)
        assertEquals((128f / 255f - 0.4578275f) / 0.26130258f, values[1], 0.000_001f)
        assertEquals(-0.40821073f / 0.27577711f, values[2], 0.000_001f)
    }

    @Test
    fun integralCropRoundsOutwardAndClampsToSourceBounds() {
        assertEquals(
            PixelBounds(0, 2, 6, 10),
            ImagePreprocessor.integralCrop(
                NormalizedBox(-0.2f, 0.21f, 0.51f, 1.2f),
                width = 10,
                height = 10,
            ),
        )
    }
}
