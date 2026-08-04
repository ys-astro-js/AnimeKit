package com.stratocanvas.animekit.core.ml

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PdqHasherInstrumentedTest {
    @Test
    fun referenceHasherProducesStableHashAndQualityThroughJni() {
        val width = 64
        val height = 64
        val rgba = ByteArray(width * height * 4) { 0xff.toByte() }
        for (y in 0 until height) {
            for (x in 0 until width) {
                val offset = (y * width + x) * 4
                rgba[offset] = (x * 4).toByte()
                rgba[offset + 1] = (y * 4).toByte()
                rgba[offset + 2] = ((x + y) * 2).toByte()
            }
        }

        val value = PdqHasher.hash(rgba, width, height)

        assertArrayEquals(
            longArrayOf(
                0x65c2_c35b_bdc2_0d31UL.toLong(),
                0x210f_6bee_129a_1ca3UL.toLong(),
                0xb577_9566_2a25_56c3UL.toLong(),
                0x9ad6_1aaf_5f25_d08eUL.toLong(),
            ),
            value.hash.words,
        )
        assertEquals(44, value.quality)
    }
}
