package com.stratocanvas.animekit.core.ml

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorSpace

class PdqHash(words: LongArray) {
    private val storage = words.copyOf()
    val words: LongArray get() = storage.copyOf()

    init {
        require(words.size == WORD_COUNT)
    }

    fun hammingDistance(other: PdqHash): Int =
        storage.indices.sumOf { index -> (storage[index] xor other.storage[index]).countOneBits() }

    override fun equals(other: Any?): Boolean = other is PdqHash && storage.contentEquals(other.storage)
    override fun hashCode(): Int = storage.contentHashCode()

    companion object {
        const val BIT_COUNT = 256
        const val WORD_COUNT = 4
    }
}

data class PdqHashValue(
    val hash: PdqHash,
    val quality: Int,
)

object PdqHasher {
    fun hash(image: Bitmap): PdqHashValue {
        if (image.isRecycled || image.width < 5 || image.height < 5) {
            throw InvalidImageInputException("PDQ input must be at least 5x5 pixels")
        }
        val srgb = if (image.colorSpace?.isSrgb == false || image.config != Bitmap.Config.ARGB_8888) {
            Bitmap.createBitmap(
                image.width,
                image.height,
                Bitmap.Config.ARGB_8888,
                false,
                ColorSpace.get(ColorSpace.Named.SRGB),
            ).also { Canvas(it).drawBitmap(image, 0f, 0f, null) }
        } else {
            image
        }
        return try {
            val pixels = IntArray(srgb.width * srgb.height)
            srgb.getPixels(pixels, 0, srgb.width, 0, 0, srgb.width, srgb.height)
            val rgba = ByteArray(pixels.size * 4)
            pixels.forEachIndexed { index, pixel ->
                val offset = index * 4
                rgba[offset] = (pixel ushr 16).toByte()
                rgba[offset + 1] = (pixel ushr 8).toByte()
                rgba[offset + 2] = pixel.toByte()
                rgba[offset + 3] = (pixel ushr 24).toByte()
            }
            hash(rgba, srgb.width, srgb.height)
        } finally {
            if (srgb !== image) srgb.recycle()
        }
    }

    fun hash(rgba: ByteArray, width: Int, height: Int): PdqHashValue {
        val expectedSize = width.toLong() * height * 4
        if (width < 5 || height < 5 || expectedSize > Int.MAX_VALUE || rgba.size.toLong() != expectedSize) {
            throw InvalidImageInputException("PDQ RGBA buffer dimensions are invalid")
        }
        val words = LongArray(PdqHash.WORD_COUNT)
        val quality = IntArray(1)
        if (!PdqNative.hashRgba(rgba, width, height, words, quality)) {
            throw InvalidImageInputException("PDQ native hashing failed")
        }
        return PdqHashValue(PdqHash(words), quality.single())
    }
}

internal object PdqNative {
    init {
        System.loadLibrary("animekit_pdq")
    }

    external fun hashRgba(
        rgba: ByteArray,
        width: Int,
        height: Int,
        hashWords: LongArray,
        quality: IntArray,
    ): Boolean
}
