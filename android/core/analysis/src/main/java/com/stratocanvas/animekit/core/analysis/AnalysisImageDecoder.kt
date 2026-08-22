package com.stratocanvas.animekit.core.analysis

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.net.Uri
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

fun interface AnalysisImageDecoder {
    suspend fun decode(contentUri: String): Bitmap
}

class AndroidAnalysisImageDecoder(
    private val contentResolver: ContentResolver,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val maxImageSidePixels: Int = DEFAULT_MAX_IMAGE_SIDE_PIXELS,
) : AnalysisImageDecoder {
    override suspend fun decode(contentUri: String): Bitmap = withContext(ioDispatcher) {
        val source = ImageDecoder.createSource(contentResolver, Uri.parse(contentUri))
        val decoded = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            decoder.setOnPartialImageListener { false }
            val longestSide = max(info.size.width, info.size.height)
            if (longestSide > maxImageSidePixels) {
                val scale = maxImageSidePixels.toFloat() / longestSide
                decoder.setTargetSize(
                    (info.size.width * scale).roundToInt().coerceAtLeast(1),
                    (info.size.height * scale).roundToInt().coerceAtLeast(1),
                )
            }
        }
        if (decoded.config == Bitmap.Config.ARGB_8888 && decoded.colorSpace?.isSrgb != false) {
            decoded
        } else {
            Bitmap.createBitmap(
                decoded.width,
                decoded.height,
                Bitmap.Config.ARGB_8888,
                false,
                ColorSpace.get(ColorSpace.Named.SRGB),
            ).also { converted ->
                Canvas(converted).drawBitmap(decoded, 0f, 0f, null)
                decoded.recycle()
            }
        }
    }

    private companion object {
        const val DEFAULT_MAX_IMAGE_SIDE_PIXELS = 2_048
    }
}
