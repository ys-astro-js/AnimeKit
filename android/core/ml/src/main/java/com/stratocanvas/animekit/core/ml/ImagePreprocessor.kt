package com.stratocanvas.animekit.core.ml

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorSpace
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

internal data class LetterboxTransform(
    val scale: Float,
    val padX: Int,
    val padY: Int,
    val originalWidth: Int,
    val originalHeight: Int,
)

internal data class PixelImage(
    val width: Int,
    val height: Int,
    val argb: IntArray,
) {
    init {
        require(width > 0 && height > 0)
        require(argb.size == width * height)
    }
}

internal data class TensorWithTransform(
    val values: FloatArray,
    val transform: LetterboxTransform,
)

internal object ImagePreprocessor {
    private val featureMean = floatArrayOf(0.48145466f, 0.4578275f, 0.40821073f)
    private val featureStandardDeviation = floatArrayOf(0.26862954f, 0.26130258f, 0.27577711f)

    fun detectorTensor(image: Bitmap, size: Int = MlContract.DETECTOR_SIZE): TensorWithTransform =
        detectorTensor(image.toSrgbPixels(), size)

    fun featureTensor(
        image: Bitmap,
        box: NormalizedBox,
        size: Int = MlContract.FEATURE_SIZE,
    ): FloatArray = featureTensor(image.toSrgbPixels(), box, size)

    fun detectorTensor(image: PixelImage, size: Int): TensorWithTransform {
        require(size > 0)
        val scale = minOf(size.toFloat() / image.width, size.toFloat() / image.height)
        val scaledWidth = (image.width * scale).roundToInt().coerceIn(1, size)
        val scaledHeight = (image.height * scale).roundToInt().coerceIn(1, size)
        val padX = (size - scaledWidth) / 2
        val padY = (size - scaledHeight) / 2
        val values = FloatArray(3 * size * size) { 114f / 255f }
        writeBilinearNchw(
            image = image,
            sourceLeft = 0,
            sourceTop = 0,
            sourceWidth = image.width,
            sourceHeight = image.height,
            destination = values,
            destinationSize = size,
            outputLeft = padX,
            outputTop = padY,
            outputWidth = scaledWidth,
            outputHeight = scaledHeight,
            normalize = { channel, value -> value / 255f },
        )
        return TensorWithTransform(
            values,
            LetterboxTransform(scale, padX, padY, image.width, image.height),
        )
    }

    fun featureTensor(image: PixelImage, box: NormalizedBox, size: Int): FloatArray {
        require(size > 0)
        val left = floor(box.minX * image.width).toInt().coerceIn(0, image.width)
        val top = floor(box.minY * image.height).toInt().coerceIn(0, image.height)
        val right = ceil(box.maxX * image.width).toInt().coerceIn(0, image.width)
        val bottom = ceil(box.maxY * image.height).toInt().coerceIn(0, image.height)
        if (right <= left || bottom <= top) {
            throw InvalidImageInputException("Detection crop is empty after clamping")
        }
        val values = FloatArray(3 * size * size)
        writeBilinearNchw(
            image = image,
            sourceLeft = left,
            sourceTop = top,
            sourceWidth = right - left,
            sourceHeight = bottom - top,
            destination = values,
            destinationSize = size,
            outputLeft = 0,
            outputTop = 0,
            outputWidth = size,
            outputHeight = size,
            normalize = { channel, value ->
                (value / 255f - featureMean[channel]) / featureStandardDeviation[channel]
            },
        )
        return values
    }

    private fun writeBilinearNchw(
        image: PixelImage,
        sourceLeft: Int,
        sourceTop: Int,
        sourceWidth: Int,
        sourceHeight: Int,
        destination: FloatArray,
        destinationSize: Int,
        outputLeft: Int,
        outputTop: Int,
        outputWidth: Int,
        outputHeight: Int,
        normalize: (channel: Int, value: Float) -> Float,
    ) {
        val plane = destinationSize * destinationSize
        for (outputY in 0 until outputHeight) {
            val sourceY = (
                sourceTop + ((outputY + 0.5f) * sourceHeight / outputHeight - 0.5f)
            ).coerceIn(sourceTop.toFloat(), (sourceTop + sourceHeight - 1).toFloat())
            val y0 = floor(sourceY).toInt()
            val y1 = (y0 + 1).coerceAtMost(sourceTop + sourceHeight - 1)
            val yWeight = sourceY - y0
            for (outputX in 0 until outputWidth) {
                val sourceX = (
                    sourceLeft + ((outputX + 0.5f) * sourceWidth / outputWidth - 0.5f)
                ).coerceIn(sourceLeft.toFloat(), (sourceLeft + sourceWidth - 1).toFloat())
                val x0 = floor(sourceX).toInt()
                val x1 = (x0 + 1).coerceAtMost(sourceLeft + sourceWidth - 1)
                val xWeight = sourceX - x0
                val topLeft = image.argb[y0 * image.width + x0]
                val topRight = image.argb[y0 * image.width + x1]
                val bottomLeft = image.argb[y1 * image.width + x0]
                val bottomRight = image.argb[y1 * image.width + x1]
                val destinationIndex = (outputTop + outputY) * destinationSize + outputLeft + outputX
                for (channel in 0..2) {
                    val shift = when (channel) {
                        0 -> 16
                        1 -> 8
                        else -> 0
                    }
                    val topValue = channelValue(topLeft, shift) * (1f - xWeight) +
                        channelValue(topRight, shift) * xWeight
                    val bottomValue = channelValue(bottomLeft, shift) * (1f - xWeight) +
                        channelValue(bottomRight, shift) * xWeight
                    destination[channel * plane + destinationIndex] = normalize(
                        channel,
                        topValue * (1f - yWeight) + bottomValue * yWeight,
                    )
                }
            }
        }
    }

    private fun channelValue(pixel: Int, shift: Int): Float = ((pixel ushr shift) and 0xff).toFloat()

    private fun Bitmap.toSrgbPixels(): PixelImage {
        if (isRecycled || width <= 0 || height <= 0) {
            throw InvalidImageInputException("Bitmap is unavailable")
        }
        val srgbBitmap = if (colorSpace?.isSrgb == false || config != Bitmap.Config.ARGB_8888) {
            Bitmap.createBitmap(
                width,
                height,
                Bitmap.Config.ARGB_8888,
                false,
                ColorSpace.get(ColorSpace.Named.SRGB),
            ).also { Canvas(it).drawBitmap(this, 0f, 0f, null) }
        } else {
            this
        }
        return try {
            val pixels = IntArray(width * height)
            srgbBitmap.getPixels(pixels, 0, width, 0, 0, width, height)
            PixelImage(width, height, pixels)
        } finally {
            if (srgbBitmap !== this) srgbBitmap.recycle()
        }
    }
}
