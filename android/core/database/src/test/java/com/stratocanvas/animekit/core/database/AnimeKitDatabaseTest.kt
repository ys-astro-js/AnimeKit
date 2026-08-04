package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import io.objectbox.BoxStore
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ObjectBoxAnimeKitRepositoryTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    private lateinit var storeDirectory: File
    private lateinit var store: BoxStore
    private lateinit var repository: ObjectBoxAnimeKitRepository

    @Before
    fun createStore() {
        storeDirectory = temporaryFolder.newFolder("active-store")
        store = openStore(storeDirectory)
        repository = ObjectBoxAnimeKitRepository(store)
    }

    @After
    fun closeStore() {
        store.close()
    }

    @Test
    fun photoFlowAndIdentityLookupsExposeUpserts() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)

        repository.upsertPhotos(listOf(photo))

        assertEquals(listOf(photo), repository.photos.first())
        assertEquals(photo, repository.findByMediaStoreIdentity("external", 1))
        assertEquals(photo, repository.findByContentUri(photo.contentUri))
    }

    @Test
    fun photoFlowKeepsLatestStateWhileCollectorIsBusy() = runBlocking {
        val initialObserved = CompletableDeferred<Unit>()
        val resumeCollector = CompletableDeferred<Unit>()
        val latestObserved = CompletableDeferred<PhotoAsset>()
        val basePhoto = photo(id = "media:external:1", mediaStoreId = 1)
        val latestPhoto = basePhoto.copy(displayName = "update-$FLOW_UPDATE_COUNT.jpg")
        val collection = launch {
            repository.photos.collect { photos ->
                if (photos.isEmpty()) {
                    initialObserved.complete(Unit)
                    resumeCollector.await()
                } else if (photos.single() == latestPhoto) {
                    latestObserved.complete(photos.single())
                }
            }
        }
        initialObserved.await()

        repeat(FLOW_UPDATE_COUNT) { index ->
            val updateNumber = index + 1
            repository.upsertPhotos(
                listOf(basePhoto.copy(displayName = "update-$updateNumber.jpg")),
            )
            delay(FLOW_UPDATE_INTERVAL_MILLIS)
        }
        resumeCollector.complete(Unit)

        assertEquals(latestPhoto, withTimeout(FLOW_RESULT_TIMEOUT_MILLIS) {
            latestObserved.await()
        })
        collection.cancelAndJoin()
    }

    @Test
    fun repeatedPhotoAndCursorUpsertsUpdateExistingObjects() = runBlocking {
        val original = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotosAndAdvanceCursor(
            photos = listOf(original),
            cursor = SyncCursor(1_000, setOf(original.id)),
        )
        val updated = original.copy(
            origin = PhotoOrigin.PhotoPicker,
            contentUri = "content://media/picker/0/local/media/1",
        )
        val updatedCursor = SyncCursor(2_000, setOf(updated.id))

        repository.upsertPhotosAndAdvanceCursor(listOf(updated), updatedCursor)

        assertEquals(updated, repository.findByMediaStoreIdentity("external", 1))
        assertEquals(updatedCursor, repository.snapshot().syncCursor)
    }

    @Test
    fun repeatedPhotoInSingleUpsertUsesLastValue() = runBlocking {
        val original = photo(id = "media:external:1", mediaStoreId = 1)
        val updated = original.copy(displayName = "updated.jpg")

        repository.upsertPhotos(listOf(original, updated))

        assertEquals(listOf(updated), repository.snapshot().photos)
    }

    @Test
    fun photoAndCursorRollbackTogetherWhenUniqueIdentityFails() = runBlocking {
        val original = photo(id = "media:external:1", mediaStoreId = 1)
        val originalCursor = SyncCursor(1_000, setOf(original.id))
        repository.upsertPhotosAndAdvanceCursor(listOf(original), originalCursor)
        val conflicting = photo(
            id = "media:external:2",
            mediaStoreId = 2,
            contentUri = original.contentUri,
        )

        val failure = runCatching {
            repository.upsertPhotosAndAdvanceCursor(
                photos = listOf(conflicting),
                cursor = SyncCursor(2_000, setOf(conflicting.id)),
            )
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(originalCursor, repository.snapshot().syncCursor)
        assertNull(repository.findByMediaStoreIdentity("external", 2))
    }

    @Test
    fun photoBatchAndCursorRollbackTogetherWhenMediaStoreIdentityConflicts() = runBlocking {
        val originalCursor = SyncCursor(1_000, emptySet())
        repository.initializeSyncCursor(originalCursor)
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val conflicting = photo(
            id = "picker:conflicting",
            mediaStoreId = 1,
            contentUri = "content://media/picker/0/local/media/1",
        )

        val failure = runCatching {
            repository.upsertPhotosAndAdvanceCursor(
                photos = listOf(first, conflicting),
                cursor = SyncCursor(2_000, setOf(first.id, conflicting.id)),
            )
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(emptyList<PhotoAsset>(), repository.snapshot().photos)
        assertEquals(originalCursor, repository.snapshot().syncCursor)
    }

    @Test
    fun analysisReplacementRollsBackHeadsAndStateForUnknownCharacter() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        val originalHead = head(id = "head-1", photoId = photo.id)
        repository.upsertPhotos(listOf(photo))
        repository.replacePhotoAnalysis(
            photo.id,
            PhotoProcessingState.Processed,
            listOf(originalHead),
        )
        val invalidHead = head(
            id = "head-2",
            photoId = photo.id,
            characterId = Long.MAX_VALUE,
        )

        val failure = runCatching {
            repository.replacePhotoAnalysis(
                photo.id,
                PhotoProcessingState.Failed,
                listOf(invalidHead),
            )
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(listOf(originalHead), repository.headsForPhoto(photo.id))
        assertEquals(
            PhotoProcessingState.Processed,
            repository.findByContentUri(photo.contentUri)?.processingState,
        )
    }

    @Test
    fun analysisRunCheckpointsPhotosOnceUntilRevisionOrSourceChanges() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))

        val firstRun = repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        assertEquals(1, firstRun.totalPhotos)
        assertNotNull(repository.claimNextPhoto("run-1", 1_100))
        repository.checkpointSuccess("run-1", photo.id, emptyList())
        repository.completeRun("run-1", 1_200)

        val unchangedRun = repository.beginOrResumeRun("run-2", "revision-1", 2_000)
        assertEquals(AnalysisRunState.Completed, unchangedRun.state)
        assertEquals(0, unchangedRun.totalPhotos)

        repository.upsertPhotos(listOf(photo.copy(dateModifiedMillis = 2_000)))
        val modifiedRun = repository.beginOrResumeRun("run-3", "revision-1", 3_000)
        assertEquals(1, modifiedRun.totalPhotos)

        repository.checkpointFailure(
            "run-3",
            requireNotNull(repository.claimNextPhoto("run-3", 3_100)).photo.id,
            AnalysisFailureKind.Decode,
            "broken image",
        )
        repository.completeRun("run-3", 3_200)
        val failedFingerprintRun = repository.beginOrResumeRun("run-4", "revision-1", 4_000)
        assertEquals(0, failedFingerprintRun.totalPhotos)

        val changedRevisionRun = repository.beginOrResumeRun("run-5", "revision-2", 5_000)
        assertEquals(1, changedRevisionRun.totalPhotos)
    }

    @Test
    fun photoFailurePreservesPreviousSuccessfulHeadsAndRunCounters() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        val previousHead = head(id = "head-1", photoId = photo.id)
        repository.upsertPhotos(listOf(photo))
        repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        repository.claimNextPhoto("run-1", 1_100)
        repository.checkpointSuccess("run-1", photo.id, listOf(previousHead))
        repository.completeRun("run-1", 1_200)

        repository.beginOrResumeRun("run-2", "revision-2", 2_000)
        repository.claimNextPhoto("run-2", 2_100)
        repository.checkpointFailure(
            "run-2",
            photo.id,
            AnalysisFailureKind.SourceAccess,
            "permission revoked",
        )
        repository.completeRun("run-2", 2_200)

        assertEquals(listOf(previousHead), repository.headsForPhoto(photo.id))
        val run = requireNotNull(repository.run("run-2"))
        assertEquals(0, run.succeededPhotos)
        assertEquals(1, run.failedPhotos)
        assertEquals(AnalysisFailureKind.SourceAccess, run.lastFailureKind)

        val recoveredRun = repository.beginOrResumeRun("run-3", "revision-2", 3_000)
        assertEquals(1, recoveredRun.totalPhotos)
    }

    @Test
    fun analysisSuccessTransactionRollsBackHeadsPhotoAndRunCounterTogether() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        val previousHead = head(id = "head-1", photoId = photo.id)
        repository.upsertPhotos(listOf(photo))
        repository.replacePhotoAnalysis(
            photo.id,
            PhotoProcessingState.Processed,
            listOf(previousHead),
        )
        repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        repository.claimNextPhoto("run-1", 1_100)
        val invalidHead = head(
            id = "head-2",
            photoId = photo.id,
            characterId = Long.MAX_VALUE,
        )

        val failure = runCatching {
            repository.checkpointSuccess("run-1", photo.id, listOf(invalidHead))
        }.exceptionOrNull()

        assertNotNull(failure)
        assertEquals(listOf(previousHead), repository.headsForPhoto(photo.id))
        assertEquals(PhotoProcessingState.Processing, repository.snapshot().photos.single().processingState)
        val run = requireNotNull(repository.run("run-1"))
        assertEquals(0, run.succeededPhotos)
        assertEquals(0, run.failedPhotos)
        assertEquals(photo.id, run.currentPhotoId)
    }

    @Test
    fun analysisSuccessClearsAffectedAggregatesUntilTheyAreRecomputed() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val previousCharacterId = characterBox.put(character("previous", basisEmbedding(0)))
        val newCharacterId = characterBox.put(character("new", basisEmbedding(1)))
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        val previousHead = head("head-previous", photo.id, previousCharacterId)
        val newHead = head("head-new", photo.id, newCharacterId)
        repository.upsertPhotos(listOf(photo))
        repository.replacePhotoAnalysis(
            photo.id,
            PhotoProcessingState.Processed,
            listOf(previousHead),
        )
        repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        repository.claimNextPhoto("run-1", 1_100)

        repository.checkpointSuccess("run-1", photo.id, listOf(newHead))

        assertEquals(listOf(newHead), repository.headsForPhoto(photo.id))
        assertEquals(
            setOf(previousCharacterId, newCharacterId),
            repository.run("run-1")?.affectedCharacterIds,
        )
        listOf(previousCharacterId, newCharacterId).forEach { characterId ->
            val character = requireNotNull(characterBox.get(characterId))
            assertNull(character.mergedEmbedding)
            assertEquals("", character.representativeAssetIdentifier)
            assertEquals("", character.representativeHeadUuid)
        }
        assertEquals(0, repository.nearestCharacters(basisEmbedding(0), 2).size)
    }

    @Test
    fun clearingCharacterAggregatePreservesCharacter() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val characterId = characterBox.put(character("existing", basisEmbedding(0)))

        repository.updateCharacterAggregate(characterId, null)

        val preserved = requireNotNull(characterBox.get(characterId))
        assertNull(preserved.mergedEmbedding)
        assertEquals("", preserved.representativeAssetIdentifier)
        assertEquals("", preserved.representativeHeadUuid)
    }

    @Test
    fun failedRunClearsCurrentPhoto() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))
        repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        repository.claimNextPhoto("run-1", 1_100)

        repository.failRun(
            "run-1",
            AnalysisFailureKind.Worker,
            "attempts exhausted",
            1_200,
        )

        val failed = requireNotNull(repository.run("run-1"))
        assertEquals(AnalysisRunState.Failed, failed.state)
        assertNull(failed.currentPhotoId)
    }

    @Test
    fun objectBoxStoreRestoresPhotoAndCursorAfterReopen() = runBlocking {
        val directory = temporaryFolder.newFolder("restore-store")
        val photo = photo(id = "media:external:9", mediaStoreId = 9)
        val cursor = SyncCursor(9_000, setOf(photo.id))
        val firstStore = openStore(directory)
        val firstRepository = ObjectBoxAnimeKitRepository(firstStore)
        firstRepository.upsertPhotosAndAdvanceCursor(listOf(photo), cursor)
        firstStore.close()

        val reopenedStore = openStore(directory)
        val reopenedRepository = ObjectBoxAnimeKitRepository(reopenedStore)

        assertEquals(listOf(photo), reopenedRepository.snapshot().photos)
        assertEquals(cursor, reopenedRepository.snapshot().syncCursor)
        reopenedStore.close()
    }

    @Test
    fun characterEmbeddingUsesIosCompatibleCosineHnswIndex() {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        characterBox.put(
            listOf(
                character("near", basisEmbedding(0)),
                character("far", basisEmbedding(1)),
            ),
        )
        val query = characterBox.query(
            CharacterEntity_.mergedEmbedding.nearestNeighbors(basisEmbedding(0), 2),
        ).build()

        val results = try {
            query.findWithScores()
        } finally {
            query.close()
        }

        assertEquals("near", results.first().get().label)
    }

    @Test
    fun objectBoxStoreAndCoordinatorRestoreAllPhotoAccessStates() = runBlocking {
        verifyCoordinatorRestart(
            name = "full",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Full,
                media = listOf(domainPhoto("full", 11_000)),
            ),
            prepare = { persistedRepository ->
                val photo = domainPhoto("full", 11_000)
                persistedRepository.upsertPhotosAndAdvanceCursor(
                    photos = listOf(photo),
                    cursor = SyncCursor(11_000, setOf(photo.id)),
                )
            },
            expectedAvailability = PhotoAvailability.Available,
        )
        verifyCoordinatorRestart(
            name = "partial",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Partial,
                media = listOf(
                    domainPhoto("partial", 1_000).copy(origin = PhotoOrigin.PartialSelection),
                ),
            ),
            expectedAvailability = PhotoAvailability.Available,
        )
        verifyCoordinatorRestart(
            name = "denied",
            source = RestartMediaSource(access = PhotoLibraryAccess.Denied),
            prepare = { persistedRepository ->
                persistedRepository.upsertPhotos(listOf(domainPhoto("denied", 1_000)))
            },
            expectedAvailability = PhotoAvailability.PermissionRevoked,
        )
        verifyCoordinatorRestart(
            name = "picker-only",
            source = RestartMediaSource(
                access = PhotoLibraryAccess.Denied,
                pickerUri = "content://media/picker/0/cloud.provider/media/picker-only",
            ),
            importPicker = true,
            expectedAvailability = PhotoAvailability.Available,
        )
    }

    private suspend fun verifyCoordinatorRestart(
        name: String,
        source: RestartMediaSource,
        prepare: suspend (ObjectBoxAnimeKitRepository) -> Unit = {},
        importPicker: Boolean = false,
        expectedAvailability: PhotoAvailability,
    ) {
        val directory = temporaryFolder.newFolder("$name-store")
        val firstStore = openStore(directory)
        val firstRepository = ObjectBoxAnimeKitRepository(firstStore)
        prepare(firstRepository)
        val firstCoordinator = MediaLibraryCoordinator(firstRepository, source, RESTART_CLOCK)
        if (importPicker) {
            firstCoordinator.importPickerUris(listOf(requireNotNull(source.pickerUri)))
        } else {
            runCatching { firstCoordinator.refresh() }
                .getOrElse { error -> throw AssertionError("$name refresh failed", error) }
        }
        firstStore.close()

        val reopenedStore = openStore(directory)
        val restoredRepository = ObjectBoxAnimeKitRepository(reopenedStore)
        runCatching {
            MediaLibraryCoordinator(restoredRepository, source, RESTART_CLOCK).refresh()
        }.getOrElse { error -> throw AssertionError("$name restart refresh failed", error) }

        val restored = restoredRepository.snapshot().photos.single()
        assertEquals(expectedAvailability, restored.availability)
        reopenedStore.close()
    }

    private fun openStore(directory: File): BoxStore = MyObjectBox.builder()
        .directory(directory)
        .build()

    private fun domainPhoto(id: String, dateAddedMillis: Long) = PhotoAsset(
        id = id,
        contentUri = "content://media/external/images/media/$id",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = id.hashCode().toLong(),
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = dateAddedMillis,
        dateModifiedMillis = dateAddedMillis,
    )

    private fun photo(
        id: String,
        mediaStoreId: Long,
        contentUri: String = "content://media/external/images/media/$mediaStoreId",
    ) = PhotoAsset(
        id = id,
        contentUri = contentUri,
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = mediaStoreId,
        displayName = "$mediaStoreId.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = 1_000,
        dateModifiedMillis = 1_000,
    )

    private fun head(
        id: String,
        photoId: String,
        characterId: Long? = null,
    ) = DetectedHead(
        id = id,
        photoId = photoId,
        characterId = characterId,
        left = 0.1f,
        top = 0.1f,
        right = 0.9f,
        bottom = 0.9f,
        confidence = 0.8f,
        embedding = List(EMBEDDING_DIMENSION) { 0.5f },
    )

    private fun character(label: String, embedding: FloatArray) = CharacterEntity(
        label = label,
        normalizedName = label,
        representativeAssetIdentifier = "photo-$label",
        representativeHeadUuid = "head-$label",
        mergedEmbedding = embedding,
    )

    private fun basisEmbedding(index: Int): FloatArray = FloatArray(EMBEDDING_DIMENSION).apply {
        this[index] = 1f
    }

    private companion object {
        const val FLOW_UPDATE_COUNT = 70
        const val FLOW_UPDATE_INTERVAL_MILLIS = 25L
        const val FLOW_RESULT_TIMEOUT_MILLIS = 1_000L
        val RESTART_CLOCK: Clock = Clock.fixed(
            Instant.ofEpochMilli(10_000),
            ZoneOffset.UTC,
        )
    }
}

private class RestartMediaSource(
    private val access: PhotoLibraryAccess,
    private val media: List<PhotoAsset> = emptyList(),
    val pickerUri: String? = null,
) : MediaSourceRepository {
    override val changes: Flow<Unit> = emptyFlow()

    override fun currentAccess(): PhotoLibraryAccess = access

    override fun permissionsForFullAccessRequest(): List<String> = emptyList()

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> =
        if (query.access == PhotoLibraryAccess.Partial || query.cursor == null) {
            media
        } else {
            val cursor = requireNotNull(query.cursor)
            media.filter { photo ->
                photo.dateAddedMillis > cursor.timestampMillis ||
                    (photo.dateAddedMillis == cursor.timestampMillis &&
                        photo.id !in cursor.processedIdsAtTimestamp)
            }
        }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset = PhotoAsset(
        id = "picker:restart",
        contentUri = contentUri,
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = "picker.jpg",
        mimeType = "image/jpeg",
        width = null,
        height = null,
        sizeBytes = null,
        dateAddedMillis = 10_000,
        dateModifiedMillis = null,
    )

    override fun persistPickerUriPermission(contentUri: String): Boolean = true

    override suspend fun availability(photo: PhotoAsset): PhotoAvailability =
        PhotoAvailability.Available

    override fun openOriginal(contentUri: String): InputStream =
        ByteArrayInputStream(contentUri.toByteArray())
}
