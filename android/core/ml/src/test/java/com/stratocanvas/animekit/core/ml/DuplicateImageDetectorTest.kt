package com.stratocanvas.animekit.core.ml

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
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
            photoHash("a-base", 0),
            photoHash("b-duplicate", 0),
            photoHash("c-distance-31", 31),
            photoHash("d-distance-32", 32),
            photoHash("e-low-quality", 0, quality = 49),
        )

        val groups = DuplicateImageDetector.groups(hashes)

        assertEquals(1, groups.size)
        assertEquals(listOf("a-base", "b-duplicate", "c-distance-31"), groups.single().imageIds)
        assertEquals(88, groups.single().minimumMatchPercentage)
    }

    @Test
    fun distance32DoesNotJoinAndQuality49IsExcluded() {
        val groups = DuplicateImageDetector.groups(
            listOf(
                photoHash("a", 0, quality = 50),
                photoHash("b", 32, quality = 50),
                photoHash("c", 0, quality = 49),
            ),
        )
        assertTrue(groups.isEmpty())
    }

    @Test
    fun completeLinkRejectsNonTransitiveThirdMember() {
        val hashes = listOf(
            photoHash("a", 0),
            photoHash("b", 31),
            photoHash("c", 62),
        )

        val groups = DuplicateImageDetector.groups(hashes)

        assertEquals(listOf(listOf("a", "b")), groups.map { it.imageIds })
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

    @Test
    fun keeperDoesNotUseDateAddedAndPrefersKnownCreationTime() {
        val assets = listOf(
            DuplicateImageAsset("added-old-created-new", 200, 200, 500L),
            DuplicateImageAsset("added-new-created-old", 200, 200, 100L),
        )
        assertEquals("added-new-created-old", DuplicateImageDetector.recommendedKeeper(assets))
        assertFalse(DuplicateImageDetector.recommendedKeeper(assets) == "added-old-created-new")
    }

    @Test
    fun goldenJsonContractMatchesDetectorThresholdsAndIosFixtures() {
        val root = requireNotNull(
            javaClass.classLoader?.getResourceAsStream("phase8-duplicate-golden.json"),
        ).bufferedReader().use { reader ->
            Json.parseToJsonElement(reader.readText()).jsonObject
        }
        val thresholds = root.getValue("thresholds").jsonObject
        assertEquals(
            thresholds.getValue("maximumHammingDistance").jsonPrimitive.int,
            DuplicateImageDetector.MAXIMUM_HAMMING_DISTANCE,
        )
        assertEquals(
            thresholds.getValue("minimumQuality").jsonPrimitive.int,
            DuplicateImageDetector.MINIMUM_QUALITY,
        )
        assertEquals(
            "pdq-q50-d31-complete-link-v1",
            thresholds.getValue("groupingVersion").jsonPrimitive.content,
        )

        root.getValue("cases").jsonArray.forEach { element ->
            val fixture = element.jsonObject
            fixture["hashes"]?.jsonArray?.let { hashes ->
                val groups = DuplicateImageDetector.groups(
                    hashes.map { hashElement ->
                        val hash = hashElement.jsonObject
                        photoHash(
                            id = hash.getValue("id").jsonPrimitive.content,
                            bits = hash.getValue("bits").jsonPrimitive.int,
                            quality = hash.getValue("quality").jsonPrimitive.int,
                        )
                    },
                )
                fixture["expectedGroupIds"]?.jsonArray?.let { expected ->
                    assertEquals(
                        expected.map { it.jsonPrimitive.content },
                        groups.map { it.id },
                    )
                }
                fixture["expectedMembers"]?.jsonArray?.let { expected ->
                    assertEquals(
                        expected.map { members ->
                            members.jsonArray.map { it.jsonPrimitive.content }
                        },
                        groups.map { it.imageIds },
                    )
                }
                fixture["expectedMatchPercentages"]?.jsonArray?.let { expected ->
                    assertEquals(
                        expected.map { it.jsonPrimitive.int },
                        groups.map { it.minimumMatchPercentage },
                    )
                }
            }
            fixture["assets"]?.jsonArray?.let { assets ->
                val actualKeeper = DuplicateImageDetector.recommendedKeeper(
                    assets.map { assetElement ->
                        val asset = assetElement.jsonObject
                        DuplicateImageAsset(
                            imageId = asset.getValue("id").jsonPrimitive.content,
                            pixelWidth = asset.getValue("width").jsonPrimitive.int,
                            pixelHeight = asset.getValue("height").jsonPrimitive.int,
                            creationTimeMillis = asset
                                .getValue("creationTimeMillis")
                                .jsonPrimitive
                                .longOrNull,
                        )
                    },
                )
                assertEquals(
                    fixture.getValue("expectedKeeper").jsonPrimitive.content,
                    actualKeeper,
                )
            }
        }
    }

    private fun photoHash(id: String, bits: Int, quality: Int = 100): PdqPhotoHash {
        require(bits in 0..64)
        val word = if (bits == 64) -1L else (1L shl bits) - 1L
        return PdqPhotoHash(id, PdqHash(longArrayOf(word, 0, 0, 0)), quality)
    }
}
