package com.stratocanvas.animekit.core.ml

import org.junit.Assert.assertEquals
import org.junit.Test

class DuplicateImageDetectorTest {
    @Test
    fun hammingDistanceCountsAll256Bits() {
        val zero = PdqHash(longArrayOf(0, 0, 0, 0))
        val ones = PdqHash(longArrayOf(-1, -1, -1, -1))
        assertEquals(256, zero.hammingDistance(ones))
    }

    @Test
    fun usesInclusivePdqThresholdAndCompleteLinkGroups() {
        val hashes = listOf(
            photoHash("a", 0),
            photoHash("b", 31),
            photoHash("c", 62),
            photoHash("low", 0, quality = 49),
        )

        val groups = DuplicateImageDetector.groups(hashes)

        assertEquals(1, groups.size)
        assertEquals(listOf("a", "b"), groups.single().imageIds)
        assertEquals(88, groups.single().minimumMatchPercentage)
    }

    @Test
    fun groupsAreSortedBySizeThenStableIdentifier() {
        val groups = DuplicateImageDetector.groups(
            listOf(photoHash("z1", 0), photoHash("z2", 0), photoHash("a1", 64), photoHash("a2", 64)),
        )
        assertEquals(listOf("a1|a2", "z1|z2"), groups.map { it.id })
    }

    @Test
    fun keeperUsesResolutionThenOldestKnownDateThenIdentifier() {
        val assets = listOf(
            DuplicateImageAsset("low", 100, 100, 1L),
            DuplicateImageAsset("newer", 200, 200, 200L),
            DuplicateImageAsset("older-b", 200, 200, 100L),
            DuplicateImageAsset("older-a", 200, 200, 100L),
            DuplicateImageAsset("unknown", 200, 200, null),
        )
        assertEquals("older-a", DuplicateImageDetector.recommendedKeeper(assets))
    }

    private fun photoHash(id: String, bits: Int, quality: Int = 100): PdqPhotoHash {
        require(bits in 0..64)
        val word = if (bits == 64) -1L else (1L shl bits) - 1L
        return PdqPhotoHash(id, PdqHash(longArrayOf(word, 0, 0, 0)), quality)
    }
}
