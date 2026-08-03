package com.stratocanvas.animekit.core.database

import androidx.room3.ColumnTypeConverter
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets

internal object DatabaseConverters {
    @ColumnTypeConverter
    fun photoOriginToString(value: PhotoOrigin): String = value.name

    @ColumnTypeConverter
    fun stringToPhotoOrigin(value: String): PhotoOrigin = PhotoOrigin.valueOf(value)

    @ColumnTypeConverter
    fun photoAvailabilityToString(value: PhotoAvailability): String = value.name

    @ColumnTypeConverter
    fun stringToPhotoAvailability(value: String): PhotoAvailability =
        PhotoAvailability.valueOf(value)

    @ColumnTypeConverter
    fun processingStateToString(value: PhotoProcessingState): String = value.name

    @ColumnTypeConverter
    fun stringToProcessingState(value: String): PhotoProcessingState =
        PhotoProcessingState.valueOf(value)

    @ColumnTypeConverter
    fun managedCopyStateToString(value: ManagedCopyState): String = value.name

    @ColumnTypeConverter
    fun stringToManagedCopyState(value: String): ManagedCopyState =
        ManagedCopyState.valueOf(value)

    @ColumnTypeConverter
    fun analysisRunStateToString(value: AnalysisRunState): String = value.name

    @ColumnTypeConverter
    fun stringToAnalysisRunState(value: String): AnalysisRunState =
        AnalysisRunState.valueOf(value)

    @ColumnTypeConverter
    fun outboxOperationToString(value: GalleryOutboxOperation): String = value.name

    @ColumnTypeConverter
    fun stringToOutboxOperation(value: String): GalleryOutboxOperation =
        GalleryOutboxOperation.valueOf(value)

    @ColumnTypeConverter
    fun stringSetToBlob(values: Set<String>): ByteArray {
        val sortedBytes = values
            .asSequence()
            .sorted()
            .map { it.toByteArray(StandardCharsets.UTF_8) }
            .toList()
        val totalSize = Int.SIZE_BYTES + sortedBytes.sumOf { Int.SIZE_BYTES + it.size }
        return ByteBuffer.allocate(totalSize)
            .order(ByteOrder.BIG_ENDIAN)
            .apply {
                putInt(sortedBytes.size)
                sortedBytes.forEach { value ->
                    putInt(value.size)
                    put(value)
                }
            }
            .array()
    }

    @ColumnTypeConverter
    fun blobToStringSet(blob: ByteArray): Set<String> {
        val buffer = ByteBuffer.wrap(blob).order(ByteOrder.BIG_ENDIAN)
        require(buffer.remaining() >= Int.SIZE_BYTES) { "Invalid identifier set" }
        val count = buffer.int
        require(count >= 0) { "Invalid identifier count" }
        return buildSet(count) {
            repeat(count) {
                require(buffer.remaining() >= Int.SIZE_BYTES) { "Invalid identifier length" }
                val length = buffer.int
                require(length >= 0 && length <= buffer.remaining()) { "Invalid identifier data" }
                val bytes = ByteArray(length)
                buffer.get(bytes)
                add(String(bytes, StandardCharsets.UTF_8))
            }
            require(!buffer.hasRemaining()) { "Unexpected identifier data" }
        }
    }

    fun floatsToBlob(values: List<Float>): ByteArray = ByteBuffer
        .allocate(values.size * Float.SIZE_BYTES)
        .order(ByteOrder.LITTLE_ENDIAN)
        .apply { values.forEach(::putFloat) }
        .array()

    fun blobToFloats(blob: ByteArray): List<Float> {
        require(blob.size % Float.SIZE_BYTES == 0) { "Invalid float blob size" }
        val buffer = ByteBuffer.wrap(blob).order(ByteOrder.LITTLE_ENDIAN)
        return List(blob.size / Float.SIZE_BYTES) { buffer.float }
    }
}
