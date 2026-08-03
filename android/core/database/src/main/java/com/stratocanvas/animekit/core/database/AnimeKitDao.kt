package com.stratocanvas.animekit.core.database

import androidx.room3.Dao
import androidx.room3.Insert
import androidx.room3.OnConflictStrategy
import androidx.room3.Query
import androidx.room3.Transaction
import androidx.room3.Update
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import kotlinx.coroutines.flow.Flow

internal data class DatabaseSnapshot(
    val photos: List<PhotoAssetEntity>,
    val cursor: SyncCursorEntity?,
)

@Dao
internal abstract class AnimeKitDao {
    @Query("SELECT * FROM photo_assets ORDER BY dateAddedMillis ASC, id ASC")
    abstract fun observePhotos(): Flow<List<PhotoAssetEntity>>

    @Query("SELECT * FROM photo_assets ORDER BY dateAddedMillis ASC, id ASC")
    abstract suspend fun allPhotos(): List<PhotoAssetEntity>

    @Query("SELECT * FROM sync_cursor WHERE singletonId = 1")
    abstract suspend fun syncCursor(): SyncCursorEntity?

    @Query(
        """
        SELECT * FROM photo_assets
        WHERE mediaStoreVolume = :volume AND mediaStoreId = :mediaStoreId
        LIMIT 1
        """,
    )
    abstract suspend fun findByMediaStoreIdentity(
        volume: String,
        mediaStoreId: Long,
    ): PhotoAssetEntity?

    @Query("SELECT * FROM photo_assets WHERE contentUri = :contentUri LIMIT 1")
    abstract suspend fun findByContentUri(contentUri: String): PhotoAssetEntity?

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    abstract suspend fun insertPhotoEntities(photos: List<PhotoAssetEntity>): List<Long>

    @Update
    abstract suspend fun updatePhotoEntities(photos: List<PhotoAssetEntity>): Int

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    abstract suspend fun insertSyncCursor(cursor: SyncCursorEntity): Long

    @Update
    abstract suspend fun updateSyncCursor(cursor: SyncCursorEntity): Int

    @Query("DELETE FROM detected_heads WHERE photoId = :photoId")
    abstract suspend fun deleteHeadsForPhoto(photoId: String)

    @Query("SELECT * FROM detected_heads WHERE photoId = :photoId ORDER BY id ASC")
    abstract suspend fun headsForPhoto(photoId: String): List<DetectedHeadEntity>

    @Insert
    abstract suspend fun insertHeads(heads: List<DetectedHeadEntity>)

    @Query("UPDATE photo_assets SET processingState = :state WHERE id = :photoId")
    abstract suspend fun updateProcessingState(
        photoId: String,
        state: PhotoProcessingState,
    ): Int

    @Query("UPDATE photo_assets SET availability = :availability WHERE id = :photoId")
    abstract suspend fun updatePhotoAvailability(
        photoId: String,
        availability: PhotoAvailability,
    )

    @Transaction
    open suspend fun snapshot(): DatabaseSnapshot = DatabaseSnapshot(
        photos = allPhotos(),
        cursor = syncCursor(),
    )

    @Transaction
    open suspend fun upsertPhotoEntities(photos: List<PhotoAssetEntity>) {
        val insertResults = insertPhotoEntities(photos)
        val existing = photos.filterIndexed { index, _ -> insertResults[index] == -1L }
        if (existing.isNotEmpty()) {
            check(updatePhotoEntities(existing) == existing.size) {
                "Photo upsert lost an existing row"
            }
        }
    }

    @Transaction
    open suspend fun upsertSyncCursor(cursor: SyncCursorEntity) {
        if (insertSyncCursor(cursor) == -1L) {
            check(updateSyncCursor(cursor) == 1) { "Sync cursor upsert lost the singleton row" }
        }
    }

    @Transaction
    open suspend fun upsertPhotosAndAdvanceCursor(
        photos: List<PhotoAssetEntity>,
        cursor: SyncCursorEntity,
    ) {
        if (photos.isNotEmpty()) upsertPhotoEntities(photos)
        upsertSyncCursor(cursor)
    }

    @Transaction
    open suspend fun replacePhotoAnalysis(
        photoId: String,
        state: PhotoProcessingState,
        heads: List<DetectedHeadEntity>,
    ) {
        check(updateProcessingState(photoId, state) == 1) { "Unknown photo: $photoId" }
        deleteHeadsForPhoto(photoId)
        if (heads.isNotEmpty()) insertHeads(heads)
    }

    @Transaction
    open suspend fun updateAvailability(updates: Map<String, PhotoAvailability>) {
        updates.forEach { (photoId, availability) ->
            updatePhotoAvailability(photoId, availability)
        }
    }
}
