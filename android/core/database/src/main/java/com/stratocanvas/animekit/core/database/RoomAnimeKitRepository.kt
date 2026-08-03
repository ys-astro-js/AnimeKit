package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

internal class RoomAnimeKitRepository(
    private val dao: AnimeKitDao,
) : AnimeKitRepository {
    override val photos: Flow<List<PhotoAsset>> = dao.observePhotos().map { entities ->
        entities.map(PhotoAssetEntity::toDomain)
    }

    override suspend fun snapshot(): LibrarySnapshot {
        val snapshot = dao.snapshot()
        return LibrarySnapshot(
            photos = snapshot.photos.map(PhotoAssetEntity::toDomain),
            syncCursor = snapshot.cursor?.toDomain(),
        )
    }

    override suspend fun findByMediaStoreIdentity(
        volume: String,
        mediaStoreId: Long,
    ): PhotoAsset? = dao.findByMediaStoreIdentity(volume, mediaStoreId)?.toDomain()

    override suspend fun findByContentUri(contentUri: String): PhotoAsset? =
        dao.findByContentUri(contentUri)?.toDomain()

    override suspend fun initializeSyncCursor(cursor: SyncCursor): Boolean =
        dao.insertSyncCursor(cursor.toEntity()) != -1L

    override suspend fun upsertPhotos(photos: List<PhotoAsset>) {
        if (photos.isNotEmpty()) dao.upsertPhotoEntities(photos.map(PhotoAsset::toEntity))
    }

    override suspend fun upsertPhotosAndAdvanceCursor(
        photos: List<PhotoAsset>,
        cursor: SyncCursor,
    ) {
        dao.upsertPhotosAndAdvanceCursor(
            photos = photos.map(PhotoAsset::toEntity),
            cursor = cursor.toEntity(),
        )
    }

    override suspend fun replacePhotoAnalysis(
        photoId: String,
        processingState: PhotoProcessingState,
        heads: List<DetectedHead>,
    ) {
        require(heads.all { it.photoId == photoId }) { "Analysis contains a different photo ID" }
        require(heads.all { it.embedding.size == EMBEDDING_DIMENSION }) {
            "Every embedding must contain $EMBEDDING_DIMENSION values"
        }
        dao.replacePhotoAnalysis(
            photoId = photoId,
            state = processingState,
            heads = heads.map(DetectedHead::toEntity),
        )
    }

    override suspend fun updateAvailability(updates: Map<String, PhotoAvailability>) {
        if (updates.isNotEmpty()) dao.updateAvailability(updates)
    }

    private companion object {
        const val EMBEDDING_DIMENSION = 768
    }
}

private fun PhotoAssetEntity.toDomain(): PhotoAsset = PhotoAsset(
    id = id,
    contentUri = contentUri,
    origin = origin,
    mediaStoreVolume = mediaStoreVolume,
    mediaStoreId = mediaStoreId,
    displayName = displayName,
    mimeType = mimeType,
    width = width,
    height = height,
    sizeBytes = sizeBytes,
    dateAddedMillis = dateAddedMillis,
    dateModifiedMillis = dateModifiedMillis,
    processingState = processingState,
    availability = availability,
)

private fun PhotoAsset.toEntity(): PhotoAssetEntity = PhotoAssetEntity(
    id = id,
    contentUri = contentUri,
    origin = origin,
    mediaStoreVolume = mediaStoreVolume,
    mediaStoreId = mediaStoreId,
    displayName = displayName,
    mimeType = mimeType,
    width = width,
    height = height,
    sizeBytes = sizeBytes,
    dateAddedMillis = dateAddedMillis,
    dateModifiedMillis = dateModifiedMillis,
    processingState = processingState,
    availability = availability,
)

private fun DetectedHead.toEntity(): DetectedHeadEntity = DetectedHeadEntity(
    id = id,
    photoId = photoId,
    characterId = characterId,
    left = left,
    top = top,
    right = right,
    bottom = bottom,
    confidence = confidence,
    embedding = DatabaseConverters.floatsToBlob(embedding),
)

private fun SyncCursorEntity.toDomain(): SyncCursor = SyncCursor(
    timestampMillis = timestampMillis,
    processedIdsAtTimestamp = processedIdsAtTimestamp,
)

private fun SyncCursor.toEntity(): SyncCursorEntity = SyncCursorEntity(
    timestampMillis = timestampMillis,
    processedIdsAtTimestamp = processedIdsAtTimestamp,
)
