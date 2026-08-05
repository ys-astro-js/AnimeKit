package com.stratocanvas.animekit.core.ml

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ImagePreprocessorInstrumentedTest {
    @Test
    fun detectorTensorUsesExactBilinearValuesAndLetterboxPadding() {
        val bitmap = Bitmap.createBitmap(2, 1, Bitmap.Config.ARGB_8888).apply {
            setPixels(
                intArrayOf(0xff000000.toInt(), 0xffffffff.toInt()),
                0,
                2,
                0,
                0,
                2,
                1,
            )
        }

        val result = ImagePreprocessor.detectorTensor(bitmap, size = 4)

        assertEquals(2f, result.transform.scale, 0f)
        assertEquals(0, result.transform.padX)
        assertEquals(1, result.transform.padY)
        assertEquals(114f / 255f, result.values[0], 0f)
        val firstContentRow = 4
        assertEquals(0f, result.values[firstContentRow], 0f)
        assertEquals(0.25f, result.values[firstContentRow + 1], 0.000_001f)
        assertEquals(0.75f, result.values[firstContentRow + 2], 0.000_001f)
        assertEquals(1f, result.values[firstContentRow + 3], 0f)
        bitmap.recycle()
    }

    @Test
    fun featureTensorCropsAndNormalizesBitmapThroughProductionPath() {
        val bitmap = Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888).apply {
            setPixel(0, 0, 0xffff8000.toInt())
        }

        val tensor = ImagePreprocessor.featureTensor(
            bitmap,
            NormalizedBox(0f, 0f, 1f, 1f),
            size = 1,
        )

        assertEquals((1f - 0.48145466f) / 0.26862954f, tensor[0], 0.000_001f)
        assertEquals((128f / 255f - 0.4578275f) / 0.26130258f, tensor[1], 0.000_001f)
        assertEquals(-0.40821073f / 0.27577711f, tensor[2], 0.000_001f)
        bitmap.recycle()
    }

    @Test
    fun featureTensorRejectsEmptyClampedCrop() {
        val bitmap = Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)

        val failure = runCatching {
            ImagePreprocessor.featureTensor(
                bitmap,
                NormalizedBox(2f, 0f, 3f, 1f),
                size = 1,
            )
        }.exceptionOrNull()

        assertTrue(failure is InvalidImageInputException)
        bitmap.recycle()
    }
}
