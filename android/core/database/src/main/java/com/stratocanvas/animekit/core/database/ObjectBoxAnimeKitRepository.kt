package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import io.objectbox.Box
import io.objectbox.BoxStore
import io.objectbox.query.Query
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.map

internal class ObjectBoxAnimeKitRepository(
    private val store: BoxStore,
) : AnimeKitRepository {
    private val photoBox: Box<PhotoAssetEntity> = store.boxFor(PhotoAssetEntity::class.java)
    private val headBox: Box<DetectedHeadEntity> = store.boxFor(DetectedHeadEntity::class.java)
    private val characterBox: Box<CharacterEntity> = store.boxFor(CharacterEntity::class.java)
    private val cursorBox: Box<SyncCursorEntity> = store.boxFor(SyncCursorEntity::class.java)
    private val photoQuery = photoBox.query()
        .order(PhotoAssetEntity_.dateAddedMillis)
        .order(PhotoAssetEntity_.assetIdentifier)
        .build()

    override val photos: Flow<List<PhotoAsset>> = callbackFlow {
        val subscription = photoQuery.subscribe().observer { entities ->
            val sendResult = trySend(entities)
            check(sendResult.isSuccess || sendResult.isClosed) {
                "Photo flow rejected the latest query result"
            }
            Unit
        }
        awaitClose(subscription::cancel)
    }
        .buffer(Channel.CONFLATED)
        .map { entities -> entities.map(PhotoAssetEntity::toDomain) }

    override suspend fun snapshot(): LibrarySnapshot = store.callInReadTx {
        LibrarySnapshot(
            photos = photoQuery.find().map(PhotoAssetEntity::toDomain),
            syncCursor = cursorBox.all.firstOrNull()?.toDomain(),
        )
    }

    override suspend fun findByMediaStoreIdentity(
        volume: String,
        mediaStoreId: Long,
    ): PhotoAsset? = findByMediaStoreIdentityEntity(volume, mediaStoreId)?.toDomain()

    override suspend fun findByContentUri(contentUri: String): PhotoAsset? =
        photoBox.findUnique(PhotoAssetEntity_.contentUri.equal(contentUri))?.toDomain()

    override suspend fun initializeSyncCursor(cursor: SyncCursor): Boolean = store.callInTx {
        if (!cursorBox.isEmpty) {
            false
        } else {
            cursorBox.put(cursor.toEntity())
            true
        }
    }

    override suspend fun upsertPhotos(photos: List<PhotoAsset>) {
        if (photos.isEmpty()) return
        store.runInTx { upsertPhotoEntities(photos) }
    }

    override suspend fun upsertPhotosAndAdvanceCursor(
        photos: List<PhotoAsset>,
        cursor: SyncCursor,
    ) {
        store.runInTx {
            upsertPhotoEntities(photos)
            upsertCursor(cursor)
        }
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
        store.runInTx {
            val photo = requireNotNull(
                photoBox.findUnique(PhotoAssetEntity_.assetIdentifier.equal(photoId)),
            ) { "Unknown photo: $photoId" }
            heads.mapNotNull(DetectedHead::characterId).forEach { characterId ->
                require(characterBox.contains(characterId)) { "Unknown character: $characterId" }
            }
            val previousHeads = headBox.find(
                DetectedHeadEntity_.assetIdentifier.equal(photoId),
            )
            if (previousHeads.isNotEmpty()) headBox.remove(previousHeads)
            if (heads.isNotEmpty()) headBox.put(heads.map(DetectedHead::toEntity))
            photo.processingStateRaw = processingState.name
            photoBox.put(photo)
        }
    }

    override suspend fun updateAvailability(updates: Map<String, PhotoAvailability>) {
        if (updates.isEmpty()) return
        store.runInTx {
            updates.forEach { (photoId, availability) ->
                val photo = photoBox.findUnique(
                    PhotoAssetEntity_.assetIdentifier.equal(photoId),
                ) ?: return@forEach
                photo.availabilityRaw = availability.name
                photoBox.put(photo)
            }
        }
    }

    internal fun headsForPhoto(photoId: String): List<DetectedHead> = headBox.find(
        DetectedHeadEntity_.assetIdentifier.equal(photoId),
    ).map(DetectedHeadEntity::toDomain)

    private fun upsertPhotoEntities(photos: List<PhotoAsset>) {
        val latestPhotosByIdentifier = photos.associateBy(PhotoAsset::id)
        validateIdentityConflicts(latestPhotosByIdentifier.values)
        val entities = latestPhotosByIdentifier.values.map { photo ->
            val existing = photoBox.findUnique(
                PhotoAssetEntity_.assetIdentifier.equal(photo.id),
            )
            photo.toEntity(existing?.objectBoxId ?: 0)
        }
        if (entities.isNotEmpty()) photoBox.put(entities)
    }

    private fun validateIdentityConflicts(photos: Collection<PhotoAsset>) {
        val contentOwners = mutableMapOf<String, String>()
        val mediaStoreIdentityOwners = mutableMapOf<Pair<String, Long>, String>()
        photos.forEach { photo ->
            val batchContentOwner = contentOwners.putIfAbsent(photo.contentUri, photo.id)
            require(batchContentOwner == null || batchContentOwner == photo.id) {
                "Content URI already belongs to $batchContentOwner"
            }
            val storedContentOwner = photoBox.findUnique(
                PhotoAssetEntity_.contentUri.equal(photo.contentUri),
            )
            require(storedContentOwner == null || storedContentOwner.assetIdentifier == photo.id) {
                "Content URI already belongs to ${storedContentOwner?.assetIdentifier}"
            }

            val volume = photo.mediaStoreVolume
            val mediaStoreId = photo.mediaStoreId
            if (volume != null && mediaStoreId != null) {
                val identity = volume to mediaStoreId
                val batchIdentityOwner = mediaStoreIdentityOwners.putIfAbsent(identity, photo.id)
                require(batchIdentityOwner == null || batchIdentityOwner == photo.id) {
                    "MediaStore identity already belongs to $batchIdentityOwner"
                }
                val storedIdentityOwner = findByMediaStoreIdentityEntity(volume, mediaStoreId)
                require(storedIdentityOwner == null || storedIdentityOwner.assetIdentifier == photo.id) {
                    "MediaStore identity already belongs to ${storedIdentityOwner?.assetIdentifier}"
                }
            }
        }
    }

    private fun findByMediaStoreIdentityEntity(
        volume: String,
        mediaStoreId: Long,
    ): PhotoAssetEntity? = photoBox.findUnique(
        PhotoAssetEntity_.mediaStoreVolume.equal(volume)
            .and(PhotoAssetEntity_.mediaStoreId.equal(mediaStoreId)),
    )

    private fun upsertCursor(cursor: SyncCursor) {
        val existingId = cursorBox.all.firstOrNull()?.objectBoxId ?: 0
        cursorBox.put(cursor.toEntity(existingId))
    }
}

private fun PhotoAssetEntity.toDomain(): PhotoAsset = PhotoAsset(
    id = assetIdentifier,
    contentUri = contentUri,
    origin = PhotoOrigin.valueOf(originRaw),
    mediaStoreVolume = mediaStoreVolume,
    mediaStoreId = mediaStoreId,
    displayName = displayName,
    mimeType = mimeType,
    width = width,
    height = height,
    sizeBytes = sizeBytes,
    dateAddedMillis = dateAddedMillis,
    dateModifiedMillis = dateModifiedMillis,
    processingState = PhotoProcessingState.valueOf(processingStateRaw),
    availability = PhotoAvailability.valueOf(availabilityRaw),
)

private fun PhotoAsset.toEntity(objectBoxId: Long): PhotoAssetEntity = PhotoAssetEntity(
    objectBoxId = objectBoxId,
    assetIdentifier = id,
    contentUri = contentUri,
    mediaStoreVolume = mediaStoreVolume,
    mediaStoreId = mediaStoreId,
    originRaw = origin.name,
    displayName = displayName,
    mimeType = mimeType,
    width = width,
    height = height,
    sizeBytes = sizeBytes,
    dateAddedMillis = dateAddedMillis,
    dateModifiedMillis = dateModifiedMillis,
    processingStateRaw = processingState.name,
    availabilityRaw = availability.name,
)

private fun DetectedHead.toEntity(): DetectedHeadEntity = DetectedHeadEntity(
    uuid = id,
    assetIdentifier = photoId,
    characterId = characterId ?: 0,
    left = left,
    top = top,
    right = right,
    bottom = bottom,
    confidence = confidence,
    embedding = embedding.toFloatArray(),
)

private fun DetectedHeadEntity.toDomain(): DetectedHead = DetectedHead(
    id = uuid,
    photoId = assetIdentifier,
    characterId = characterId.takeUnless { it == 0L },
    left = left,
    top = top,
    right = right,
    bottom = bottom,
    confidence = confidence,
    embedding = requireNotNull(embedding).toList(),
)

private fun SyncCursorEntity.toDomain(): SyncCursor = SyncCursor(
    timestampMillis = timestampMillis,
    processedIdsAtTimestamp = processedIdentifiersAtTimestamp
        ?.split('\n')
        ?.filterTo(mutableSetOf(), String::isNotEmpty)
        .orEmpty(),
)

private fun SyncCursor.toEntity(objectBoxId: Long = 0): SyncCursorEntity = SyncCursorEntity(
    objectBoxId = objectBoxId,
    timestampMillis = timestampMillis,
    processedIdentifiersAtTimestamp = processedIdsAtTimestamp.sorted().joinToString("\n"),
)

private fun <T> Box<T>.findUnique(condition: io.objectbox.query.QueryCondition<T>): T? =
    query(condition).build().findUniqueAndClose()

private fun <T> Box<T>.find(condition: io.objectbox.query.QueryCondition<T>): List<T> =
    query(condition).build().findAndClose()

private fun <T> Query<T>.findUniqueAndClose(): T? = try {
    findUnique()
} finally {
    close()
}

private fun <T> Query<T>.findAndClose(): List<T> = try {
    find()
} finally {
    close()
}
