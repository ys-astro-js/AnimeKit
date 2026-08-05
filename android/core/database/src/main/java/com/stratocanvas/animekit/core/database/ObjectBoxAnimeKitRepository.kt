package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.AnalysisCandidate
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AnimeKitDataRepository
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterCandidate
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoUnavailableDuringAnalysisException
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import io.objectbox.Box
import io.objectbox.BoxStore
import io.objectbox.query.Query
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.Collator
import java.text.Normalizer
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map

internal class ObjectBoxAnimeKitRepository(
    private val store: BoxStore,
) : AnimeKitDataRepository {
    private val photoBox: Box<PhotoAssetEntity> = store.boxFor(PhotoAssetEntity::class.java)
    private val headBox: Box<DetectedHeadEntity> = store.boxFor(DetectedHeadEntity::class.java)
    private val characterBox: Box<CharacterEntity> = store.boxFor(CharacterEntity::class.java)
    private val cursorBox: Box<SyncCursorEntity> = store.boxFor(SyncCursorEntity::class.java)
    private val runBox: Box<AnalysisRunEntity> = store.boxFor(AnalysisRunEntity::class.java)
    private val duplicateHashBox: Box<DuplicateHashEntity> = store.boxFor(DuplicateHashEntity::class.java)
    private val duplicateGroupBox: Box<DuplicateGroupEntity> =
        store.boxFor(DuplicateGroupEntity::class.java)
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

    override val albumsOverview: Flow<AlbumsOverview> = callbackFlow {
        fun notifyChanged() {
            val result = trySend(Unit)
            check(result.isSuccess || result.isClosed) {
                "Albums overview flow rejected the latest change"
            }
        }

        val subscriptions = listOf(
            characterBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            headBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            photoBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            duplicateGroupBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
        )
        notifyChanged()
        awaitClose { subscriptions.forEach { subscription -> subscription.cancel() } }
    }
        .buffer(Channel.CONFLATED)
        .map { readAlbumsOverview() }
        .flowOn(Dispatchers.IO)
        .distinctUntilChanged()

    override val unresolvedGroups: Flow<List<UnresolvedGroupSummary>> = callbackFlow {
        fun notifyChanged() {
            val result = trySend(Unit)
            check(result.isSuccess || result.isClosed) {
                "Unresolved groups flow rejected the latest change"
            }
        }

        val subscriptions = listOf(
            headBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            photoBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
        )
        notifyChanged()
        awaitClose { subscriptions.forEach { subscription -> subscription.cancel() } }
    }
        .buffer(Channel.CONFLATED)
        .map { readUnresolvedGroups() }
        .flowOn(Dispatchers.IO)
        .distinctUntilChanged()

    override val duplicateGroups: Flow<List<DuplicateGroupSummary>> = callbackFlow {
        fun notifyChanged() {
            val result = trySend(Unit)
            check(result.isSuccess || result.isClosed) {
                "Duplicate groups flow rejected the latest change"
            }
        }

        val subscriptions = listOf(
            duplicateGroupBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            photoBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
        )
        notifyChanged()
        awaitClose { subscriptions.forEach { subscription -> subscription.cancel() } }
    }
        .buffer(Channel.CONFLATED)
        .map { readDuplicateGroups() }
        .flowOn(Dispatchers.IO)
        .distinctUntilChanged()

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

    override suspend fun requestAnalysisRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun = store.callInTx {
        val activeRun = runBox.all
            .maxByOrNull(AnalysisRunEntity::objectBoxId)
            ?.takeIf { it.stateRaw in CLAIMABLE_RUN_STATES }
        if (activeRun == null) {
            return@callInTx createRun(runId, revision, createdAtMillis).toDomain()
        }

        val charactersRequiringRepair = charactersRequiringAggregateRefresh()
        if (activeRun.stateRaw == AnalysisRunState.Running.name &&
            charactersRequiringRepair.isNotEmpty()
        ) {
            return@callInTx createRun(
                runId = runId,
                revision = revision,
                createdAtMillis = createdAtMillis,
                excludedRunId = activeRun.runIdentifier,
            ).toDomain()
        }

        val candidates = photoBox.all.filter { photo ->
            photo.analysisRunIdentifier != activeRun.runIdentifier &&
                photo.isAnalysisCandidate(
                    revision = activeRun.revision,
                    hasDuplicateFingerprint = duplicateHashBox.hasValidFingerprint(photo.assetIdentifier),
                )
        }
        candidates.forEach { photo ->
            photo.analysisRunIdentifier = activeRun.runIdentifier
            photo.processingStateRaw = PhotoProcessingState.Pending.name
        }
        if (candidates.isNotEmpty()) {
            photoBox.put(candidates)
            activeRun.totalPhotos += candidates.size
        }
        activeRun.affectedCharacterIdentifiers = (
            activeRun.affectedCharacterIds() + charactersRequiringRepair
        ).sorted().joinToString("\n")
        runBox.put(activeRun)
        activeRun.toDomain()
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
        duplicateFingerprint: DuplicateFingerprint,
        duplicateHashQuality: Int,
    ) {
        require(heads.all { it.photoId == photoId }) { "Analysis contains a different photo ID" }
        require(heads.all { it.embedding.size == EMBEDDING_DIMENSION }) {
            "Every embedding must contain $EMBEDDING_DIMENSION values"
        }
        require(duplicateHashQuality in 0..100) { "PDQ quality must be between 0 and 100" }
        store.runInTx {
            val run = requireRun(runId)
            val photo = requireClaimedPhoto(runId, photoId)
            if (photo.availabilityRaw != PhotoAvailability.Available.name) {
                throw PhotoUnavailableDuringAnalysisException(photoId)
            }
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
            val duplicateHash = duplicateHashBox.findUnique(
                DuplicateHashEntity_.assetIdentifier.equal(photoId),
            ) ?: DuplicateHashEntity(assetIdentifier = photoId)
            duplicateHash.pdqHash = duplicateFingerprint.toByteArray()
            duplicateHash.quality = duplicateHashQuality
            duplicateHashBox.put(duplicateHash)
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

    override suspend fun characterIdMatchingLabel(label: String): Long? {
        val normalizedName = label.trim().normalizedCharacterName()
        if (normalizedName.isEmpty()) return null
        return characterBox.findUnique(
            CharacterEntity_.normalizedName.equal(normalizedName),
        )?.id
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

    override suspend fun availableDuplicatePhotoHashes(): List<DuplicatePhotoHash> =
        store.callInReadTx {
            photoBox.all
                .asSequence()
                .filter { photo ->
                    photo.availabilityRaw == PhotoAvailability.Available.name &&
                        photo.processingStateRaw == PhotoProcessingState.Processed.name
                }
                .mapNotNull { photo ->
                    val hash = duplicateHashBox.findUnique(
                        DuplicateHashEntity_.assetIdentifier.equal(photo.assetIdentifier),
                    ) ?: return@mapNotNull null
                    val fingerprint = hash.fingerprintOrNull() ?: return@mapNotNull null
                    DuplicatePhotoHash(
                        photo = photo.toDomain(),
                        fingerprint = fingerprint,
                        quality = hash.quality,
                    )
                }
                .sortedBy { record -> record.photo.id }
                .toList()
        }

    override suspend fun replaceDuplicateGroups(groups: List<DuplicateGroupReplacement>) {
        val duplicateGroupIds = groups.map(DuplicateGroupReplacement::id)
        require(duplicateGroupIds.distinct().size == duplicateGroupIds.size) {
            "Duplicate group IDs must be unique"
        }
        val memberships = groups.flatMap { group ->
            group.photoIds.map { photoId -> group.id to photoId }
        }
        require(memberships.distinct().size == memberships.size) {
            "Duplicate group memberships must be unique"
        }
        store.runInTx {
            val eligiblePhotoIds = photoBox.all
                .asSequence()
                .filter { photo ->
                    photo.availabilityRaw == PhotoAvailability.Available.name &&
                        photo.processingStateRaw == PhotoProcessingState.Processed.name &&
                        duplicateHashBox.hasValidFingerprint(photo.assetIdentifier)
                }
                .mapTo(mutableSetOf(), PhotoAssetEntity::assetIdentifier)
            require(memberships.all { (_, photoId) -> photoId in eligiblePhotoIds }) {
                "Duplicate groups contain a photo without current analysis and hash"
            }
            duplicateGroupBox.removeAll()
            val replacements = groups.flatMap { group ->
                group.photoIds.map { photoId ->
                    DuplicateGroupEntity(
                        membershipIdentifier = "${group.id}\n$photoId",
                        groupIdentifier = group.id,
                        assetIdentifier = photoId,
                        isRecommendedKeeper = photoId == group.recommendedKeeperId,
                    )
                }
            }
            if (replacements.isNotEmpty()) duplicateGroupBox.put(replacements)
        }
    }

    override suspend fun unresolvedHeads(): List<DetectedHead> = headBox.all
        .asSequence()
        .filter { head -> head.characterId == 0L }
        .map(DetectedHeadEntity::toDomain)
        .toList()

    override suspend fun replaceUnresolvedGroups(assignments: Map<String, String>) {
        require(assignments.values.none(String::isBlank)) { "Unresolved group IDs must not be blank" }
        store.runInTx {
            val unresolved = headBox.all.filter { head -> head.characterId == 0L }
            val unresolvedIds = unresolved.mapTo(mutableSetOf(), DetectedHeadEntity::uuid)
            require(assignments.keys.all(unresolvedIds::contains)) {
                "Unresolved group assignment contains an unknown or assigned head"
            }
            unresolved.forEach { head -> head.unresolvedGroupUuid = assignments[head.uuid] }
            if (unresolved.isNotEmpty()) headBox.put(unresolved)
        }
    }

    override suspend fun assignUnresolvedGroup(
        groupId: String,
        characterId: Long,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        updatedAtMillis: Long,
    ) {
        require(aggregate.mergedEmbedding.size == EMBEDDING_DIMENSION)
        store.runInTx {
            val character = requireNotNull(characterBox.get(characterId)) {
                "Unknown character: $characterId"
            }
            val groupHeads = requireUnresolvedGroupHeads(groupId, expectedHeadIds)
            val validRepresentativeIds = headBox.find(
                DetectedHeadEntity_.characterId.equal(characterId),
            ).mapTo(mutableSetOf(), DetectedHeadEntity::uuid) + expectedHeadIds
            require(aggregate.representativeHeadId in validRepresentativeIds) {
                "Representative head does not belong to the updated character"
            }
            groupHeads.forEach { head ->
                head.characterId = characterId
                head.unresolvedGroupUuid = null
            }
            headBox.put(groupHeads)
            character.applyAggregate(aggregate)
            character.updatedAtMillis = updatedAtMillis
            characterBox.put(character)
        }
    }

    override suspend fun createCharacterFromUnresolvedGroup(
        groupId: String,
        label: String,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): Long {
        val trimmedLabel = label.trim()
        require(trimmedLabel.isNotEmpty()) { "Character label must not be empty" }
        require(aggregate.mergedEmbedding.size == EMBEDDING_DIMENSION)
        return store.callInTx {
            val groupHeads = requireUnresolvedGroupHeads(groupId, expectedHeadIds)
            require(aggregate.representativeHeadId in expectedHeadIds) {
                "Representative head does not belong to the unresolved group"
            }
            val normalizedName = trimmedLabel.normalizedCharacterName()
            require(
                characterBox.findUnique(CharacterEntity_.normalizedName.equal(normalizedName)) == null,
            ) { "A character with the same label already exists" }
            val character = CharacterEntity(
                label = trimmedLabel,
                normalizedName = normalizedName,
                createdAtMillis = createdAtMillis,
                updatedAtMillis = createdAtMillis,
            ).also { it.applyAggregate(aggregate) }
            val characterId = characterBox.put(character)
            groupHeads.forEach { head ->
                head.characterId = characterId
                head.unresolvedGroupUuid = null
            }
            headBox.put(groupHeads)
            characterId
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
            removeMissingPhotoRelationships(
                updates.filterValues { availability -> availability == PhotoAvailability.Missing }.keys,
            )
        }
    }

    internal fun headsForPhoto(photoId: String): List<DetectedHead> = headBox.find(
        DetectedHeadEntity_.assetIdentifier.equal(photoId),
    ).map(DetectedHeadEntity::toDomain)

    private fun readAlbumsOverview(): AlbumsOverview = store.callInReadTx {
        val photos = photoQuery.find()
            .filter { photo -> photo.availabilityRaw == PhotoAvailability.Available.name }
            .map(PhotoAssetEntity::toDomain)
        val photosById = photos.associateBy(PhotoAsset::id)
        val heads = headBox.all.filter { head -> head.assetIdentifier in photosById }
        val headsByCharacter = heads
            .asSequence()
            .filter { head -> head.characterId != 0L }
            .groupBy(DetectedHeadEntity::characterId)
        val headsById = heads.associateBy(DetectedHeadEntity::uuid)
        val collator = Collator.getInstance(Locale.getDefault())
        val characters = characterBox.all
            .sortedWith { left, right ->
                collator.compare(left.label, right.label).takeUnless { result -> result == 0 }
                    ?: left.id.compareTo(right.id)
            }
            .map { character ->
                val characterPhotos = headsByCharacter[character.id]
                    .orEmpty()
                    .asSequence()
                    .map(DetectedHeadEntity::assetIdentifier)
                    .distinct()
                    .mapNotNull(photosById::get)
                    .toList()
                val characterHeads = headsByCharacter[character.id]
                    .orEmpty()
                    .mapNotNull { head ->
                        photosById[head.assetIdentifier]?.let { photo ->
                            AlbumHeadSummary(
                                id = head.uuid,
                                photo = photo,
                                bounds = HeadBounds(head.left, head.top, head.right, head.bottom),
                            )
                        }
                    }
                val representativePhoto = photosById[character.representativeAssetIdentifier]
                    ?.takeIf { photo -> photo.availability == PhotoAvailability.Available }
                val representativeHead = headsById[character.representativeHeadUuid]
                    ?.takeIf { head ->
                        head.assetIdentifier == character.representativeAssetIdentifier
                    }
                CharacterAlbumSummary(
                    id = character.id,
                    name = character.label,
                    photos = characterPhotos,
                    representativePhoto = representativePhoto,
                    representativeHeadBounds = representativeHead?.let { head ->
                        HeadBounds(head.left, head.top, head.right, head.bottom)
                    },
                    heads = characterHeads,
                )
            }

        AlbumsOverview(
            characters = characters,
            unresolvedGroupCount = heads
                .asSequence()
                .mapNotNull(DetectedHeadEntity::unresolvedGroupUuid)
                .filter(String::isNotBlank)
                .distinct()
                .count(),
            duplicateGroupCount = duplicateGroupBox.all
                .asSequence()
                .filter { membership ->
                    membership.groupIdentifier.isNotBlank() &&
                        membership.assetIdentifier in photosById
                }
                .groupBy(DuplicateGroupEntity::groupIdentifier)
                .count { (_, memberships) ->
                    memberships.distinctBy(DuplicateGroupEntity::assetIdentifier).size >= 2
                },
        )
    }

    private fun readUnresolvedGroups(): List<UnresolvedGroupSummary> = store.callInReadTx {
        val photosById = photoBox.all
            .filter { photo -> photo.availabilityRaw == PhotoAvailability.Available.name }
            .associateBy(PhotoAssetEntity::assetIdentifier)
        headBox.all
            .asSequence()
            .filter { head -> head.characterId == 0L && !head.unresolvedGroupUuid.isNullOrBlank() }
            .groupBy { head -> requireNotNull(head.unresolvedGroupUuid) }
            .toSortedMap()
            .mapNotNull { (groupId, heads) ->
                val members = heads
                    .sortedBy(DetectedHeadEntity::uuid)
                    .mapNotNull { head ->
                        photosById[head.assetIdentifier]?.let { photo ->
                            AlbumHeadSummary(
                                id = head.uuid,
                                photo = photo.toDomain(),
                                bounds = HeadBounds(head.left, head.top, head.right, head.bottom),
                            )
                        }
                    }
                if (members.isEmpty()) {
                    null
                } else {
                    UnresolvedGroupSummary(
                        id = groupId,
                        representative = members.firstOrNull { it.id == groupId } ?: members.first(),
                        members = members,
                    )
                }
            }
    }

    private fun readDuplicateGroups(): List<DuplicateGroupSummary> = store.callInReadTx {
        val photosById = photoBox.all
            .filter { photo -> photo.availabilityRaw == PhotoAvailability.Available.name }
            .associateBy(PhotoAssetEntity::assetIdentifier)
        duplicateGroupBox.all
            .asSequence()
            .filter { membership -> membership.groupIdentifier.isNotBlank() }
            .groupBy(DuplicateGroupEntity::groupIdentifier)
            .toSortedMap()
            .mapNotNull { (groupId, memberships) ->
                val photos = memberships
                    .sortedWith(
                        compareByDescending<DuplicateGroupEntity> { it.isRecommendedKeeper }
                            .thenBy(DuplicateGroupEntity::assetIdentifier),
                    )
                    .mapNotNull { membership -> photosById[membership.assetIdentifier]?.toDomain() }
                    .distinctBy(PhotoAsset::id)
                if (photos.size < 2) {
                    null
                } else {
                    val keeperId = memberships.firstOrNull { it.isRecommendedKeeper }?.assetIdentifier
                    DuplicateGroupSummary(
                        id = groupId,
                        photos = photos,
                        recommendedKeeper = keeperId?.let(photosById::get)?.toDomain(),
                    )
                }
            }
    }

    private fun removeMissingPhotoRelationships(photoIds: Set<String>) {
        if (photoIds.isEmpty()) return
        val removedHeads = photoIds.flatMap { photoId ->
            headBox.find(DetectedHeadEntity_.assetIdentifier.equal(photoId))
        }
        val affectedCharacterIds = removedHeads.mapNotNullTo(mutableSetOf()) { head ->
            head.characterId.takeUnless { characterId -> characterId == 0L }
        }
        if (removedHeads.isNotEmpty()) headBox.remove(removedHeads)
        photoIds.forEach { photoId ->
            val hashes = duplicateHashBox.find(DuplicateHashEntity_.assetIdentifier.equal(photoId))
            if (hashes.isNotEmpty()) duplicateHashBox.remove(hashes)
            val memberships = duplicateGroupBox.find(
                DuplicateGroupEntity_.assetIdentifier.equal(photoId),
            )
            if (memberships.isNotEmpty()) duplicateGroupBox.remove(memberships)
        }
        affectedCharacterIds.forEach { characterId ->
            val character = characterBox.get(characterId) ?: return@forEach
            if (headBox.find(DetectedHeadEntity_.characterId.equal(characterId)).isEmpty()) {
                characterBox.remove(character)
            } else {
                character.clearAggregate()
                characterBox.put(character)
            }
        }
    }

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
        excludedRunId: String? = null,
    ): AnalysisRunEntity {
        val candidates = photoBox.all.filter { photo ->
            (excludedRunId == null || photo.analysisRunIdentifier != excludedRunId) &&
                photo.isAnalysisCandidate(
                revision = revision,
                hasDuplicateFingerprint = duplicateHashBox.hasValidFingerprint(photo.assetIdentifier),
            )
        }
        val charactersRequiringAggregateRefresh = charactersRequiringAggregateRefresh()
        val hasWork = candidates.isNotEmpty() || charactersRequiringAggregateRefresh.isNotEmpty()
        val run = AnalysisRunEntity(
            runIdentifier = runId,
            revision = revision,
            stateRaw = if (hasWork) {
                AnalysisRunState.Queued.name
            } else {
                AnalysisRunState.Completed.name
            },
            createdAtMillis = createdAtMillis,
            finishedAtMillis = createdAtMillis.takeUnless { hasWork },
            totalPhotos = candidates.size,
            affectedCharacterIdentifiers = charactersRequiringAggregateRefresh.joinToString("\n"),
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

    private fun charactersRequiringAggregateRefresh(): List<Long> = characterBox.all
        .asSequence()
        .filter { character ->
            character.mergedEmbedding == null &&
                headBox.find(DetectedHeadEntity_.characterId.equal(character.id)).isNotEmpty()
        }
        .map(CharacterEntity::id)
        .sorted()
        .toList()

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

    private fun requireUnresolvedGroupHeads(
        groupId: String,
        expectedHeadIds: Set<String>,
    ): List<DetectedHeadEntity> {
        require(groupId.isNotBlank()) { "Unresolved group ID must not be blank" }
        require(expectedHeadIds.isNotEmpty()) { "Unresolved group must contain heads" }
        val heads = headBox.all.filter { head ->
            head.characterId == 0L && head.unresolvedGroupUuid == groupId
        }
        require(heads.mapTo(mutableSetOf(), DetectedHeadEntity::uuid) == expectedHeadIds) {
            "Unresolved group changed before assignment"
        }
        return heads
    }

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
    analysisRunId = analysisRunIdentifier,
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
    analysisRunIdentifier = analysisRunId ?: existing?.analysisRunIdentifier,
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
    unresolvedGroupUuid = unresolvedGroupId,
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
    unresolvedGroupId = unresolvedGroupUuid,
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

private fun CharacterEntity.applyAggregate(aggregate: CharacterAggregate) {
    mergedEmbedding = aggregate.mergedEmbedding.copyOf()
    representativeAssetIdentifier = aggregate.representativePhotoId
    representativeHeadUuid = aggregate.representativeHeadId
}

private fun String.normalizedCharacterName(): String = Normalizer
    .normalize(this, Normalizer.Form.NFD)
    .replace(COMBINING_MARKS, "")
    .lowercase(Locale.ROOT)

private fun PhotoAssetEntity.isAnalysisCandidate(
    revision: String,
    hasDuplicateFingerprint: Boolean,
): Boolean {
    if (availabilityRaw != PhotoAvailability.Available.name) return false
    return processingStateRaw == PhotoProcessingState.Pending.name ||
        processingStateRaw == PhotoProcessingState.Processing.name ||
        lastAnalysisRevision != revision ||
        lastAnalysisSourceModifiedMillis != dateModifiedMillis ||
        (processingStateRaw == PhotoProcessingState.Processed.name && !hasDuplicateFingerprint) ||
        (processingStateRaw == PhotoProcessingState.Failed.name &&
            analysisFailureKindRaw == AnalysisFailureKind.SourceAccess.name)
}

private fun Box<DuplicateHashEntity>.hasValidFingerprint(photoId: String): Boolean = findUnique(
    DuplicateHashEntity_.assetIdentifier.equal(photoId),
)?.fingerprintOrNull() != null

private fun DuplicateFingerprint.toByteArray(): ByteArray = ByteBuffer
    .allocate(PDQ_FINGERPRINT_BYTES)
    .order(ByteOrder.BIG_ENDIAN)
    .apply { words.forEach(::putLong) }
    .array()

private fun DuplicateHashEntity.fingerprintOrNull(): DuplicateFingerprint? {
    val bytes = pdqHash ?: return null
    if (bytes.size != PDQ_FINGERPRINT_BYTES || quality !in 0..100) return null
    val words = LongArray(PDQ_FINGERPRINT_WORDS)
    ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN).asLongBuffer().get(words)
    return DuplicateFingerprint.fromWords(words)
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

private val COMBINING_MARKS = "\\p{M}+".toRegex()
private const val PDQ_FINGERPRINT_WORDS = 4
private const val PDQ_FINGERPRINT_BYTES = PDQ_FINGERPRINT_WORDS * Long.SIZE_BYTES
