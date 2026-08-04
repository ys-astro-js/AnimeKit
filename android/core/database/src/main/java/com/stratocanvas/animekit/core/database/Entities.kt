package com.stratocanvas.animekit.core.database

import androidx.room3.Entity
import androidx.room3.ForeignKey
import androidx.room3.Index
import androidx.room3.PrimaryKey
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState

@Entity(
    tableName = "photo_assets",
    indices = [
        Index(value = ["contentUri"], unique = true),
        Index(value = ["mediaStoreVolume", "mediaStoreId"], unique = true),
        Index(value = ["dateAddedMillis", "id"]),
        Index(value = ["availability"]),
    ],
)
internal data class PhotoAssetEntity(
    @PrimaryKey val id: String,
    val contentUri: String,
    val origin: PhotoOrigin,
    val mediaStoreVolume: String?,
    val mediaStoreId: Long?,
    val displayName: String?,
    val mimeType: String?,
    val width: Int?,
    val height: Int?,
    val sizeBytes: Long?,
    val dateAddedMillis: Long,
    val dateModifiedMillis: Long?,
    val processingState: PhotoProcessingState,
    val availability: PhotoAvailability,
)

@Entity(
    tableName = "characters",
    indices = [Index(value = ["normalizedName"], unique = true)],
)
internal data class CharacterEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val name: String,
    val normalizedName: String,
    val createdAtMillis: Long,
    val updatedAtMillis: Long,
)

@Entity(
    tableName = "detected_heads",
    foreignKeys = [
        ForeignKey(
            entity = PhotoAssetEntity::class,
            parentColumns = ["id"],
            childColumns = ["photoId"],
            onDelete = ForeignKey.CASCADE,
        ),
        ForeignKey(
            entity = CharacterEntity::class,
            parentColumns = ["id"],
            childColumns = ["characterId"],
            onDelete = ForeignKey.SET_NULL,
        ),
    ],
    indices = [Index("photoId"), Index("characterId")],
)
internal data class DetectedHeadEntity(
    @PrimaryKey val id: String,
    val photoId: String,
    val characterId: Long?,
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val confidence: Float,
    val embedding: ByteArray,
) {
    override fun equals(other: Any?): Boolean =
        other is DetectedHeadEntity &&
            id == other.id &&
            photoId == other.photoId &&
            characterId == other.characterId &&
            left == other.left &&
            top == other.top &&
            right == other.right &&
            bottom == other.bottom &&
            confidence == other.confidence &&
            embedding.contentEquals(other.embedding)

    override fun hashCode(): Int = 31 * id.hashCode() + embedding.contentHashCode()
}

@Entity(tableName = "sync_cursor")
internal data class SyncCursorEntity(
    @PrimaryKey val singletonId: Int = SINGLETON_ID,
    val timestampMillis: Long,
    val processedIdsAtTimestamp: Set<String>,
) {
    companion object {
        const val SINGLETON_ID = 1
    }
}

@Entity(
    tableName = "duplicate_hashes",
    foreignKeys = [
        ForeignKey(
            entity = PhotoAssetEntity::class,
            parentColumns = ["id"],
            childColumns = ["photoId"],
            onDelete = ForeignKey.CASCADE,
        ),
    ],
)
internal data class DuplicateHashEntity(
    @PrimaryKey val photoId: String,
    val pdqHash: ByteArray,
    val quality: Int,
) {
    override fun equals(other: Any?): Boolean =
        other is DuplicateHashEntity &&
            photoId == other.photoId &&
            pdqHash.contentEquals(other.pdqHash) &&
            quality == other.quality

    override fun hashCode(): Int = 31 * photoId.hashCode() + pdqHash.contentHashCode()
}

@Entity(
    tableName = "duplicate_groups",
    primaryKeys = ["groupId", "photoId"],
    foreignKeys = [
        ForeignKey(
            entity = PhotoAssetEntity::class,
            parentColumns = ["id"],
            childColumns = ["photoId"],
            onDelete = ForeignKey.CASCADE,
        ),
    ],
    indices = [Index("photoId")],
)
internal data class DuplicateGroupEntity(
    val groupId: String,
    val photoId: String,
    val isRecommendedKeeper: Boolean,
)

internal enum class AnalysisRunState {
    Queued,
    Running,
    Completed,
    Failed,
    Cancelled,
}

@Entity(
    tableName = "analysis_runs",
    indices = [Index("state")],
)
internal data class AnalysisRunEntity(
    @PrimaryKey val id: String,
    val state: AnalysisRunState,
    val startedAtMillis: Long?,
    val finishedAtMillis: Long?,
    val totalPhotos: Int,
    val processedPhotos: Int,
    val failedPhotos: Int,
    val lastError: String?,
)
