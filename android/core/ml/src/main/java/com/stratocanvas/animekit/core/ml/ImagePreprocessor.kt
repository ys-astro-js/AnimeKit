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

internal data class PixelBounds(
    val left: Int,
    val top: Int,
    val right: Int,
    val bottom: Int,
) {
    val width: Int get() = right - left
    val height: Int get() = bottom - top
}

internal data class TensorWithTransform(
    val values: FloatArray,
    val transform: LetterboxTransform,
)

internal object ImagePreprocessor {
    private const val detectorBackground = 114
    private val featureMean = floatArrayOf(0.48145466f, 0.4578275f, 0.40821073f)
    private val featureStandardDeviation = floatArrayOf(0.26862954f, 0.26130258f, 0.27577711f)

    fun detectorTensor(image: Bitmap, size: Int = MlContract.DETECTOR_SIZE): TensorWithTransform {
        validate(image, size)
        val pixels = image.toSrgbPixels()
        val transform = letterboxTransform(image.width, image.height, size)
        val scaledWidth = (image.width * transform.scale).roundToInt().coerceIn(1, size)
        val scaledHeight = (image.height * transform.scale).roundToInt().coerceIn(1, size)
        val values = FloatArray(3 * size * size) { detectorBackground / 255f }
        writeBilinearNchw(
            image = pixels,
            source = PixelBounds(0, 0, image.width, image.height),
            destination = values,
            destinationSize = size,
            output = PixelBounds(
                transform.padX,
                transform.padY,
                transform.padX + scaledWidth,
                transform.padY + scaledHeight,
            ),
            normalize = { _, value -> value / 255f },
        )
        return TensorWithTransform(values, transform)
    }

    fun featureTensor(
        image: Bitmap,
        box: NormalizedBox,
        size: Int = MlContract.FEATURE_SIZE,
    ): FloatArray {
        validate(image, size)
        val crop = integralCrop(box, image.width, image.height)
        if (crop.width <= 0 || crop.height <= 0) {
            throw InvalidImageInputException("Detection crop is empty after clamping")
        }
        val values = FloatArray(3 * size * size)
        writeBilinearNchw(
            image = image.toSrgbPixels(),
            source = crop,
            destination = values,
            destinationSize = size,
            output = PixelBounds(0, 0, size, size),
            normalize = { channel, value ->
                (value / 255f - featureMean[channel]) / featureStandardDeviation[channel]
            },
        )
        return values
    }

    internal fun letterboxTransform(width: Int, height: Int, size: Int): LetterboxTransform {
        require(width > 0 && height > 0 && size > 0)
        val scale = minOf(size.toFloat() / width, size.toFloat() / height)
        val scaledWidth = (width * scale).roundToInt().coerceIn(1, size)
        val scaledHeight = (height * scale).roundToInt().coerceIn(1, size)
        return LetterboxTransform(
            scale = scale,
            padX = (size - scaledWidth) / 2,
            padY = (size - scaledHeight) / 2,
            originalWidth = width,
            originalHeight = height,
        )
    }

    internal fun integralCrop(box: NormalizedBox, width: Int, height: Int): PixelBounds {
        require(width > 0 && height > 0)
        return PixelBounds(
            left = floor(box.minX * width).toInt().coerceIn(0, width),
            top = floor(box.minY * height).toInt().coerceIn(0, height),
            right = ceil(box.maxX * width).toInt().coerceIn(0, width),
            bottom = ceil(box.maxY * height).toInt().coerceIn(0, height),
        )
    }

    internal fun detectorValues(image: PixelImage): FloatArray = planarRgb(image) { _, value ->
        value / 255f
    }

    internal fun featureValues(image: PixelImage): FloatArray = planarRgb(image) { channel, value ->
        (value / 255f - featureMean[channel]) / featureStandardDeviation[channel]
    }

    private fun planarRgb(
        image: PixelImage,
        normalize: (channel: Int, value: Float) -> Float,
    ): FloatArray {
        val plane = image.width * image.height
        val values = FloatArray(plane * 3)
        image.argb.forEachIndexed { pixelIndex, pixel ->
            values[pixelIndex] = normalize(0, channelValue(pixel, 16))
            values[plane + pixelIndex] = normalize(1, channelValue(pixel, 8))
            values[plane * 2 + pixelIndex] = normalize(2, channelValue(pixel, 0))
        }
        return values
    }

    private fun writeBilinearNchw(
        image: PixelImage,
        source: PixelBounds,
        destination: FloatArray,
        destinationSize: Int,
        output: PixelBounds,
        normalize: (channel: Int, value: Float) -> Float,
    ) {
        val plane = destinationSize * destinationSize
        for (outputY in 0 until output.height) {
            val sourceY = (
                source.top + ((outputY + 0.5f) * source.height / output.height - 0.5f)
            ).coerceIn(source.top.toFloat(), (source.bottom - 1).toFloat())
            val y0 = floor(sourceY).toInt()
            val y1 = (y0 + 1).coerceAtMost(source.bottom - 1)
            val yWeight = sourceY - y0
            for (outputX in 0 until output.width) {
                val sourceX = (
                    source.left + ((outputX + 0.5f) * source.width / output.width - 0.5f)
                ).coerceIn(source.left.toFloat(), (source.right - 1).toFloat())
                val x0 = floor(sourceX).toInt()
                val x1 = (x0 + 1).coerceAtMost(source.right - 1)
                val xWeight = sourceX - x0
                val topLeft = image.argb[y0 * image.width + x0]
                val topRight = image.argb[y0 * image.width + x1]
                val bottomLeft = image.argb[y1 * image.width + x0]
                val bottomRight = image.argb[y1 * image.width + x1]
                val destinationIndex = (output.top + outputY) * destinationSize + output.left + outputX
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

    private fun Bitmap.toSrgbPixels(): PixelImage {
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

    private fun validate(image: Bitmap, size: Int) {
        if (image.isRecycled || image.width <= 0 || image.height <= 0) {
            throw InvalidImageInputException("Bitmap is unavailable")
        }
        require(size > 0)
    }

    private fun channelValue(pixel: Int, shift: Int): Float = ((pixel ushr shift) and 0xff).toFloat()
}
