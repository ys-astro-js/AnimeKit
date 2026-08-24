package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.CharacterDataArchiveCodec
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveContract
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveException
import com.stratocanvas.animekit.core.domain.PortableCharacter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.Assert.assertThrows

class CharacterDataArchiveCodecTest {
    @Test
    fun exportContainsOnlyNamesAndEmbeddingsWithRequiredKeys() {
        val character = PortableCharacter("테스트 캐릭터", embedding(0))
        val encoded = CharacterDataArchiveCodec.encode(listOf(character), MODEL)
        val json = encoded.toString(Charsets.UTF_8)

        assertTrue(json.contains("\"typeIdentifier\""))
        assertTrue(json.contains("\"formatVersion\""))
        assertTrue(json.contains("\"embeddingModelVersion\""))
        assertTrue(json.contains("\"characters\""))
        assertTrue(json.contains("\"name\""))
        assertTrue(json.contains("\"mergedEmbedding\""))
        assertTrue(!json.contains("representative"))
        assertTrue(!json.contains("album"))

        val decoded = CharacterDataArchiveCodec.decode(encoded, MODEL)
        assertEquals(listOf(character), decoded)
    }

    @Test
    fun roundTripReinterpretsTheSameWireValues() {
        val characters = listOf(
            PortableCharacter("Alpha", embedding(1)),
            PortableCharacter("Zulu", embedding(2)),
        )
        val encoded = CharacterDataArchiveCodec.encode(characters, MODEL)
        val decoded = CharacterDataArchiveCodec.decode(encoded, MODEL)
        val reencoded = CharacterDataArchiveCodec.encode(decoded, MODEL)
        assertEquals(decoded, CharacterDataArchiveCodec.decode(reencoded, MODEL))
        assertEquals(characters, decoded)
    }

    @Test
    fun emptyArchiveIsValid() {
        val encoded = CharacterDataArchiveCodec.encode(emptyList(), MODEL)
        assertEquals(emptyList<PortableCharacter>(), CharacterDataArchiveCodec.decode(encoded, MODEL))
    }

    @Test
    fun iosFormatV1FixtureRoundTripsThroughAndroidCodec() {
        val fixture = """
            {
              "typeIdentifier": "${CharacterDataArchiveContract.TYPE_IDENTIFIER}",
              "formatVersion": 1,
              "embeddingModelVersion": "$MODEL",
              "characters": [
                {
                  "name": "Hero",
                  "mergedEmbedding": ${embeddingJson(1)}
                }
              ]
            }
        """.trimIndent().toByteArray()
        val decoded = CharacterDataArchiveCodec.decode(fixture, MODEL)
        assertEquals("Hero", decoded.single().name)
        assertEquals(768, decoded.single().mergedEmbedding.size)
        val reencoded = CharacterDataArchiveCodec.encode(decoded, MODEL)
        assertEquals(decoded, CharacterDataArchiveCodec.decode(reencoded, MODEL))
    }

    @Test
    fun unknownFieldsAreIgnored() {
        val json = """
            {
              "typeIdentifier": "${CharacterDataArchiveContract.TYPE_IDENTIFIER}",
              "formatVersion": 1,
              "embeddingModelVersion": "$MODEL",
              "extra": { "ignored": true },
              "characters": [
                {
                  "name": "Hero",
                  "mergedEmbedding": ${embeddingJson(3)},
                  "legacyAlbum": "album"
                }
              ]
            }
        """.trimIndent()
        val decoded = CharacterDataArchiveCodec.decode(json.toByteArray(), MODEL)
        assertEquals("Hero", decoded.single().name)
        assertEquals(768, decoded.single().mergedEmbedding.size)
    }

    @Test
    fun rejectsMalformedJsonAndMissingFields() {
        assertThrows(CharacterDataArchiveException.InvalidFile::class.java) {
            CharacterDataArchiveCodec.decode("{".toByteArray(), MODEL)
        }
        assertThrows(CharacterDataArchiveException.InvalidFile::class.java) {
            CharacterDataArchiveCodec.decode(
                """{"typeIdentifier":"${CharacterDataArchiveContract.TYPE_IDENTIFIER}"}""".toByteArray(),
                MODEL,
            )
        }
    }

    @Test
    fun rejectsMalformedUtf8InsideAString() {
        val archive = charactersJson(listOf("Hero" to embedding(0)))
        val nameStart = archive.indexOfSubsequence("Hero".toByteArray())
        archive[nameStart] = 0xC3.toByte()
        archive[nameStart + 1] = 0x28

        assertThrows(CharacterDataArchiveException.InvalidFile::class.java) {
            CharacterDataArchiveCodec.decode(archive, MODEL)
        }
    }

    @Test
    fun rejectsWrongIdentifierVersionAndModel() {
        assertThrows(CharacterDataArchiveException.InvalidTypeIdentifier::class.java) {
            CharacterDataArchiveCodec.decode(archiveJson(type = "com.example.other"), MODEL)
        }
        assertThrows(CharacterDataArchiveException.UnsupportedFormatVersion::class.java) {
            CharacterDataArchiveCodec.decode(archiveJson(version = 2), MODEL)
        }
        assertThrows(CharacterDataArchiveException.IncompatibleEmbeddingModel::class.java) {
            CharacterDataArchiveCodec.decode(archiveJson(model = "other-model"), MODEL)
        }
    }

    @Test
    fun rejectsEmptyDuplicateAndInvalidEmbeddings() {
        assertThrows(CharacterDataArchiveException.EmptyCharacterName::class.java) {
            CharacterDataArchiveCodec.decode(charactersJson(listOf("   " to embedding(0))), MODEL)
        }
        assertThrows(CharacterDataArchiveException.DuplicateCharacterName::class.java) {
            CharacterDataArchiveCodec.decode(
                charactersJson(listOf("Héro" to embedding(0), "hero" to embedding(1))),
                MODEL,
            )
        }
        assertThrows(CharacterDataArchiveException.InvalidEmbeddingDimension::class.java) {
            CharacterDataArchiveCodec.decode(
                charactersJson(listOf("Hero" to List(767) { 0f })),
                MODEL,
            )
        }
        assertThrows(CharacterDataArchiveException.InvalidEmbeddingDimension::class.java) {
            CharacterDataArchiveCodec.decode(
                charactersJson(listOf("Hero" to List(769) { 0f })),
                MODEL,
            )
        }
        val nanJson = charactersJson(listOf("Hero" to List(768) { 0f }))
            .toString(Charsets.UTF_8)
            .replaceFirst("0.0", "NaN")
        assertThrows(CharacterDataArchiveException::class.java) {
            CharacterDataArchiveCodec.decode(nanJson.toByteArray(), MODEL)
        }
    }

    private fun archiveJson(
        type: String = CharacterDataArchiveContract.TYPE_IDENTIFIER,
        version: Int = 1,
        model: String = MODEL,
    ): ByteArray = """
        {
          "typeIdentifier": "$type",
          "formatVersion": $version,
          "embeddingModelVersion": "$model",
          "characters": []
        }
    """.trimIndent().toByteArray()

    private fun charactersJson(characters: List<Pair<String, List<Float>>>): ByteArray {
        val items = characters.joinToString(",") { (name, embedding) ->
            """{"name":"$name","mergedEmbedding":${embedding.joinToString(prefix = "[", postfix = "]")}}"""
        }
        return """
            {
              "typeIdentifier": "${CharacterDataArchiveContract.TYPE_IDENTIFIER}",
              "formatVersion": 1,
              "embeddingModelVersion": "$MODEL",
              "characters": [$items]
            }
        """.trimIndent().toByteArray()
    }

    private fun embeddingJson(seed: Int) = embedding(seed).joinToString(prefix = "[", postfix = "]")

    private fun ByteArray.indexOfSubsequence(needle: ByteArray): Int {
        val index = indices.firstOrNull { start ->
            start + needle.size <= size && needle.indices.all { offset ->
                this[start + offset] == needle[offset]
            }
        }
        return requireNotNull(index) { "Missing test marker" }
    }

    private fun embedding(seed: Int) = List(CharacterDataArchiveContract.EMBEDDING_DIMENSIONS) { index ->
        if (index == seed) 1f else 0f
    }

    private companion object {
        const val MODEL = "eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned"
    }
}
