package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.AnalysisCandidate
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AnimeKitDataRepository
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterCandidate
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
) : AnimeKitDataRepository {
    private val photoBox: Box<PhotoAssetEntity> = store.boxFor(PhotoAssetEntity::class.java)
    private val headBox: Box<DetectedHeadEntity> = store.boxFor(DetectedHeadEntity::class.java)
    private val characterBox: Box<CharacterEntity> = store.boxFor(CharacterEntity::class.java)
    private val cursorBox: Box<SyncCursorEntity> = store.boxFor(SyncCursorEntity::class.java)
    private val runBox: Box<AnalysisRunEntity> = store.boxFor(AnalysisRunEntity::class.java)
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

    override val latestAnalysisRun: Flow<AnalysisRun?> = callbackFlow {
        val subscription = runBox.query().build().subscribe().observer { entities ->
            val sendResult = trySend(entities.maxByOrNull(AnalysisRunEntity::objectBoxId))
            check(sendResult.isSuccess || sendResult.isClosed) {
                "Analysis run flow rejected the latest query result"
            }
            Unit
        }
        awaitClose(subscription::cancel)
    }
        .buffer(Channel.CONFLATED)
        .map { entity -> entity?.toDomain() }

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

    override suspend fun beginOrResumeRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun = store.callInTx {
        runBox.findUnique(AnalysisRunEntity_.runIdentifier.equal(runId))?.toDomain()
            ?: createRun(runId, revision, createdAtMillis).toDomain()
    }

    override suspend fun run(runId: String): AnalysisRun? =
        runBox.findUnique(AnalysisRunEntity_.runIdentifier.equal(runId))?.toDomain()

    override suspend fun claimNextPhoto(
        runId: String,
        startedAtMillis: Long,
    ): AnalysisCandidate? = store.callInTx {
        val run = requireRun(runId)
        check(run.stateRaw in CLAIMABLE_RUN_STATES) { "Run cannot claim photos: ${run.stateRaw}" }
        val photo = photoBox.query(
            PhotoAssetEntity_.analysisRunIdentifier.equal(runId).and(
                PhotoAssetEntity_.processingStateRaw.equal(PhotoProcessingState.Pending.name)
                    .or(
                        PhotoAssetEntity_.processingStateRaw.equal(
                            PhotoProcessingState.Processing.name,
                        ),
                    ),
            ),
        )
            .order(PhotoAssetEntity_.dateAddedMillis)
            .order(PhotoAssetEntity_.assetIdentifier)
            .build()
            .findFirstAndClose()
            ?: return@callInTx null
        photo.processingStateRaw = PhotoProcessingState.Processing.name
        photo.lastAnalysisRevision = run.revision
        photo.lastAnalysisSourceModifiedMillis = photo.dateModifiedMillis
        photo.analysisFailureKindRaw = null
        photo.analysisFailureMessage = null
        photoBox.put(photo)
        run.stateRaw = AnalysisRunState.Running.name
        if (run.startedAtMillis == null) run.startedAtMillis = startedAtMillis
        run.currentPhotoIdentifier = photo.assetIdentifier
        runBox.put(run)
        AnalysisCandidate(
            photo = photo.toDomain(),
            revision = run.revision,
            sourceModifiedMillis = photo.dateModifiedMillis,
        )
    }

    override suspend fun checkpointSuccess(
        runId: String,
        photoId: String,
        heads: List<DetectedHead>,
    ) {
        require(heads.all { it.photoId == photoId }) { "Analysis contains a different photo ID" }
        require(heads.all { it.embedding.size == EMBEDDING_DIMENSION }) {
            "Every embedding must contain $EMBEDDING_DIMENSION values"
        }
        store.runInTx {
            val run = requireRun(runId)
            val photo = requireClaimedPhoto(runId, photoId)
            heads.mapNotNull(DetectedHead::characterId).forEach { characterId ->
                require(characterBox.contains(characterId)) { "Unknown character: $characterId" }
            }
            val previousHeads = headBox.find(DetectedHeadEntity_.assetIdentifier.equal(photoId))
            val affectedIds = previousHeads.mapNotNullTo(mutableSetOf()) {
                it.characterId.takeUnless { id -> id == 0L }
            }
            affectedIds += heads.mapNotNull(DetectedHead::characterId)
            clearCharacterAggregates(affectedIds)
            if (previousHeads.isNotEmpty()) headBox.remove(previousHeads)
            if (heads.isNotEmpty()) headBox.put(heads.map(DetectedHead::toEntity))
            photo.processingStateRaw = PhotoProcessingState.Processed.name
            photo.analysisFailureKindRaw = null
            photo.analysisFailureMessage = null
            photoBox.put(photo)
            run.processedPhotos += 1
            run.currentPhotoIdentifier = null
            run.affectedCharacterIdentifiers = (
                run.affectedCharacterIds() + affectedIds
            ).sorted().joinToString("\n")
            runBox.put(run)
        }
    }

    override suspend fun checkpointFailure(
        runId: String,
        photoId: String,
        kind: AnalysisFailureKind,
        message: String,
    ) {
        store.runInTx {
            val run = requireRun(runId)
            val photo = requireClaimedPhoto(runId, photoId)
            photo.processingStateRaw = PhotoProcessingState.Failed.name
            photo.analysisFailureKindRaw = kind.name
            photo.analysisFailureMessage = message
            photoBox.put(photo)
            run.failedPhotos += 1
            run.currentPhotoIdentifier = null
            run.lastFailureKindRaw = kind.name
            run.lastError = message
            runBox.put(run)
        }
    }

    override suspend fun markRunRetrying(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
    ) {
        updateRunFailure(runId, AnalysisRunState.Retrying, kind, message, null)
    }

    override suspend fun completeRun(runId: String, finishedAtMillis: Long) {
        store.runInTx {
            val run = requireRun(runId)
            check(run.processedPhotos + run.failedPhotos == run.totalPhotos) {
                "Run completed before all photos were checkpointed"
            }
            run.stateRaw = AnalysisRunState.Completed.name
            run.currentPhotoIdentifier = null
            run.finishedAtMillis = finishedAtMillis
            runBox.put(run)
        }
    }

    override suspend fun failRun(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
        finishedAtMillis: Long,
    ) {
        updateRunFailure(runId, AnalysisRunState.Failed, kind, message, finishedAtMillis)
    }

    override suspend fun cancelRun(runId: String, finishedAtMillis: Long) {
        store.runInTx {
            val run = requireRun(runId)
            if (run.stateRaw !in TERMINAL_RUN_STATES) {
                run.stateRaw = AnalysisRunState.Cancelled.name
                run.currentPhotoIdentifier = null
                run.finishedAtMillis = finishedAtMillis
                runBox.put(run)
            }
        }
    }

    override suspend fun nearestCharacters(
        embedding: FloatArray,
        count: Int,
    ): List<CharacterCandidate> {
        require(embedding.size == EMBEDDING_DIMENSION)
        require(count > 0)
        val query = characterBox.query(
            CharacterEntity_.mergedEmbedding.nearestNeighbors(embedding, count),
        ).build()
        return try {
            query.find().mapNotNull { character ->
                character.mergedEmbedding?.let { merged ->
                    CharacterCandidate(character.id, merged.copyOf())
                }
            }
        } finally {
            query.close()
        }
    }

    override suspend fun headsForCharacter(characterId: Long): List<DetectedHead> =
        headBox.find(DetectedHeadEntity_.characterId.equal(characterId)).map(DetectedHeadEntity::toDomain)

    override suspend fun updateCharacterAggregate(
        characterId: Long,
        aggregate: CharacterAggregate?,
    ) {
        store.runInTx {
            val character = characterBox.get(characterId) ?: return@runInTx
            if (aggregate == null) {
                character.clearAggregate()
            } else {
                require(aggregate.mergedEmbedding.size == EMBEDDING_DIMENSION)
                character.mergedEmbedding = aggregate.mergedEmbedding.copyOf()
                character.representativeAssetIdentifier = aggregate.representativePhotoId
                character.representativeHeadUuid = aggregate.representativeHeadId
            }
            characterBox.put(character)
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
            photo.toEntity(existing)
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

    private fun createRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRunEntity {
        val candidates = photoBox.all.filter { it.isAnalysisCandidate(revision) }
        val run = AnalysisRunEntity(
            runIdentifier = runId,
            revision = revision,
            stateRaw = if (candidates.isEmpty()) {
                AnalysisRunState.Completed.name
            } else {
                AnalysisRunState.Queued.name
            },
            createdAtMillis = createdAtMillis,
            finishedAtMillis = createdAtMillis.takeIf { candidates.isEmpty() },
            totalPhotos = candidates.size,
        )
        runBox.put(run)
        candidates.forEach { photo ->
            photo.analysisRunIdentifier = runId
            if (photo.processingStateRaw != PhotoProcessingState.Processing.name) {
                photo.processingStateRaw = PhotoProcessingState.Pending.name
            }
        }
        if (candidates.isNotEmpty()) photoBox.put(candidates)
        return run
    }

    private fun updateRunFailure(
        runId: String,
        state: AnalysisRunState,
        kind: AnalysisFailureKind,
        message: String,
        finishedAtMillis: Long?,
    ) {
        store.runInTx {
            val run = requireRun(runId)
            run.stateRaw = state.name
            run.lastFailureKindRaw = kind.name
            run.lastError = message
            run.finishedAtMillis = finishedAtMillis
            if (state == AnalysisRunState.Failed) run.currentPhotoIdentifier = null
            runBox.put(run)
        }
    }

    private fun clearCharacterAggregates(characterIds: Set<Long>) {
        val characters = characterIds.mapNotNull(characterBox::get)
        characters.forEach(CharacterEntity::clearAggregate)
        if (characters.isNotEmpty()) characterBox.put(characters)
    }

    private fun requireRun(runId: String): AnalysisRunEntity = requireNotNull(
        runBox.findUnique(AnalysisRunEntity_.runIdentifier.equal(runId)),
    ) { "Unknown analysis run: $runId" }

    private fun requireClaimedPhoto(runId: String, photoId: String): PhotoAssetEntity {
        val photo = requireNotNull(
            photoBox.findUnique(PhotoAssetEntity_.assetIdentifier.equal(photoId)),
        ) { "Unknown photo: $photoId" }
        check(photo.analysisRunIdentifier == runId) { "Photo belongs to a different analysis run" }
        check(photo.processingStateRaw == PhotoProcessingState.Processing.name) {
            "Photo is not claimed for processing"
        }
        return photo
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

private fun PhotoAsset.toEntity(existing: PhotoAssetEntity?): PhotoAssetEntity = PhotoAssetEntity(
    objectBoxId = existing?.objectBoxId ?: 0,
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
    lastAnalysisRevision = existing?.lastAnalysisRevision,
    lastAnalysisSourceModifiedMillis = existing?.lastAnalysisSourceModifiedMillis,
    analysisRunIdentifier = existing?.analysisRunIdentifier,
    analysisFailureKindRaw = existing?.analysisFailureKindRaw,
    analysisFailureMessage = existing?.analysisFailureMessage,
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

private fun AnalysisRunEntity.toDomain(): AnalysisRun = AnalysisRun(
    id = runIdentifier,
    revision = revision,
    state = AnalysisRunState.valueOf(stateRaw),
    createdAtMillis = createdAtMillis,
    startedAtMillis = startedAtMillis,
    finishedAtMillis = finishedAtMillis,
    totalPhotos = totalPhotos,
    succeededPhotos = processedPhotos,
    failedPhotos = failedPhotos,
    currentPhotoId = currentPhotoIdentifier,
    lastFailureKind = lastFailureKindRaw?.let(AnalysisFailureKind::valueOf),
    lastError = lastError,
    affectedCharacterIds = affectedCharacterIds(),
)

private fun AnalysisRunEntity.affectedCharacterIds(): Set<Long> = affectedCharacterIdentifiers
    ?.lineSequence()
    ?.filter(String::isNotEmpty)
    ?.map(String::toLong)
    ?.toSet()
    .orEmpty()

private fun CharacterEntity.clearAggregate() {
    mergedEmbedding = null
    representativeAssetIdentifier = ""
    representativeHeadUuid = ""
}

private fun PhotoAssetEntity.isAnalysisCandidate(revision: String): Boolean {
    if (availabilityRaw != PhotoAvailability.Available.name) return false
    return processingStateRaw == PhotoProcessingState.Pending.name ||
        processingStateRaw == PhotoProcessingState.Processing.name ||
        lastAnalysisRevision != revision ||
        lastAnalysisSourceModifiedMillis != dateModifiedMillis ||
        (processingStateRaw == PhotoProcessingState.Failed.name &&
            analysisFailureKindRaw == AnalysisFailureKind.SourceAccess.name)
}

private fun <T> Box<T>.findUnique(condition: io.objectbox.query.QueryCondition<T>): T? =
    query(condition).build().findUniqueAndClose()

private fun <T> Query<T>.findFirstAndClose(): T? = try {
    findFirst()
} finally {
    close()
}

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

private val CLAIMABLE_RUN_STATES = setOf(
    AnalysisRunState.Queued.name,
    AnalysisRunState.Running.name,
    AnalysisRunState.Retrying.name,
)

private val TERMINAL_RUN_STATES = setOf(
    AnalysisRunState.Completed.name,
    AnalysisRunState.Failed.name,
    AnalysisRunState.Cancelled.name,
)
