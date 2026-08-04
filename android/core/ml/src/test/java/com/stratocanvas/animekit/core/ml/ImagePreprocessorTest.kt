package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class ImagePreprocessorTest {
    @Test
    fun detectorTensorUsesRgbNchwAndLetterboxPadding() {
        val image = PixelImage(
            width = 2,
            height = 1,
            argb = intArrayOf(0xffff8000.toInt(), 0xff0040ff.toInt()),
        )

        val result = ImagePreprocessor.detectorTensor(image, size = 2)

        assertEquals(1f, result.values[0], 0.000_001f)
        assertEquals(0f, result.values[1], 0.000_001f)
        assertEquals(128f / 255f, result.values[4], 0.000_001f)
        assertEquals(64f / 255f, result.values[5], 0.000_001f)
        assertEquals(0f, result.values[8], 0.000_001f)
        assertEquals(1f, result.values[9], 0.000_001f)
        assertEquals(114f / 255f, result.values[2], 0.000_001f)
        assertEquals(1f, result.transform.scale, 0f)
        assertEquals(0, result.transform.padX)
        assertEquals(0, result.transform.padY)
    }

    @Test
    fun detectorTensorCentersAspectFitImage() {
        val result = ImagePreprocessor.detectorTensor(
            PixelImage(2, 1, intArrayOf(0xff000000.toInt(), 0xffffffff.toInt())),
            size = 4,
        )

        assertEquals(2f, result.transform.scale, 0f)
        assertEquals(0, result.transform.padX)
        assertEquals(1, result.transform.padY)
        assertEquals(114f / 255f, result.values[0], 0.000_001f)
    }

    @Test
    fun bilinearUpscaleClampsSamplingCoordinatesAtImageEdges() {
        val result = ImagePreprocessor.detectorTensor(
            PixelImage(2, 1, intArrayOf(0xff000000.toInt(), 0xffffffff.toInt())),
            size = 4,
        )

        assertEquals(0f, result.values[4], 0.000_001f)
        assertEquals(0.25f, result.values[5], 0.000_001f)
        assertEquals(0.75f, result.values[6], 0.000_001f)
        assertEquals(1f, result.values[7], 0.000_001f)
    }

    @Test
    fun featureTensorUsesInclusiveIntegralCropAndCcipNormalization() {
        val image = PixelImage(
            2,
            1,
            intArrayOf(0xffff8000.toInt(), 0xff0000ff.toInt()),
        )

        val tensor = ImagePreprocessor.featureTensor(
            image,
            NormalizedBox(-0.2f, -0.2f, 0.5f, 1.2f),
            size = 1,
        )

        assertEquals((1f - 0.48145466f) / 0.26862954f, tensor[0], 0.000_001f)
        assertEquals((128f / 255f - 0.4578275f) / 0.26130258f, tensor[1], 0.000_001f)
        assertEquals(-0.40821073f / 0.27577711f, tensor[2], 0.000_001f)
    }

    @Test
    fun featureTensorRejectsEmptyClampedCrop() {
        assertThrows(InvalidImageInputException::class.java) {
            ImagePreprocessor.featureTensor(
                PixelImage(1, 1, intArrayOf(0xff000000.toInt())),
                NormalizedBox(2f, 0f, 3f, 1f),
                size = 1,
            )
        }
    }
}
