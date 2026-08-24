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
import com.stratocanvas.animekit.core.domain.CharacterAggregateUpdate
import com.stratocanvas.animekit.core.domain.CharacterCandidate
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterNameConflictException
import com.stratocanvas.animekit.core.domain.CharacterDataArchiveException
import com.stratocanvas.animekit.core.domain.CharacterDataImportMode
import com.stratocanvas.animekit.core.domain.CharacterOrganizationRecord
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.PortableCharacter
import com.stratocanvas.animekit.core.domain.normalizedCharacterName
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicateHashRecord
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoUnavailableDuringAnalysisException
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.PhotoViewerAnnotationHead
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerMode
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerSnapshot
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.core.domain.photoFormatLabel
import com.stratocanvas.animekit.core.domain.resolveDuplicateGroup
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.domain.UnresolvedGroupReplacement
import io.objectbox.Box
import io.objectbox.BoxStore
import io.objectbox.query.Query
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.Collator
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
    private val duplicateScanStateBox: Box<DuplicateScanStateEntity> =
        store.boxFor(DuplicateScanStateEntity::class.java)
    private val unresolvedGroupBox: Box<UnresolvedGroupEntity> =
        store.boxFor(UnresolvedGroupEntity::class.java)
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
            unresolvedGroupBox.query().build().subscribe().onlyChanges().observer {
                notifyChanged()
            },
            characterBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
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

    override val scanState: Flow<DuplicateScanState> = callbackFlow {
        val subscription = duplicateScanStateBox.query().build().subscribe().observer { entities ->
            val sendResult = trySend(entities.firstOrNull())
            check(sendResult.isSuccess || sendResult.isClosed) {
                "Duplicate scan state flow rejected the latest query result"
            }
            Unit
        }
        awaitClose(subscription::cancel)
    }
        .buffer(Channel.CONFLATED)
        .map { entity -> entity.toScanState() }
        .flowOn(Dispatchers.IO)
        .distinctUntilChanged()

    override fun observe(source: PhotoViewerSourceKey): Flow<PhotoViewerSnapshot> = callbackFlow {
        fun notifyChanged() {
            val result = trySend(Unit)
            check(result.isSuccess || result.isClosed) {
                "Photo viewer flow rejected the latest change"
            }
        }

        val subscriptions = listOf(
            photoBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            headBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            characterBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            unresolvedGroupBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            runBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
            duplicateGroupBox.query().build().subscribe().onlyChanges().observer { notifyChanged() },
        )
        notifyChanged()
        awaitClose { subscriptions.forEach { subscription -> subscription.cancel() } }
    }
        .buffer(Channel.CONFLATED)
        .map { readPhotoViewerSnapshot(source) }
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
            removeDuplicateGroupsContaining(setOf(photoId))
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
                photo.isAnalysisCandidate(revision = activeRun.revision)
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

    override suspend fun requestReanalysisRun(
        photoId: String,
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): ReanalysisRequestResult = store.callInTx {
        val activeRun = runBox.all
            .maxByOrNull(AnalysisRunEntity::objectBoxId)
            ?.takeIf { it.stateRaw in CLAIMABLE_RUN_STATES }
        if (activeRun != null) {
            return@callInTx ReanalysisRequestResult.AnalysisAlreadyActive
        }
        val photo = photoBox.findUnique(PhotoAssetEntity_.assetIdentifier.equal(photoId))
            ?: return@callInTx ReanalysisRequestResult.PhotoMissing
        if (photo.availabilityRaw != PhotoAvailability.Available.name) {
            return@callInTx ReanalysisRequestResult.PhotoUnavailable
        }
        photo.analysisRunIdentifier = runId
        photo.processingStateRaw = PhotoProcessingState.Pending.name
        photoBox.put(photo)
        val run = AnalysisRunEntity(
            runIdentifier = runId,
            revision = revision,
            stateRaw = AnalysisRunState.Queued.name,
            createdAtMillis = createdAtMillis,
            totalPhotos = 1,
        )
        runBox.put(run)
        ReanalysisRequestResult.Enqueued(run.toDomain())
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
            if (photo.availabilityRaw != PhotoAvailability.Available.name) {
                throw PhotoUnavailableDuringAnalysisException(photoId)
            }
            heads.mapNotNull(DetectedHead::characterId).forEach { characterId ->
                require(characterBox.contains(characterId)) { "Unknown character: $characterId" }
            }
            removeDuplicateGroupsContaining(setOf(photoId))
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

    override suspend fun duplicateScanCandidates(): List<PhotoAsset> = store.callInReadTx {
        photoBox.all
            .asSequence()
            .filter { photo -> photo.availabilityRaw == PhotoAvailability.Available.name }
            .map(PhotoAssetEntity::toDomain)
            .distinctBy(PhotoAsset::id)
            .sortedBy(PhotoAsset::id)
            .toList()
    }

    override suspend fun validStoredHashes(photoIds: List<String>): List<DuplicatePhotoHash> =
        store.callInReadTx {
            val photosById = photoBox.all.associateBy(PhotoAssetEntity::assetIdentifier)
            photoIds.distinct().sorted().mapNotNull { photoId ->
                val photo = photosById[photoId] ?: return@mapNotNull null
                val hash = duplicateHashBox.findUnique(
                    DuplicateHashEntity_.assetIdentifier.equal(photoId),
                ) ?: return@mapNotNull null
                if (!hash.isValidFor(photo)) return@mapNotNull null
                val fingerprint = hash.fingerprintOrNull() ?: return@mapNotNull null
                DuplicatePhotoHash(
                    photo = photo.toDomain(),
                    fingerprint = fingerprint,
                    quality = hash.quality,
                )
            }
        }

    override suspend fun saveDuplicateHashes(records: List<DuplicateHashRecord>) {
        if (records.isEmpty()) return
        store.runInTx {
            records.forEach { record ->
                val entity = duplicateHashBox.findUnique(
                    DuplicateHashEntity_.assetIdentifier.equal(record.photoId),
                ) ?: DuplicateHashEntity(assetIdentifier = record.photoId)
                entity.pdqHash = record.fingerprint.toByteArray()
                entity.quality = record.quality
                entity.hashPipelineVersion = record.hashPipelineVersion
                entity.sourceModifiedMillis = record.sourceModifiedMillis
                duplicateHashBox.put(entity)
            }
        }
    }

    override suspend fun beginDuplicateScan(total: Int) {
        require(total >= 0)
        store.runInTx { writeScanState(DuplicateScanState.Scanning(0, total)) }
    }

    override suspend fun checkpointDuplicateScanProgress(completed: Int, total: Int) {
        require(completed in 0..total)
        store.runInTx { writeScanState(DuplicateScanState.Scanning(completed, total)) }
    }

    override suspend fun completeDuplicateScan() {
        store.runInTx { writeScanState(DuplicateScanState.Ready) }
    }

    override suspend fun failDuplicateScan() {
        store.runInTx { writeScanState(DuplicateScanState.Failed) }
    }

    override suspend fun cancelDuplicateScan() {
        store.runInTx {
            val current = duplicateScanStateBox.all.firstOrNull().toScanState()
            if (current is DuplicateScanState.Scanning) {
                val hasGroups = duplicateGroupBox.all.any { membership ->
                    membership.groupingVersion == DuplicateScanContract.PERSISTENCE_VERSION
                }
                writeScanState(if (hasGroups) DuplicateScanState.Ready else DuplicateScanState.Idle)
            }
        }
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
        val photoIds = memberships.map { it.second }
        require(photoIds.distinct().size == photoIds.size) {
            "A photo must belong to at most one duplicate group"
        }
        groups.forEach { group ->
            require(group.photoIds.size >= 2)
            require(group.photoIds.count { photoId -> photoId == group.recommendedKeeperId } == 1)
            require(group.groupingVersion == DuplicateScanContract.PERSISTENCE_VERSION)
        }
        store.runInTx {
            val eligiblePhotoIds = photoBox.all
                .asSequence()
                .filter { photo ->
                    photo.availabilityRaw == PhotoAvailability.Available.name &&
                        duplicateHashBox.hasValidFingerprint(photo)
                }
                .mapTo(mutableSetOf(), PhotoAssetEntity::assetIdentifier)
            require(memberships.all { (_, photoId) -> photoId in eligiblePhotoIds }) {
                "Duplicate groups contain a photo without a current hash"
            }
            duplicateGroupBox.removeAll()
            val replacements = groups.flatMap { group ->
                group.photoIds.mapIndexed { assetPosition, photoId ->
                    DuplicateGroupEntity(
                        membershipIdentifier = "${group.id}\n$photoId",
                        groupIdentifier = group.id,
                        assetIdentifier = photoId,
                        isRecommendedKeeper = photoId == group.recommendedKeeperId,
                        groupingVersion = group.groupingVersion,
                        minimumSimilarity = group.minimumSimilarity,
                        groupPosition = group.groupPosition,
                        assetPosition = assetPosition,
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
            unresolvedGroupBox.removeAll()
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

    override suspend fun organizationCharacters(): List<CharacterOrganizationRecord> =
        store.callInReadTx {
            characterBox.all.map { character ->
                CharacterOrganizationRecord(
                    id = character.id,
                    name = character.label,
                    mergedEmbedding = character.mergedEmbedding?.copyOf(),
                )
            }
        }

    override suspend fun exportPortableCharacters(): List<PortableCharacter> = store.callInReadTx {
        val collator = Collator.getInstance(Locale.getDefault())
        characterBox.all
            .sortedWith { left, right ->
                collator.compare(left.label, right.label).takeUnless { result -> result == 0 }
                    ?: left.id.compareTo(right.id)
            }
            .map { character ->
                val embedding = character.mergedEmbedding
                if (
                    embedding == null ||
                    embedding.size != EMBEDDING_DIMENSION ||
                    embedding.any { value -> !value.isFinite() }
                ) {
                    throw CharacterDataArchiveException.InvalidExportEmbedding(character.label)
                }
                PortableCharacter(character.label, embedding.toList())
            }
    }

    override suspend fun importPortableCharacters(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
        timestampMillis: Long,
    ) {
        store.runInTx {
            unresolvedGroupBox.removeAll()
            when (mode) {
                CharacterDataImportMode.Merge -> {
                    val existingKeys = characterBox.all.mapTo(mutableSetOf(), CharacterEntity::normalizedName)
                    characters.forEach { character ->
                        val key = character.name.normalizedCharacterName()
                        if (key in existingKeys) return@forEach
                        characterBox.put(importedCharacter(character, timestampMillis))
                        existingKeys += key
                    }
                }
                CharacterDataImportMode.Replace -> {
                    val assigned = headBox.all.filter { head -> head.characterId != 0L }
                    assigned.forEach { head ->
                        head.characterId = 0
                        head.unresolvedGroupUuid = null
                    }
                    if (assigned.isNotEmpty()) headBox.put(assigned)
                    characterBox.removeAll()
                    if (characters.isNotEmpty()) {
                        characterBox.put(characters.map { character ->
                            importedCharacter(character, timestampMillis)
                        })
                    }
                }
            }
        }
    }

    override suspend fun resetInternalLibrary(cursor: SyncCursor) {
        store.runInTx {
            photoBox.removeAll()
            headBox.removeAll()
            characterBox.removeAll()
            cursorBox.removeAll()
            runBox.removeAll()
            duplicateHashBox.removeAll()
            duplicateGroupBox.removeAll()
            duplicateScanStateBox.removeAll()
            unresolvedGroupBox.removeAll()
            cursorBox.put(cursor.toEntity())
        }
    }

    override suspend fun headsByIds(headIds: Set<String>): List<DetectedHead> {
        if (headIds.isEmpty()) return emptyList()
        return store.callInReadTx {
            headIds.mapNotNull { headId ->
                headBox.findUnique(DetectedHeadEntity_.uuid.equal(headId))?.toDomain()
            }
        }
    }

    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
        aggregateUpdates: List<CharacterAggregateUpdate>,
        updatedAtMillis: Long,
    ): CharacterMutationResult {
        if (expectedAssignments.isEmpty()) return CharacterMutationResult.Unchanged
        val affectedCharacterIds = expectedAssignments.values
            .mapNotNullTo(mutableSetOf(), CharacterHeadState::characterId)
            .apply { targetCharacterId?.let(::add) }
        require(aggregateUpdates.map(CharacterAggregateUpdate::characterId).toSet() == affectedCharacterIds) {
            "Aggregate updates must cover every affected character"
        }
        require(aggregateUpdates.map(CharacterAggregateUpdate::characterId).size == affectedCharacterIds.size) {
            "Aggregate updates must not contain duplicate characters"
        }
        return store.callInTx {
            if (targetCharacterId != null && !characterBox.contains(targetCharacterId)) {
                return@callInTx CharacterMutationResult.Stale
            }
            val selected = expectedAssignments.mapNotNull { (headId, expected) ->
                val head = headBox.findUnique(DetectedHeadEntity_.uuid.equal(headId))
                    ?: return@callInTx CharacterMutationResult.Stale
                if (head.state() != expected) return@callInTx CharacterMutationResult.Stale
                head
            }
            if (!aggregateUpdates.haveCurrentMembership()) {
                return@callInTx CharacterMutationResult.Stale
            }
            val isUnchanged = selected.all { head ->
                head.characterId.takeUnless { it == 0L } == targetCharacterId &&
                    (targetCharacterId != null || head.unresolvedGroupUuid == null)
            }
            if (isUnchanged) return@callInTx CharacterMutationResult.Unchanged

            selected.forEach { head ->
                head.characterId = targetCharacterId ?: 0
                head.unresolvedGroupUuid = null
            }
            headBox.put(selected)
            aggregateUpdates.applyToCurrentMembership(updatedAtMillis)
            CharacterMutationResult.Changed(expectedAssignments.keys)
        }
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
        sourceAggregateUpdates: List<CharacterAggregateUpdate>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): CharacterMutationResult {
        val trimmedName = name.trim()
        require(trimmedName.isNotEmpty()) { "Character name must not be empty" }
        require(aggregate.mergedEmbedding.size == EMBEDDING_DIMENSION)
        if (expectedAssignments.isEmpty()) return CharacterMutationResult.Unchanged
        val sourceCharacterIds = expectedAssignments.values
            .mapNotNullTo(mutableSetOf(), CharacterHeadState::characterId)
        require(
            sourceAggregateUpdates.map(CharacterAggregateUpdate::characterId).toSet() ==
                sourceCharacterIds,
        ) { "Aggregate updates must cover every source character" }
        require(
            sourceAggregateUpdates.map(CharacterAggregateUpdate::characterId).size ==
                sourceCharacterIds.size,
        ) { "Aggregate updates must not contain duplicate characters" }
        return store.callInTx {
            val selected = expectedAssignments.mapNotNull { (headId, expected) ->
                val head = headBox.findUnique(DetectedHeadEntity_.uuid.equal(headId))
                    ?: return@callInTx CharacterMutationResult.Stale
                if (head.state() != expected) return@callInTx CharacterMutationResult.Stale
                head
            }
            if (!sourceAggregateUpdates.haveCurrentMembership()) {
                return@callInTx CharacterMutationResult.Stale
            }
            val normalizedName = trimmedName.normalizedCharacterName()
            if (characterBox.findUnique(CharacterEntity_.normalizedName.equal(normalizedName)) != null) {
                throw CharacterNameConflictException(trimmedName)
            }
            require(aggregate.representativeHeadId in expectedAssignments) {
                "Representative head does not belong to the new character"
            }
            val character = CharacterEntity(
                label = trimmedName,
                normalizedName = normalizedName,
                createdAtMillis = createdAtMillis,
                updatedAtMillis = createdAtMillis,
            ).also { it.applyAggregate(aggregate) }
            val characterId = characterBox.put(character)
            selected.forEach { head ->
                head.characterId = characterId
                head.unresolvedGroupUuid = null
            }
            headBox.put(selected)
            sourceAggregateUpdates.applyToCurrentMembership(createdAtMillis)
            CharacterMutationResult.Changed(expectedAssignments.keys, characterId)
        }
    }

    override suspend fun renameCharacter(
        characterId: Long,
        name: String,
        updatedAtMillis: Long,
    ): CharacterMutationResult {
        val trimmedName = name.trim()
        require(trimmedName.isNotEmpty()) { "Character name must not be empty" }
        return store.callInTx {
            val character = characterBox.get(characterId)
                ?: return@callInTx CharacterMutationResult.Stale
            if (character.label == trimmedName) return@callInTx CharacterMutationResult.Unchanged
            val normalizedName = trimmedName.normalizedCharacterName()
            val duplicate = characterBox.findUnique(
                CharacterEntity_.normalizedName.equal(normalizedName),
            )
            if (duplicate != null && duplicate.id != characterId) {
                throw CharacterNameConflictException(trimmedName)
            }
            character.label = trimmedName
            character.normalizedName = normalizedName
            character.updatedAtMillis = updatedAtMillis
            characterBox.put(character)
            CharacterMutationResult.Changed(characterId = characterId)
        }
    }

    override suspend fun deleteCharacter(characterId: Long): CharacterMutationResult =
        store.callInTx {
            val character = characterBox.get(characterId)
                ?: return@callInTx CharacterMutationResult.Stale
            val members = headBox.find(DetectedHeadEntity_.characterId.equal(characterId))
            members.forEach { head ->
                head.characterId = 0
                head.unresolvedGroupUuid = null
            }
            if (members.isNotEmpty()) headBox.put(members)
            characterBox.remove(character)
            CharacterMutationResult.Changed(members.mapTo(mutableSetOf(), DetectedHeadEntity::uuid))
        }

    override suspend fun replaceManualUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
        replacements: List<UnresolvedGroupReplacement>,
    ): CharacterMutationResult {
        if (expectedMembershipByGroup.isEmpty()) return CharacterMutationResult.Unchanged
        require(replacements.all(UnresolvedGroupReplacement::isManual)) {
            "Manual group mutation contains an automatic group"
        }
        val expectedHeadIds = expectedMembershipByGroup.values.flatten().toSet()
        require(replacements.flatMap(UnresolvedGroupReplacement::headIds).toSet() == expectedHeadIds) {
            "Manual group replacements must preserve the selected membership"
        }
        require(replacements.flatMap(UnresolvedGroupReplacement::headIds).size == expectedHeadIds.size) {
            "A head cannot belong to multiple manual groups"
        }
        replacements.forEach(UnresolvedGroupReplacement::validate)
        return store.callInTx {
            val currentMembership = expectedMembershipByGroup.mapValues { (groupId, _) ->
                headBox.all.asSequence()
                    .filter { head ->
                        head.characterId == 0L && head.unresolvedGroupUuid == groupId
                    }
                    .map(DetectedHeadEntity::uuid)
                    .toSet()
            }
            if (currentMembership != expectedMembershipByGroup) {
                return@callInTx CharacterMutationResult.Stale
            }
            val headsById = expectedHeadIds.associateWith { headId ->
                headBox.findUnique(DetectedHeadEntity_.uuid.equal(headId))
                    ?: return@callInTx CharacterMutationResult.Stale
            }
            val previousMetadata = expectedMembershipByGroup.keys.mapNotNull { groupId ->
                unresolvedGroupBox.findUnique(UnresolvedGroupEntity_.groupIdentifier.equal(groupId))
            }
            if (previousMetadata.isNotEmpty()) unresolvedGroupBox.remove(previousMetadata)
            replacements.forEach { replacement ->
                replacement.headIds.forEach { headId ->
                    headsById.getValue(headId).unresolvedGroupUuid = replacement.id
                }
            }
            headBox.put(headsById.values)
            unresolvedGroupBox.put(replacements.map(UnresolvedGroupReplacement::toEntity))
            CharacterMutationResult.Changed(expectedHeadIds)
        }
    }

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult {
        if (expectedAssignments.isEmpty()) return CharacterMutationResult.Unchanged
        return store.callInTx {
            val heads = expectedAssignments.mapNotNull { (headId, expected) ->
                val head = headBox.findUnique(DetectedHeadEntity_.uuid.equal(headId))
                    ?: return@callInTx CharacterMutationResult.Stale
                if (expected.characterId != null || head.state() != expected) {
                    return@callInTx CharacterMutationResult.Stale
                }
                head
            }
            removeDuplicateGroupsContaining(
                heads.mapTo(mutableSetOf(), DetectedHeadEntity::assetIdentifier),
            )
            headBox.remove(heads)
            CharacterMutationResult.Changed(expectedAssignments.keys)
        }
    }

    override suspend fun manualUnresolvedGroupIds(): Set<String> = store.callInReadTx {
        unresolvedGroupBox.all.asSequence()
            .filter(UnresolvedGroupEntity::isManual)
            .mapTo(mutableSetOf(), UnresolvedGroupEntity::groupIdentifier)
    }

    override suspend fun replaceUnresolvedGroupMetadata(groups: List<UnresolvedGroupReplacement>) {
        val groupedHeadIds = groups.flatMap(UnresolvedGroupReplacement::headIds)
        require(groupedHeadIds.distinct().size == groupedHeadIds.size) {
            "A head cannot belong to multiple unresolved groups"
        }
        require(groups.map(UnresolvedGroupReplacement::id).distinct().size == groups.size) {
            "Unresolved group IDs must be unique"
        }
        groups.forEach(UnresolvedGroupReplacement::validate)
        store.runInTx {
            val unresolved = headBox.all.filter { head -> head.characterId == 0L }
            if (unresolved.mapTo(mutableSetOf(), DetectedHeadEntity::uuid) != groupedHeadIds.toSet()) {
                throw IllegalStateException("Unresolved heads changed while refreshing review groups")
            }
            val groupIdByHeadId = groups.flatMap { group ->
                group.headIds.map { headId -> headId to group.id }
            }.toMap()
            unresolved.forEach { head -> head.unresolvedGroupUuid = groupIdByHeadId.getValue(head.uuid) }
            if (unresolved.isNotEmpty()) headBox.put(unresolved)
            unresolvedGroupBox.removeAll()
            if (groups.isNotEmpty()) {
                unresolvedGroupBox.put(groups.map(UnresolvedGroupReplacement::toEntity))
            }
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

    private fun readPhotoViewerSnapshot(source: PhotoViewerSourceKey): PhotoViewerSnapshot =
        store.callInReadTx {
            val photosById = photoBox.all
                .filter { photo -> photo.availabilityRaw == PhotoAvailability.Available.name }
                .associateBy(PhotoAssetEntity::assetIdentifier)
            val heads = headBox.all
            val headsByPhotoId = heads.groupBy(DetectedHeadEntity::assetIdentifier)
            val characterNamesById = characterBox.all.associate { character ->
                character.id to character.label
            }
            val registeredCharacterCount = characterBox.count().toInt()
            val analysisIsActive = runBox.all
                .maxByOrNull(AnalysisRunEntity::objectBoxId)
                ?.stateRaw in CLAIMABLE_RUN_STATES
            when (source) {
                is PhotoViewerSourceKey.Character -> characterViewerSnapshot(
                    characterId = source.characterId,
                    photosById = photosById,
                    heads = heads,
                    headsByPhotoId = headsByPhotoId,
                    characterNamesById = characterNamesById,
                    registeredCharacterCount = registeredCharacterCount,
                    analysisIsActive = analysisIsActive,
                    source = source,
                )
                is PhotoViewerSourceKey.Unresolved -> unresolvedViewerSnapshot(
                    source = source,
                    registeredCharacterCount = registeredCharacterCount,
                    analysisIsActive = analysisIsActive,
                )
                is PhotoViewerSourceKey.Duplicate -> duplicateViewerSnapshot(
                    source = source,
                    registeredCharacterCount = registeredCharacterCount,
                    analysisIsActive = analysisIsActive,
                )
            }
        }

    private fun characterViewerSnapshot(
        characterId: Long,
        photosById: Map<String, PhotoAssetEntity>,
        heads: List<DetectedHeadEntity>,
        headsByPhotoId: Map<String, List<DetectedHeadEntity>>,
        characterNamesById: Map<Long, String>,
        registeredCharacterCount: Int,
        analysisIsActive: Boolean,
        source: PhotoViewerSourceKey.Character,
    ): PhotoViewerSnapshot {
        val characterName = characterNamesById[characterId]
        if (characterName == null) {
            return PhotoViewerSnapshot(
                source = source,
                title = "",
                items = emptyList(),
                registeredCharacterCount = registeredCharacterCount,
                analysisIsActive = analysisIsActive,
            )
        }
        val characterPhotoIds = heads
            .asSequence()
            .filter { head -> head.characterId == characterId && head.assetIdentifier in photosById }
            .map(DetectedHeadEntity::assetIdentifier)
            .distinct()
            .toList()
        val items = characterPhotoIds.mapNotNull { photoId ->
            val photo = photosById[photoId] ?: return@mapNotNull null
            val photoHeads = headsByPhotoId[photoId].orEmpty()
            val actionHeadIds = photoHeads
                .filter { head -> head.characterId == characterId }
                .map(DetectedHeadEntity::uuid)
            if (actionHeadIds.isEmpty()) return@mapNotNull null
            PhotoViewerItem(
                id = photoId,
                photo = photo.toDomain(),
                title = characterName,
                actionHeadIds = actionHeadIds,
                annotationHeads = photoHeads.map { head ->
                    head.toAnnotation(
                        characterNamesById = characterNamesById,
                        highlightedCharacterId = characterId,
                    )
                },
                highlightedCharacterId = characterId,
                canDeleteOriginal = photo.hasMediaStoreIdentity(),
                removeAction = PhotoViewerRemoveAction.RemoveFromAlbum,
            )
        }
        return PhotoViewerSnapshot(
            source = source,
            title = characterName,
            items = items,
            registeredCharacterCount = registeredCharacterCount,
            analysisIsActive = analysisIsActive,
        )
    }

    private fun unresolvedViewerSnapshot(
        source: PhotoViewerSourceKey.Unresolved,
        registeredCharacterCount: Int,
        analysisIsActive: Boolean,
    ): PhotoViewerSnapshot {
        val groups = readUnresolvedGroups()
        val activeGroup = groups.mostOverlapping(source.anchorHeadIds.toSet())
            ?: groups.firstOrNull { group -> group.id == source.sourceGroupId }
        val items = activeGroup?.members.orEmpty().map { member ->
            PhotoViewerItem(
                id = member.id,
                photo = member.photo,
                title = UNRESOLVED_VIEWER_TITLE,
                actionHeadIds = listOf(member.id),
                annotationHeads = listOf(
                    PhotoViewerAnnotationHead(
                        id = member.id,
                        bounds = member.bounds,
                        characterId = null,
                        characterName = null,
                        isHighlighted = true,
                    ),
                ),
                highlightedCharacterId = null,
                canDeleteOriginal = false,
                removeAction = PhotoViewerRemoveAction.RemoveFromReview,
            )
        }
        return PhotoViewerSnapshot(
            source = source,
            title = UNRESOLVED_VIEWER_TITLE,
            items = items,
            registeredCharacterCount = registeredCharacterCount,
            analysisIsActive = analysisIsActive,
        )
    }

    private fun duplicateViewerSnapshot(
        source: PhotoViewerSourceKey.Duplicate,
        registeredCharacterCount: Int,
        analysisIsActive: Boolean,
    ): PhotoViewerSnapshot {
        val groups = readDuplicateGroups()
        val group = resolveDuplicateGroup(groups, source.groupId, source.anchorPhotoIds)
        val items = group?.orderedPhotos.orEmpty().map { photo ->
            PhotoViewerItem(
                id = photo.id,
                photo = photo,
                title = photo.resolutionLabel(),
                subtitle = photoFormatLabel(photo.mimeType),
                actionHeadIds = emptyList(),
                annotationHeads = emptyList(),
                highlightedCharacterId = null,
                canDeleteOriginal = false,
                canKeepAsDuplicateKeeper = group?.canDeleteOriginals == true,
                removeAction = null,
            )
        }
        return PhotoViewerSnapshot(
            source = source,
            title = group?.let { DUPLICATE_VIEWER_TITLE }.orEmpty(),
            items = items,
            registeredCharacterCount = registeredCharacterCount,
            analysisIsActive = analysisIsActive,
            mode = PhotoViewerMode.DuplicateComparison,
        )
    }

    private fun DetectedHeadEntity.toAnnotation(
        characterNamesById: Map<Long, String>,
        highlightedCharacterId: Long?,
    ): PhotoViewerAnnotationHead {
        val assignedCharacterId = characterId.takeUnless { id -> id == 0L }
        return PhotoViewerAnnotationHead(
            id = uuid,
            bounds = HeadBounds(left, top, right, bottom),
            characterId = assignedCharacterId,
            characterName = assignedCharacterId?.let(characterNamesById::get),
            isHighlighted = assignedCharacterId != null && assignedCharacterId == highlightedCharacterId,
        )
    }

    private fun PhotoAssetEntity.hasMediaStoreIdentity(): Boolean =
        mediaStoreVolume != null && mediaStoreId != null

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
                        membership.groupingVersion == DuplicateScanContract.PERSISTENCE_VERSION &&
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
        val metadataByGroupId = unresolvedGroupBox.all.associateBy(
            UnresolvedGroupEntity::groupIdentifier,
        )
        val characterNamesById = characterBox.all.associate { character ->
            character.id to character.label
        }
        headBox.all
            .asSequence()
            .filter { head -> head.characterId == 0L && !head.unresolvedGroupUuid.isNullOrBlank() }
            .groupBy { head -> requireNotNull(head.unresolvedGroupUuid) }
            .entries
            .sortedWith(
                compareBy<Map.Entry<String, List<DetectedHeadEntity>>> {
                    metadataByGroupId[it.key]?.displayOrder ?: Int.MAX_VALUE
                }.thenBy(Map.Entry<String, List<DetectedHeadEntity>>::key),
            )
            .mapNotNull { (groupId, heads) ->
                val metadata = metadataByGroupId[groupId]
                val positionByHeadId = metadata?.headUuids
                    ?.lineSequence()
                    ?.filter(String::isNotEmpty)
                    ?.withIndex()
                    ?.associate { (index, headId) -> headId to index }
                    .orEmpty()
                val members = heads
                    .sortedWith(
                        compareBy<DetectedHeadEntity> {
                            positionByHeadId[it.uuid] ?: Int.MAX_VALUE
                        }.thenBy(DetectedHeadEntity::uuid),
                    )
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
                        representative = members.firstOrNull {
                            it.id == metadata?.representativeHeadUuid
                        } ?: members.firstOrNull { it.id == groupId } ?: members.first(),
                        members = members,
                        recommendedCharacterId = metadata
                            ?.recommendedCharacterId
                            ?.takeIf { metadata.hasRecommendation },
                        recommendedCharacterName = metadata
                            ?.recommendedCharacterId
                            ?.takeIf { metadata.hasRecommendation }
                            ?.let(characterNamesById::get),
                        matchPercentage = metadata
                            ?.matchPercentage
                            ?.takeIf { metadata.hasRecommendation },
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
            .filter { membership ->
                membership.groupIdentifier.isNotBlank() &&
                    membership.groupingVersion == DuplicateScanContract.PERSISTENCE_VERSION
            }
            .groupBy(DuplicateGroupEntity::groupIdentifier)
            .values
            .sortedWith(
                compareBy<List<DuplicateGroupEntity>> { memberships ->
                    memberships.minOf(DuplicateGroupEntity::groupPosition)
                }.thenBy { memberships -> memberships.first().groupIdentifier },
            )
            .mapNotNull { memberships ->
                val photos = memberships
                    .sortedWith(
                        compareBy<DuplicateGroupEntity> { it.assetPosition }
                            .thenBy(DuplicateGroupEntity::assetIdentifier),
                    )
                    .mapNotNull { membership -> photosById[membership.assetIdentifier]?.toDomain() }
                    .distinctBy(PhotoAsset::id)
                if (photos.size < 2) {
                    null
                } else {
                    val keeperId = memberships.firstOrNull { it.isRecommendedKeeper }?.assetIdentifier
                    DuplicateGroupSummary(
                        id = memberships.first().groupIdentifier,
                        orderedPhotos = photos,
                        recommendedKeeper = keeperId?.let(photosById::get)?.toDomain(),
                        minimumSimilarity = memberships.first().minimumSimilarity,
                        groupingVersion = requireNotNull(memberships.first().groupingVersion),
                        canDeleteOriginals = photos.all { photo ->
                            photo.mediaStoreVolume != null && photo.mediaStoreId != null
                        },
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
        removeDuplicateGroupsContaining(photoIds)
        photoIds.forEach { photoId ->
            val hashes = duplicateHashBox.find(DuplicateHashEntity_.assetIdentifier.equal(photoId))
            if (hashes.isNotEmpty()) duplicateHashBox.remove(hashes)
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

    private fun removeDuplicateGroupsContaining(photoIds: Set<String>) {
        if (photoIds.isEmpty()) return
        val groupIds = photoIds.flatMapTo(mutableSetOf()) { photoId ->
            duplicateGroupBox.find(
                DuplicateGroupEntity_.assetIdentifier.equal(photoId),
            ).map(DuplicateGroupEntity::groupIdentifier)
        }
        groupIds.forEach { groupId ->
            val memberships = duplicateGroupBox.find(
                DuplicateGroupEntity_.groupIdentifier.equal(groupId),
            )
            if (memberships.isNotEmpty()) duplicateGroupBox.remove(memberships)
        }
    }

    private fun upsertPhotoEntities(photos: List<PhotoAsset>) {
        val latestPhotosByIdentifier = photos.associateBy(PhotoAsset::id)
        latestPhotosByIdentifier.values.forEach(::consolidatePickerIdentityBridge)
        validateIdentityConflicts(latestPhotosByIdentifier.values)
        val entities = latestPhotosByIdentifier.values.map { photo ->
            val existing = photoBox.findUnique(
                PhotoAssetEntity_.assetIdentifier.equal(photo.id),
            )
            photo.toEntity(existing)
        }
        if (entities.isNotEmpty()) photoBox.put(entities)
    }

    private fun consolidatePickerIdentityBridge(photo: PhotoAsset) {
        val volume = photo.mediaStoreVolume ?: return
        val mediaStoreId = photo.mediaStoreId ?: return
        val contentOwner = photoBox.findUnique(
            PhotoAssetEntity_.contentUri.equal(photo.contentUri),
        ) ?: return
        val identityOwner = findByMediaStoreIdentityEntity(volume, mediaStoreId) ?: return
        if (contentOwner.assetIdentifier == identityOwner.assetIdentifier) return
        if (photo.id != identityOwner.assetIdentifier ||
            contentOwner.originRaw != PhotoOrigin.PhotoPicker.name
        ) {
            return
        }

        migratePhotoRelationships(
            source = contentOwner,
            target = identityOwner,
        )
        photoBox.remove(contentOwner)
    }

    private fun migratePhotoRelationships(
        source: PhotoAssetEntity,
        target: PhotoAssetEntity,
    ) {
        val sourceId = source.assetIdentifier
        val targetId = target.assetIdentifier
        val sourceHeads = headBox.find(DetectedHeadEntity_.assetIdentifier.equal(sourceId))
        val targetHeads = headBox.find(DetectedHeadEntity_.assetIdentifier.equal(targetId))
        val affectedCharacterIds = (sourceHeads + targetHeads)
            .mapNotNullTo(mutableSetOf()) { head ->
                head.characterId.takeUnless { characterId -> characterId == 0L }
            }
        val replacedUnresolvedGroupIds = targetHeads
            .mapNotNullTo(mutableSetOf(), DetectedHeadEntity::unresolvedGroupUuid)

        if (targetHeads.isNotEmpty()) headBox.remove(targetHeads)
        sourceHeads.forEach { head -> head.assetIdentifier = targetId }
        if (sourceHeads.isNotEmpty()) headBox.put(sourceHeads)
        clearCharacterAggregates(affectedCharacterIds)
        replacedUnresolvedGroupIds.forEach { groupId ->
            unresolvedGroupBox.findUnique(
                UnresolvedGroupEntity_.groupIdentifier.equal(groupId),
            )?.let(unresolvedGroupBox::remove)
        }

        removeDuplicateGroupsContaining(setOf(sourceId, targetId))
        val sourceHash = duplicateHashBox.findUnique(
            DuplicateHashEntity_.assetIdentifier.equal(sourceId),
        )
        if (sourceHash != null) {
            duplicateHashBox.findUnique(
                DuplicateHashEntity_.assetIdentifier.equal(targetId),
            )?.let(duplicateHashBox::remove)
            sourceHash.assetIdentifier = targetId
            duplicateHashBox.put(sourceHash)
        }

        runBox.all.filter { run -> run.currentPhotoIdentifier == sourceId }.forEach { run ->
            run.currentPhotoIdentifier = targetId
            runBox.put(run)
        }
        cursorBox.all.forEach { cursor ->
            val identifiers = cursor.toDomain().processedIdsAtTimestamp
            if (sourceId in identifiers) {
                cursor.processedIdentifiersAtTimestamp = (identifiers - sourceId + targetId)
                    .sorted()
                    .joinToString("\n")
                cursorBox.put(cursor)
            }
        }

        target.lastAnalysisRevision = source.lastAnalysisRevision ?: target.lastAnalysisRevision
        target.lastAnalysisSourceModifiedMillis = source.lastAnalysisSourceModifiedMillis
            ?: target.lastAnalysisSourceModifiedMillis
        target.analysisFailureKindRaw = source.analysisFailureKindRaw
        target.analysisFailureMessage = source.analysisFailureMessage
        photoBox.put(target)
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
                photo.isAnalysisCandidate(revision = revision)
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

    private fun List<CharacterAggregateUpdate>.haveCurrentMembership(): Boolean = all { update ->
        headBox.find(DetectedHeadEntity_.characterId.equal(update.characterId))
            .mapTo(mutableSetOf(), DetectedHeadEntity::uuid) == update.expectedHeadIds
    }

    private fun List<CharacterAggregateUpdate>.applyToCurrentMembership(
        updatedAtMillis: Long,
    ) {
        for (update in this) {
            val character = requireNotNull(characterBox.get(update.characterId)) {
                "Unknown character: ${update.characterId}"
            }
            val currentHeadIds = headBox.find(DetectedHeadEntity_.characterId.equal(update.characterId))
                .mapTo(mutableSetOf(), DetectedHeadEntity::uuid)
            val aggregate = update.aggregate
            if (aggregate == null) {
                require(currentHeadIds.isEmpty()) {
                    "A non-empty character requires an aggregate"
                }
                character.clearAggregate()
            } else {
                require(aggregate.mergedEmbedding.size == EMBEDDING_DIMENSION) {
                    "Character aggregate has an invalid embedding dimension"
                }
                require(aggregate.representativeHeadId in currentHeadIds) {
                    "Representative head does not belong to the updated character"
                }
                character.applyAggregate(aggregate)
            }
            character.updatedAtMillis = updatedAtMillis
            characterBox.put(character)
        }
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

    private fun writeScanState(state: DuplicateScanState) {
        val existing = duplicateScanStateBox.all.firstOrNull()
        val entity = existing ?: DuplicateScanStateEntity()
        when (state) {
            DuplicateScanState.Idle -> {
                entity.stateRaw = "Idle"
                entity.completed = 0
                entity.total = 0
            }
            is DuplicateScanState.Scanning -> {
                entity.stateRaw = "Scanning"
                entity.completed = state.completed
                entity.total = state.total
            }
            DuplicateScanState.Ready -> entity.stateRaw = "Ready"
            DuplicateScanState.Failed -> entity.stateRaw = "Failed"
        }
        duplicateScanStateBox.put(entity)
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
    creationTimeMillis = creationTimeMillis,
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
    creationTimeMillis = creationTimeMillis,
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

private fun DetectedHeadEntity.state(): CharacterHeadState = CharacterHeadState(
    characterId = characterId.takeUnless { it == 0L },
    unresolvedGroupId = unresolvedGroupUuid,
)

private fun UnresolvedGroupReplacement.toEntity(): UnresolvedGroupEntity = UnresolvedGroupEntity(
    groupIdentifier = id,
    isManual = isManual,
    headUuids = headIds.joinToString("\n"),
    representativeHeadUuid = representativeHeadId,
    mergedEmbedding = mergedEmbedding.copyOf(),
    recommendedCharacterId = recommendedCharacterId ?: 0,
    matchPercentage = matchPercentage ?: 0,
    hasRecommendation = recommendedCharacterId != null,
    displayOrder = displayOrder,
)

private fun UnresolvedGroupReplacement.validate() {
    require(id.isNotBlank()) { "Unresolved group ID must not be blank" }
    require(headIds.isNotEmpty() && headIds.distinct().size == headIds.size) {
        "Unresolved group must contain distinct heads"
    }
    require(representativeHeadId in headIds) {
        "Representative head must belong to its unresolved group"
    }
    require(mergedEmbedding.size == EMBEDDING_DIMENSION && mergedEmbedding.all(Float::isFinite)) {
        "Unresolved group has an invalid merged embedding"
    }
    require((recommendedCharacterId == null) == (matchPercentage == null)) {
        "Recommendation character and match percentage must be present together"
    }
}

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

private fun importedCharacter(
    character: PortableCharacter,
    timestampMillis: Long,
): CharacterEntity {
    val embedding = character.mergedEmbedding.toFloatArray()
    require(embedding.size == EMBEDDING_DIMENSION && embedding.all(Float::isFinite)) {
        "Imported character embedding must be ${EMBEDDING_DIMENSION} finite values"
    }
    return CharacterEntity(
        label = character.name,
        normalizedName = character.name.normalizedCharacterName(),
        mergedEmbedding = embedding,
        createdAtMillis = timestampMillis,
        updatedAtMillis = timestampMillis,
    )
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

private fun Box<DuplicateHashEntity>.hasValidFingerprint(photo: PhotoAssetEntity): Boolean {
    val hash = findUnique(DuplicateHashEntity_.assetIdentifier.equal(photo.assetIdentifier))
        ?: return false
    return hash.isValidFor(photo)
}

private fun DuplicateHashEntity.isValidFor(photo: PhotoAssetEntity): Boolean {
    if (hashPipelineVersion != DuplicateScanContract.HASH_PIPELINE_VERSION) return false
    if (sourceModifiedMillis != photo.dateModifiedMillis) return false
    return fingerprintOrNull() != null
}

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

private fun List<UnresolvedGroupSummary>.mostOverlapping(
    anchorHeadIds: Set<String>,
): UnresolvedGroupSummary? = map { group ->
    group to group.members.count { member -> member.id in anchorHeadIds }
}.filter { (_, overlap) -> overlap > 0 }
    .maxByOrNull { (_, overlap) -> overlap }
    ?.first

private fun DuplicateScanStateEntity?.toScanState(): DuplicateScanState = when (this?.stateRaw) {
    "Scanning" -> DuplicateScanState.Scanning(completed, total)
    "Ready" -> DuplicateScanState.Ready
    "Failed" -> DuplicateScanState.Failed
    else -> DuplicateScanState.Idle
}

private fun PhotoAsset.resolutionLabel(): String {
    val width = width ?: return ""
    val height = height ?: return ""
    return "$width × $height"
}

private const val PDQ_FINGERPRINT_WORDS = 4
private const val PDQ_FINGERPRINT_BYTES = PDQ_FINGERPRINT_WORDS * Long.SIZE_BYTES
private const val UNRESOLVED_VIEWER_TITLE = "검토 필요"
private const val DUPLICATE_VIEWER_TITLE = "중복됨"
