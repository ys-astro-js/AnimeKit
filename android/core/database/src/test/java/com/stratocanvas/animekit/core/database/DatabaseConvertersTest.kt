package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class DatabaseConvertersTest {
    @Test
    fun identifierSetEncodingIsDeterministicAndRoundTripsUnicode() {
        val values = setOf("volume:2", "사진:1", "contains:separator")

        val first = DatabaseConverters.stringSetToBlob(values)
        val second = DatabaseConverters.stringSetToBlob(values.reversed().toSet())

        assertArrayEquals(first, second)
        assertEquals(values, DatabaseConverters.blobToStringSet(first))
    }

    @Test
    fun floatEmbeddingRoundTripsWithoutChangingBits() {
        val embedding = List(768) { index -> Float.fromBits(index * 31) }

        assertEquals(
            embedding.map(Float::toBits),
            DatabaseConverters.blobToFloats(DatabaseConverters.floatsToBlob(embedding))
                .map(Float::toBits),
        )
    }

    @Test
    fun enumConvertersRoundTripEveryPersistedValue() {
        PhotoOrigin.entries.forEach { value ->
            assertEquals(value, DatabaseConverters.stringToPhotoOrigin(value.name))
        }
        PhotoAvailability.entries.forEach { value ->
            assertEquals(value, DatabaseConverters.stringToPhotoAvailability(value.name))
        }
        PhotoProcessingState.entries.forEach { value ->
            assertEquals(value, DatabaseConverters.stringToProcessingState(value.name))
        }
    }
}
