package com.stratocanvas.animekit.core.database

import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterAggregateUpdate
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterNameConflictException
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicateHashRecord
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.PhotoUnavailableDuringAnalysisException
import com.stratocanvas.animekit.core.domain.PhotoViewerMode
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.domain.UnresolvedGroupReplacement
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import io.objectbox.BoxStore
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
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
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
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
    fun pickerIdentityBridgeConsolidatesRowsAndPreservesPickerAnalysis() = runBlocking {
        val mediaPhoto = photo(id = "media:external:1", mediaStoreId = 1)
        val pickerPhoto = mediaPhoto.copy(
            id = "picker:1",
            contentUri = "content://media/picker/0/local/media/1",
            origin = PhotoOrigin.PhotoPicker,
            mediaStoreVolume = null,
            mediaStoreId = null,
            processingState = PhotoProcessingState.Processed,
        )
        val pickerHead = head(id = "picker-head", photoId = pickerPhoto.id)
        repository.upsertPhotos(listOf(mediaPhoto, pickerPhoto))
        repository.replacePhotoAnalysis(
            photoId = pickerPhoto.id,
            processingState = PhotoProcessingState.Processed,
            heads = listOf(pickerHead),
        )
        repository.saveDuplicateHashes(listOf(duplicateHashRecord(pickerPhoto)))

        val recovered = pickerPhoto.copy(
            id = mediaPhoto.id,
            mediaStoreVolume = mediaPhoto.mediaStoreVolume,
            mediaStoreId = mediaPhoto.mediaStoreId,
        )
        repository.upsertPhotos(listOf(recovered))

        assertEquals(listOf(recovered), repository.snapshot().photos)
        assertEquals(
            listOf(pickerHead.copy(photoId = mediaPhoto.id)),
            repository.headsForPhoto(mediaPhoto.id),
        )
        assertTrue(repository.headsForPhoto(pickerPhoto.id).isEmpty())
        assertEquals(
            listOf(mediaPhoto.id),
            repository.validStoredHashes(listOf(mediaPhoto.id)).map { hash -> hash.photo.id },
        )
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
    fun analysisRunCheckpointsPhotosOnceUntilRevisionOrSourceChanges() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))

        val firstRun = repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        assertEquals(1, firstRun.totalPhotos)
        assertNotNull(repository.claimNextPhoto("run-1", 1_100))
        repository.checkpointSuccess("run-1", photo.id, emptyList())
        assertEquals(
            "run-1",
            repository.findByContentUri(photo.contentUri)?.analysisRunId,
        )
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
    fun analysisRequestDuringActiveRunAppendsNewPhotoToOwnedRun() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(first))
        val active = repository.requestAnalysisRun("run-1", "revision-1", 1_000)
        assertEquals(first.id, repository.claimNextPhoto(active.id, 1_100)?.photo?.id)

        val second = photo(id = "media:external:2", mediaStoreId = 2)
        repository.upsertPhotos(listOf(second))
        val requestedWhileRunning = repository.requestAnalysisRun("run-2", "revision-1", 1_200)
        repository.checkpointSuccess(active.id, first.id, emptyList())

        assertEquals(active.id, requestedWhileRunning.id)
        assertEquals(2, requestedWhileRunning.totalPhotos)
        assertEquals(second.id, repository.claimNextPhoto(active.id, 1_300)?.photo?.id)
        repository.checkpointSuccess(active.id, second.id, emptyList())
        repository.completeRun(active.id, 1_400)
        assertEquals(AnalysisRunState.Completed, repository.run(active.id)?.state)
        assertNull(repository.run("run-2"))
    }

    @Test
    fun processedPhotoWithoutDuplicateHashIsNotScheduledForAnalysisRepair() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))
        val initial = repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        assertEquals(photo.id, repository.claimNextPhoto(initial.id, 1_100)?.photo?.id)
        repository.checkpointSuccess(initial.id, photo.id, emptyList())
        repository.completeRun(initial.id, 1_200)

        val followUp = repository.beginOrResumeRun("run-2", "revision-1", 1_300)

        assertEquals(AnalysisRunState.Completed, followUp.state)
        assertEquals(0, followUp.totalPhotos)
        assertTrue(repository.validStoredHashes(listOf(photo.id)).isEmpty())
    }

    @Test
    fun legacyDuplicateRowsWithoutVersionsAreIgnoredAndCanBeReplaced() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val second = photo(id = "media:external:2", mediaStoreId = 2)
        repository.upsertPhotos(listOf(first, second))
        store.boxFor(DuplicateHashEntity::class.java).put(
            listOf(first, second).map { photo ->
                DuplicateHashEntity(
                    assetIdentifier = photo.id,
                    pdqHash = ByteArray(32),
                    quality = 100,
                    hashPipelineVersion = null,
                    sourceModifiedMillis = null,
                )
            },
        )
        store.boxFor(DuplicateGroupEntity::class.java).put(
            listOf(first, second).mapIndexed { index, photo ->
                DuplicateGroupEntity(
                    membershipIdentifier = "legacy\n${photo.id}",
                    groupIdentifier = "legacy",
                    assetIdentifier = photo.id,
                    isRecommendedKeeper = index == 0,
                    groupingVersion = null,
                    assetPosition = index,
                )
            },
        )

        store.close()
        store = openStore(storeDirectory)
        repository = ObjectBoxAnimeKitRepository(store)

        assertTrue(repository.validStoredHashes(listOf(first.id, second.id)).isEmpty())
        assertTrue(repository.duplicateGroups.first().isEmpty())
        assertEquals(0, repository.albumsOverview.first().duplicateGroupCount)

        repository.saveDuplicateHashes(listOf(first, second).map(::duplicateHashRecord))
        repository.replaceDuplicateGroups(
            listOf(duplicateGroupReplacement(listOf(first, second))),
        )

        assertEquals(
            setOf(first.id, second.id),
            repository.validStoredHashes(listOf(first.id, second.id))
                .map { hash -> hash.photo.id }
                .toSet(),
        )
        assertEquals(
            "${first.id}|${second.id}",
            repository.duplicateGroups.first().single().id,
        )
    }

    @Test
    fun missingPhotoRejectsSuccessCheckpointWithoutRestoringRelationships() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))
        repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        repository.claimNextPhoto("run-1", 1_100)
        repository.updateAvailability(mapOf(photo.id to PhotoAvailability.Missing))

        val failure = runCatching {
            repository.checkpointSuccess(
                "run-1",
                photo.id,
                listOf(head("head", photo.id)),
            )
        }.exceptionOrNull()

        assertTrue(failure is PhotoUnavailableDuringAnalysisException)
        assertEquals(emptyList<DetectedHead>(), repository.headsForPhoto(photo.id))
        assertEquals(emptyList<Any>(), repository.validStoredHashes(listOf(photo.id)))
    }

    @Test
    fun duplicateHashAndGroupReplacementAreIdempotent() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val second = photo(id = "media:external:2", mediaStoreId = 2)
        repository.upsertPhotos(listOf(first, second))
        val records = listOf(first, second).map { photo ->
            DuplicateHashRecord(
                photoId = photo.id,
                fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
                quality = 100,
                hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
                sourceModifiedMillis = photo.dateModifiedMillis,
            )
        }
        repository.saveDuplicateHashes(records)
        val replacement = DuplicateGroupReplacement(
            id = "group",
            photoIds = listOf(first.id, second.id),
            recommendedKeeperId = second.id,
            minimumSimilarity = 1f,
            groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
            groupPosition = 0,
        )

        repository.replaceDuplicateGroups(listOf(replacement))
        repository.replaceDuplicateGroups(listOf(replacement))

        assertEquals(
            setOf(first.id, second.id),
            repository.validStoredHashes(listOf(first.id, second.id)).map { it.photo.id }.toSet(),
        )
        val group = repository.duplicateGroups.first().single()
        assertEquals(listOf(first.id, second.id), group.orderedPhotos.map { it.id })
        assertEquals(second.id, group.recommendedKeeper?.id)
        assertEquals(1f, group.minimumSimilarity)
        assertTrue(group.canDeleteOriginals)
    }

    @Test
    fun replacingPhotoAnalysisInvalidatesTheEntireContainingDuplicateGroup() = runBlocking {
        val photos = listOf(
            photo(id = "media:external:1", mediaStoreId = 1),
            photo(id = "media:external:2", mediaStoreId = 2),
            photo(id = "media:external:3", mediaStoreId = 3),
        )
        repository.upsertPhotos(photos)
        photos.forEachIndexed { index, asset ->
            repository.replacePhotoAnalysis(
                asset.id,
                PhotoProcessingState.Processed,
                listOf(head("head-$index", asset.id)),
            )
        }
        repository.saveDuplicateHashes(photos.map(::duplicateHashRecord))
        repository.replaceDuplicateGroups(listOf(duplicateGroupReplacement(photos)))

        repository.replacePhotoAnalysis(
            photos.first().id,
            PhotoProcessingState.Processed,
            listOf(head("replacement-head", photos.first().id)),
        )

        assertTrue(repository.duplicateGroups.first().isEmpty())
        assertEquals(0, repository.albumsOverview.first().duplicateGroupCount)
    }

    @Test
    fun analysisCheckpointInvalidatesTheEntireContainingDuplicateGroup() = runBlocking {
        val photos = listOf(
            photo(id = "media:external:1", mediaStoreId = 1),
            photo(id = "media:external:2", mediaStoreId = 2),
            photo(id = "media:external:3", mediaStoreId = 3),
        )
        repository.upsertPhotos(photos)
        repository.saveDuplicateHashes(photos.map(::duplicateHashRecord))
        repository.replaceDuplicateGroups(listOf(duplicateGroupReplacement(photos)))
        val run = repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        val claimed = requireNotNull(repository.claimNextPhoto(run.id, 1_100))

        repository.checkpointSuccess(
            run.id,
            claimed.photo.id,
            listOf(head("checkpoint-head", claimed.photo.id)),
        )

        assertTrue(repository.duplicateGroups.first().isEmpty())
    }

    @Test
    fun removingUnresolvedHeadInvalidatesTheEntireContainingDuplicateGroup() = runBlocking {
        val photos = listOf(
            photo(id = "media:external:1", mediaStoreId = 1),
            photo(id = "media:external:2", mediaStoreId = 2),
            photo(id = "media:external:3", mediaStoreId = 3),
        )
        repository.upsertPhotos(photos)
        photos.forEachIndexed { index, asset ->
            repository.replacePhotoAnalysis(
                asset.id,
                PhotoProcessingState.Processed,
                listOf(head("head-$index", asset.id, unresolvedGroupId = "unresolved")),
            )
        }
        repository.saveDuplicateHashes(photos.map(::duplicateHashRecord))
        repository.replaceDuplicateGroups(listOf(duplicateGroupReplacement(photos)))

        assertEquals(
            CharacterMutationResult.Changed(setOf("head-0")),
            repository.removeUnresolvedHeads(
                mapOf("head-0" to CharacterHeadState(null, "unresolved")),
            ),
        )

        assertTrue(repository.duplicateGroups.first().isEmpty())
    }

    @Test
    fun staleDuplicatePersistenceVersionIsNotExposed() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val second = photo(id = "media:external:2", mediaStoreId = 2)
        repository.upsertPhotos(listOf(first, second))
        store.boxFor(DuplicateGroupEntity::class.java).put(
            listOf(
                DuplicateGroupEntity(
                    membershipIdentifier = "stale\n${first.id}",
                    groupIdentifier = "stale",
                    assetIdentifier = first.id,
                    isRecommendedKeeper = true,
                    groupingVersion = DuplicateScanContract.GROUPING_VERSION,
                ),
                DuplicateGroupEntity(
                    membershipIdentifier = "stale\n${second.id}",
                    groupIdentifier = "stale",
                    assetIdentifier = second.id,
                    groupingVersion = DuplicateScanContract.GROUPING_VERSION,
                ),
            ),
        )

        assertTrue(repository.duplicateGroups.first().isEmpty())
        assertEquals(0, repository.albumsOverview.first().duplicateGroupCount)
    }

    @Test
    fun duplicateScanCandidatesIncludeEveryAvailablePhoto() = runBlocking {
        val withHeads = photo(id = "media:external:1", mediaStoreId = 1)
        val alsoWithHeads = photo(id = "media:external:2", mediaStoreId = 2)
        val headless = photo(id = "media:external:3", mediaStoreId = 3)
        repository.upsertPhotos(listOf(withHeads, alsoWithHeads, headless))
        repository.replacePhotoAnalysis(
            withHeads.id,
            PhotoProcessingState.Processed,
            listOf(head("head-a", withHeads.id), head("head-b", withHeads.id)),
        )
        repository.replacePhotoAnalysis(
            alsoWithHeads.id,
            PhotoProcessingState.Processed,
            listOf(head("head-c", alsoWithHeads.id)),
        )

        assertEquals(
            listOf(withHeads.id, alsoWithHeads.id, headless.id),
            repository.duplicateScanCandidates().map { it.id },
        )
    }

    @Test
    fun staleHashPipelineOrModifiedTimeIsNotReused() = runBlocking {
        val photo = photo(id = "media:external:1", mediaStoreId = 1)
        repository.upsertPhotos(listOf(photo))
        repository.saveDuplicateHashes(
            listOf(
                DuplicateHashRecord(
                    photoId = photo.id,
                    fingerprint = DuplicateFingerprint(1L, 0L, 0L, 0L),
                    quality = 100,
                    hashPipelineVersion = "old-pipeline",
                    sourceModifiedMillis = photo.dateModifiedMillis,
                ),
            ),
        )
        assertTrue(repository.validStoredHashes(listOf(photo.id)).isEmpty())

        repository.saveDuplicateHashes(
            listOf(
                DuplicateHashRecord(
                    photoId = photo.id,
                    fingerprint = DuplicateFingerprint(1L, 0L, 0L, 0L),
                    quality = 100,
                    hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
                    sourceModifiedMillis = 999L,
                ),
            ),
        )
        assertTrue(repository.validStoredHashes(listOf(photo.id)).isEmpty())
    }

    @Test
    fun overlappingDuplicateGroupsAreRejected() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val second = photo(id = "media:external:2", mediaStoreId = 2)
        val third = photo(id = "media:external:3", mediaStoreId = 3)
        repository.upsertPhotos(listOf(first, second, third))
        repository.saveDuplicateHashes(
            listOf(first, second, third).map { photo ->
                DuplicateHashRecord(
                    photoId = photo.id,
                    fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
                    quality = 100,
                    hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
                    sourceModifiedMillis = photo.dateModifiedMillis,
                )
            },
        )
        val failure = runCatching {
            repository.replaceDuplicateGroups(
                listOf(
                    DuplicateGroupReplacement(
                        id = "group-a",
                        photoIds = listOf(first.id, second.id),
                        recommendedKeeperId = first.id,
                        minimumSimilarity = 1f,
                        groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                        groupPosition = 0,
                    ),
                    DuplicateGroupReplacement(
                        id = "group-b",
                        photoIds = listOf(second.id, third.id),
                        recommendedKeeperId = second.id,
                        minimumSimilarity = 1f,
                        groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                        groupPosition = 1,
                    ),
                ),
            )
        }.exceptionOrNull()
        assertTrue(failure is IllegalArgumentException)
        assertTrue(repository.duplicateGroups.first().isEmpty())
    }

    @Test
    fun duplicateViewerRestoresByGroupIdThenOverlappingAnchors() = runBlocking {
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val second = photo(id = "media:external:2", mediaStoreId = 2)
        val third = photo(id = "media:external:3", mediaStoreId = 3)
        repository.upsertPhotos(listOf(first, second, third))
        repository.saveDuplicateHashes(
            listOf(first, second, third).map { photo ->
                DuplicateHashRecord(
                    photoId = photo.id,
                    fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
                    quality = 100,
                    hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
                    sourceModifiedMillis = photo.dateModifiedMillis,
                )
            },
        )
        repository.replaceDuplicateGroups(
            listOf(
                DuplicateGroupReplacement(
                    id = "group-keep",
                    photoIds = listOf(first.id, second.id),
                    recommendedKeeperId = first.id,
                    minimumSimilarity = 1f,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                    groupPosition = 0,
                ),
            ),
        )

        val byId = withTimeout(5_000) {
            repository.observe(
                PhotoViewerSourceKey.Duplicate("group-keep", listOf(first.id, second.id)),
            ).first()
        }
        assertEquals(listOf(first.id, second.id), byId.items.map { it.id })
        assertEquals(PhotoViewerMode.DuplicateComparison, byId.mode)
        assertEquals("JPG", byId.items.first().subtitle)

        val byAnchor = withTimeout(5_000) {
            repository.observe(
                PhotoViewerSourceKey.Duplicate("missing-group", listOf(first.id, second.id)),
            ).first()
        }
        assertEquals(listOf(first.id, second.id), byAnchor.items.map { it.id })
        assertEquals(PhotoViewerMode.DuplicateComparison, byAnchor.mode)

        val missing = withTimeout(5_000) {
            repository.observe(
                PhotoViewerSourceKey.Duplicate("missing-group", listOf(first.id, third.id)),
            ).first()
        }
        assertTrue(missing.items.isEmpty())
    }

    @Test
    fun aggregateInvalidatedDuringRunningAnalysisCreatesRepairFollowUpRun() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val first = photo(id = "media:external:1", mediaStoreId = 1)
        val survivor = photo(id = "media:external:2", mediaStoreId = 2)
        repository.upsertPhotos(listOf(first, survivor))
        val characterId = characterBox.put(character("Hero", basisEmbedding(0)))
        val initial = repository.beginOrResumeRun("initial", "revision-1", 1_000)
        listOf(first, survivor).forEachIndexed { index, photo ->
            repository.claimNextPhoto(initial.id, 1_100L + index)
            repository.checkpointSuccess(
                initial.id,
                photo.id,
                listOf(head("head-$index", photo.id, characterId)),
            )
        }
        repository.completeRun(initial.id, 1_200)
        val activePhoto = photo(id = "media:external:3", mediaStoreId = 3)
        repository.upsertPhotos(listOf(activePhoto))
        val active = repository.beginOrResumeRun("active", "revision-1", 1_300)
        repository.claimNextPhoto(active.id, 1_400)
        repository.updateAvailability(mapOf(first.id to PhotoAvailability.Missing))

        val followUp = repository.requestAnalysisRun("repair", "revision-1", 1_500)

        assertEquals("repair", followUp.id)
        assertEquals(AnalysisRunState.Queued, followUp.state)
        assertEquals(0, followUp.totalPhotos)
        assertEquals(setOf(characterId), followUp.affectedCharacterIds)
        assertEquals(AnalysisRunState.Running, repository.run(active.id)?.state)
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
    fun characterLabelLookupIsCaseAndDiacriticInsensitive() = runBlocking {
        val characterId = store.boxFor(CharacterEntity::class.java).put(
            CharacterEntity(
                label = "Éclair",
                normalizedName = "eclair",
                mergedEmbedding = basisEmbedding(0),
            ),
        )

        assertEquals(characterId, repository.characterIdMatchingLabel("  ÉCLAIR  "))
        assertNull(repository.characterIdMatchingLabel("   "))
    }

    @Test
    fun albumsOverviewObservesRelatedBoxesAndBuildsGroupedSummaries() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val duplicateBox = store.boxFor(DuplicateGroupEntity::class.java)
        val characterB = characterBox.put(character("B", basisEmbedding(1)))
        val characterA = characterBox.put(character("A", basisEmbedding(0)))
        val photoA = photo("photo-A", 1)
        val photoB = photo("photo-B", 2).copy(availability = PhotoAvailability.Missing)
        val unresolvedPhoto = photo("photo-unresolved", 3)
        repository.upsertPhotos(listOf(photoA, photoB, unresolvedPhoto))
        repository.replacePhotoAnalysis(
            photoA.id,
            PhotoProcessingState.Processed,
            listOf(
                head("head-A", photoA.id, characterA),
                head("head-A-duplicate-photo", photoA.id, characterA),
            ),
        )
        repository.replacePhotoAnalysis(
            photoB.id,
            PhotoProcessingState.Processed,
            listOf(head("head-B", photoB.id, characterB)),
        )
        repository.replacePhotoAnalysis(
            unresolvedPhoto.id,
            PhotoProcessingState.Processed,
            listOf(
                head("unresolved-1", unresolvedPhoto.id, unresolvedGroupId = "group-1"),
                head("unresolved-2", unresolvedPhoto.id, unresolvedGroupId = "group-1"),
            ),
        )
        duplicateBox.put(
            listOf(
                DuplicateGroupEntity(
                    membershipIdentifier = "group-1-photo-a",
                    groupIdentifier = "duplicate-1",
                    assetIdentifier = photoA.id,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                ),
                DuplicateGroupEntity(
                    membershipIdentifier = "group-1-photo-b",
                    groupIdentifier = "duplicate-1",
                    assetIdentifier = photoB.id,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                ),
                DuplicateGroupEntity(
                    membershipIdentifier = "group-2-photo-a",
                    groupIdentifier = "duplicate-2",
                    assetIdentifier = photoA.id,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                ),
            ),
        )

        val overview = withTimeout(5_000) {
            repository.albumsOverview.first {
                it.characters.size == 2
            }
        }

        assertEquals(listOf("A", "B"), overview.characters.map { it.name })
        assertEquals(1, overview.characters.first().photos.size)
        assertEquals(
            photoA.copy(processingState = PhotoProcessingState.Processed),
            overview.characters.first().representativePhoto,
        )
        assertEquals(0.1f, overview.characters.first().representativeHeadBounds?.left)
        assertNull(overview.characters.last().representativePhoto)
        assertEquals(1, overview.unresolvedGroupCount)
        assertEquals(0, overview.duplicateGroupCount)

        val unavailableOverview = async {
            repository.albumsOverview.first { emitted ->
                emitted.characters.firstOrNull()?.representativePhoto == null
            }
        }
        repository.updateAvailability(mapOf(photoA.id to PhotoAvailability.PermissionRevoked))

        assertNull(withTimeout(5_000) { unavailableOverview.await() }
            .characters.first().representativePhoto)
    }

    @Test
    fun characterViewerMergesHeadsOnTheSamePhoto() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val current = characterBox.put(character("A", basisEmbedding(0)))
        val other = characterBox.put(character("B", basisEmbedding(1)))
        val shared = photo("photo-shared", 1)
        val missing = photo("photo-missing", 2).copy(availability = PhotoAvailability.Missing)
        repository.upsertPhotos(listOf(shared, missing))
        repository.replacePhotoAnalysis(
            shared.id,
            PhotoProcessingState.Processed,
            listOf(
                head("head-a-1", shared.id, current),
                head("head-a-2", shared.id, current),
                head("head-b", shared.id, other),
            ),
        )
        repository.replacePhotoAnalysis(
            missing.id,
            PhotoProcessingState.Processed,
            listOf(head("head-missing", missing.id, current)),
        )

        val snapshot = withTimeout(5_000) {
            repository.observe(PhotoViewerSourceKey.Character(current)).first { emitted ->
                emitted.items.size == 1
            }
        }

        val item = snapshot.items.single()
        assertEquals(shared.id, item.id)
        assertEquals(setOf("head-a-1", "head-a-2"), item.actionHeadIds.toSet())
        assertEquals(
            setOf("head-a-1", "head-a-2", "head-b"),
            item.annotationHeads.map { it.id }.toSet(),
        )
        assertEquals(PhotoViewerRemoveAction.RemoveFromAlbum, item.removeAction)
        assertTrue(item.canDeleteOriginal)
        assertEquals(2, snapshot.registeredCharacterCount)
    }

    @Test
    fun unresolvedViewerFollowsTheMostOverlappingGroupAfterReclustering() = runBlocking {
        val photoA = photo("photo-a", 1)
        repository.upsertPhotos(listOf(photoA))
        repository.replacePhotoAnalysis(
            photoA.id,
            PhotoProcessingState.Processed,
            listOf(
                head("head-1", photoA.id, unresolvedGroupId = "group-a"),
                head("head-2", photoA.id, unresolvedGroupId = "group-a"),
                head("head-3", photoA.id, unresolvedGroupId = "group-a"),
            ),
        )
        val source = PhotoViewerSourceKey.Unresolved(
            sourceGroupId = "group-a",
            anchorHeadIds = listOf("head-1", "head-2", "head-3"),
        )
        val initial = withTimeout(5_000) {
            repository.observe(source).first { emitted -> emitted.items.size == 3 }
        }
        assertEquals(setOf("head-1", "head-2", "head-3"), initial.items.map { it.id }.toSet())
        assertTrue(initial.items.all { item -> !item.canDeleteOriginal })
        assertEquals(PhotoViewerRemoveAction.RemoveFromReview, initial.items.first().removeAction)

        repository.replaceUnresolvedGroups(
            mapOf(
                "head-1" to "group-b",
                "head-2" to "group-b",
                "head-3" to "group-a",
            ),
        )

        val reclustering = withTimeout(5_000) {
            repository.observe(source).first { emitted ->
                emitted.items.map { it.id }.toSet() == setOf("head-1", "head-2")
            }
        }
        assertEquals(listOf("head-1"), reclustering.items.single { it.id == "head-1" }.actionHeadIds)
        assertEquals(listOf("head-1"), reclustering.items.single { it.id == "head-1" }.annotationHeads.map { it.id })
    }

    @Test
    fun reanalysisKeepsExistingHeadsUntilCheckpoint() = runBlocking {
        assertEquals(
            ReanalysisRequestResult.PhotoMissing,
            repository.requestReanalysisRun(
                photoId = "missing",
                runId = "reanalysis-missing",
                revision = "revision",
                createdAtMillis = 1,
            ),
        )
        val photoA = photo("photo-keep", 1)
        repository.upsertPhotos(listOf(photoA.copy(availability = PhotoAvailability.Missing)))
        assertEquals(
            ReanalysisRequestResult.PhotoUnavailable,
            repository.requestReanalysisRun(
                photoId = photoA.id,
                runId = "reanalysis-unavailable",
                revision = "revision",
                createdAtMillis = 2,
            ),
        )
        repository.updateAvailability(mapOf(photoA.id to PhotoAvailability.Available))
        repository.replacePhotoAnalysis(
            photoA.id,
            PhotoProcessingState.Processed,
            listOf(head("head-keep", photoA.id)),
        )

        val enqueued = repository.requestReanalysisRun(
            photoId = photoA.id,
            runId = "reanalysis-run",
            revision = "revision",
            createdAtMillis = 3,
        )
        assertTrue(enqueued is ReanalysisRequestResult.Enqueued)
        assertEquals(
            listOf("head-keep"),
            repository.headsForPhoto(photoA.id).map { it.id },
        )
        assertEquals(
            PhotoProcessingState.Pending,
            repository.photos.first().single().processingState,
        )
        assertEquals(
            ReanalysisRequestResult.AnalysisAlreadyActive,
            repository.requestReanalysisRun(
                photoId = photoA.id,
                runId = "reanalysis-run-2",
                revision = "revision",
                createdAtMillis = 4,
            ),
        )
    }

    @Test
    fun reviewFlowsExposePersistedGroupMembersAndRepresentatives() = runBlocking {
        val duplicateBox = store.boxFor(DuplicateGroupEntity::class.java)
        val first = photo("photo-1", 1)
        val second = photo("photo-2", 2)
        repository.upsertPhotos(listOf(first, second))
        repository.replacePhotoAnalysis(
            first.id,
            PhotoProcessingState.Processed,
            listOf(head("head-1", first.id)),
        )
        repository.replacePhotoAnalysis(
            second.id,
            PhotoProcessingState.Processed,
            listOf(head("head-2", second.id)),
        )
        repository.replaceUnresolvedGroups(
            mapOf("head-1" to "head-2", "head-2" to "head-2"),
        )
        duplicateBox.put(
            listOf(
                DuplicateGroupEntity(
                    membershipIdentifier = "duplicate-photo-1",
                    groupIdentifier = "duplicate",
                    assetIdentifier = first.id,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                ),
                DuplicateGroupEntity(
                    membershipIdentifier = "duplicate-photo-2",
                    groupIdentifier = "duplicate",
                    assetIdentifier = second.id,
                    isRecommendedKeeper = true,
                    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                ),
            ),
        )

        val unresolved = withTimeout(5_000) { repository.unresolvedGroups.first { it.isNotEmpty() } }
        val duplicates = withTimeout(5_000) { repository.duplicateGroups.first { it.isNotEmpty() } }

        assertEquals("head-2", unresolved.single().id)
        assertEquals("head-2", unresolved.single().representative.id)
        assertEquals(listOf("head-1", "head-2"), unresolved.single().members.map { it.id })
        assertEquals(setOf(second.id, first.id), duplicates.single().photos.map { it.id }.toSet())
        assertEquals(second.id, duplicates.single().recommendedKeeper?.id)

        repository.updateAvailability(mapOf(first.id to PhotoAvailability.Missing))

        assertEquals(emptyList<DetectedHead>(), repository.headsForPhoto(first.id))
        assertEquals(emptyList<Any>(), repository.duplicateGroups.first())
        assertEquals(listOf(second.id), repository.unresolvedGroups.first().single().members.map {
            it.photo.id
        })
        assertTrue(duplicateBox.all.isEmpty())
        assertEquals(0, repository.albumsOverview.first().duplicateGroupCount)
    }

    @Test
    fun missingRepresentativeSchedulesAggregateRefreshWithoutNewPhotos() = runBlocking {
        val first = photo("photo-1", 1)
        val second = photo("photo-2", 2)
        repository.upsertPhotos(listOf(first, second))
        val initialRun = repository.beginOrResumeRun("run-1", "revision-1", 1_000)
        listOf(first, second).forEachIndexed { index, photo ->
            assertEquals(
                photo.id,
                repository.claimNextPhoto(initialRun.id, 1_100L + index)?.photo?.id,
            )
            repository.checkpointSuccess(
                initialRun.id,
                photo.id,
                listOf(head("head-${index + 1}", photo.id)),
            )
        }
        repository.completeRun(initialRun.id, 1_200)
        val memberIds = setOf("head-1", "head-2")
        repository.replaceUnresolvedGroups(memberIds.associateWith { "head-1" })
        val characterId = repository.createCharacterFromUnresolvedGroup(
            groupId = "head-1",
            label = "Hero",
            expectedHeadIds = memberIds,
            aggregate = CharacterAggregate(
                mergedEmbedding = basisEmbedding(0),
                representativePhotoId = first.id,
                representativeHeadId = "head-1",
            ),
            createdAtMillis = 1_300,
        )

        repository.updateAvailability(mapOf(first.id to PhotoAvailability.Missing))
        val repairRun = repository.requestAnalysisRun("run-2", "revision-1", 1_400)

        assertEquals(AnalysisRunState.Queued, repairRun.state)
        assertEquals(0, repairRun.totalPhotos)
        assertEquals(setOf(characterId), repairRun.affectedCharacterIds)
    }

    @Test
    fun selectedHeadReassignmentUpdatesSourceTargetAndHeadInOneTransaction() = runBlocking {
        val first = photo("photo-1", 1)
        val second = photo("photo-2", 2)
        repository.upsertPhotos(listOf(first, second))
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val sourceId = characterBox.put(character("Source", basisEmbedding(0)))
        val targetId = characterBox.put(character("Target", basisEmbedding(1)))
        repository.replacePhotoAnalysis(
            first.id,
            PhotoProcessingState.Processed,
            listOf(head("head-1", first.id, characterId = sourceId)),
        )
        repository.replacePhotoAnalysis(
            second.id,
            PhotoProcessingState.Processed,
            listOf(head("head-2", second.id, characterId = targetId)),
        )

        val result = repository.assignHeads(
            expectedAssignments = mapOf("head-1" to CharacterHeadState(sourceId, null)),
            targetCharacterId = targetId,
            aggregateUpdates = listOf(
                CharacterAggregateUpdate(sourceId, setOf("head-1"), null),
                CharacterAggregateUpdate(
                    targetId,
                    setOf("head-2"),
                    CharacterAggregate(basisEmbedding(1), second.id, "head-2"),
                ),
            ),
            updatedAtMillis = 2_000,
        )

        assertEquals(CharacterMutationResult.Changed(setOf("head-1")), result)
        assertEquals(emptyList<DetectedHead>(), repository.headsForCharacter(sourceId))
        assertEquals(setOf("head-1", "head-2"), repository.headsForCharacter(targetId).map {
            it.id
        }.toSet())
        assertNull(characterBox.get(sourceId).mergedEmbedding)
        assertEquals("head-2", characterBox.get(targetId).representativeHeadUuid)
    }

    @Test
    fun staleHeadAssignmentLeavesEveryRelationshipUnchanged() = runBlocking {
        val first = photo("photo-1", 1)
        repository.upsertPhotos(listOf(first))
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val sourceId = characterBox.put(character("Source", basisEmbedding(0)))
        val targetId = characterBox.put(character("Target", basisEmbedding(1)))
        repository.replacePhotoAnalysis(
            first.id,
            PhotoProcessingState.Processed,
            listOf(head("head-1", first.id, characterId = sourceId)),
        )

        val result = repository.assignHeads(
            expectedAssignments = mapOf("head-1" to CharacterHeadState(null, "old-group")),
            targetCharacterId = targetId,
            aggregateUpdates = listOf(
                CharacterAggregateUpdate(targetId, emptySet(), null),
            ),
            updatedAtMillis = 2_000,
        )

        assertEquals(CharacterMutationResult.Stale, result)
        assertEquals(setOf("head-1"), repository.headsForCharacter(sourceId).map { it.id }.toSet())
        assertEquals(emptyList<DetectedHead>(), repository.headsForCharacter(targetId))
    }

    @Test
    fun invalidAggregateRollsBackSelectedHeadAndEveryCharacterUpdate() = runBlocking {
        val first = photo("photo-1", 1)
        repository.upsertPhotos(listOf(first))
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val sourceId = characterBox.put(character("Source", basisEmbedding(0)))
        val targetId = characterBox.put(character("Target", basisEmbedding(1)))
        repository.replacePhotoAnalysis(
            first.id,
            PhotoProcessingState.Processed,
            listOf(head("head-1", first.id, characterId = sourceId)),
        )

        val failure = runCatching {
            repository.assignHeads(
                expectedAssignments = mapOf("head-1" to CharacterHeadState(sourceId, null)),
                targetCharacterId = targetId,
                aggregateUpdates = listOf(
                    CharacterAggregateUpdate(sourceId, setOf("head-1"), null),
                    CharacterAggregateUpdate(
                        targetId,
                        emptySet(),
                        CharacterAggregate(basisEmbedding(1), first.id, "missing-head"),
                    ),
                ),
                updatedAtMillis = 2_000,
            )
        }.exceptionOrNull()

        assertTrue(failure is IllegalArgumentException)
        assertEquals(setOf("head-1"), repository.headsForCharacter(sourceId).map { it.id }.toSet())
        assertEquals(emptyList<DetectedHead>(), repository.headsForCharacter(targetId))
        assertEquals("head-Target", characterBox.get(targetId).representativeHeadUuid)
    }

    @Test
    fun renameRejectsCaseAndDiacriticInsensitiveDuplicate() = runBlocking {
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val firstId = characterBox.put(character("Héro", basisEmbedding(0)).copy(normalizedName = "hero"))
        val secondId = characterBox.put(character("Other", basisEmbedding(1)).copy(normalizedName = "other"))

        try {
            repository.renameCharacter(secondId, "  HERO  ", 2_000)
            fail("Expected duplicate character name to be rejected")
        } catch (_: CharacterNameConflictException) {
            assertEquals("Other", characterBox.get(secondId).label)
            assertEquals("Héro", characterBox.get(firstId).label)
        }
    }

    @Test
    fun deletingCharacterUnassignsHeadsWithoutDeletingPhotosOrUris() = runBlocking {
        val first = photo("photo-1", 1)
        repository.upsertPhotos(listOf(first))
        val characterBox = store.boxFor(CharacterEntity::class.java)
        val characterId = characterBox.put(character("Hero", basisEmbedding(0)))
        repository.replacePhotoAnalysis(
            first.id,
            PhotoProcessingState.Processed,
            listOf(head("head-1", first.id, characterId = characterId)),
        )

        val result = repository.deleteCharacter(characterId)

        assertEquals(CharacterMutationResult.Changed(setOf("head-1")), result)
        assertNull(characterBox.get(characterId))
        assertEquals(null, repository.headsForPhoto(first.id).single().characterId)
        assertEquals(first.contentUri, repository.snapshot().photos.single().contentUri)
    }

    @Test
    fun manualGroupMutationAndHeadRemovalPersistAcrossReopen() = runBlocking {
        val photos = listOf(photo("photo-1", 1), photo("photo-2", 2), photo("photo-3", 3))
        repository.upsertPhotos(photos)
        photos.forEachIndexed { index, asset ->
            repository.replacePhotoAnalysis(
                asset.id,
                PhotoProcessingState.Processed,
                listOf(head("head-${index + 1}", asset.id, unresolvedGroupId = "auto")),
            )
        }
        val expectedIds = setOf("head-1", "head-2", "head-3")
        val manual = unresolvedReplacement("manual", expectedIds.toList(), isManual = true)
        assertEquals(
            CharacterMutationResult.Changed(expectedIds),
            repository.replaceManualUnresolvedGroups(mapOf("auto" to expectedIds), listOf(manual)),
        )
        assertEquals(
            CharacterMutationResult.Changed(setOf("head-3")),
            repository.removeUnresolvedHeads(
                mapOf("head-3" to CharacterHeadState(null, "manual")),
            ),
        )
        val remaining = listOf("head-1", "head-2")
        repository.replaceUnresolvedGroupMetadata(
            listOf(unresolvedReplacement("manual", remaining, isManual = true)),
        )

        store.close()
        store = openStore(storeDirectory)
        repository = ObjectBoxAnimeKitRepository(store)

        assertEquals(setOf("manual"), repository.manualUnresolvedGroupIds())
        assertEquals(remaining, repository.unresolvedGroups.first().single().members.map { it.id })
        assertEquals(emptyList<DetectedHead>(), repository.headsForPhoto("photo-3"))
        assertEquals(3, repository.snapshot().photos.size)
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
        unresolvedGroupId: String? = null,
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
        unresolvedGroupId = unresolvedGroupId,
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

    private fun unresolvedReplacement(
        id: String,
        headIds: List<String>,
        isManual: Boolean,
    ) = UnresolvedGroupReplacement(
        id = id,
        isManual = isManual,
        headIds = headIds,
        representativeHeadId = headIds.first(),
        mergedEmbedding = basisEmbedding(0),
        recommendedCharacterId = null,
        matchPercentage = null,
        displayOrder = 0,
    )

    private fun duplicateHashRecord(photo: PhotoAsset) = DuplicateHashRecord(
        photoId = photo.id,
        fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
        quality = 100,
        hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
        sourceModifiedMillis = photo.dateModifiedMillis,
    )

    private fun duplicateGroupReplacement(photos: List<PhotoAsset>) =
        DuplicateGroupReplacement(
            id = photos.map(PhotoAsset::id).joinToString("|"),
            photoIds = photos.map(PhotoAsset::id),
            recommendedKeeperId = photos.first().id,
            minimumSimilarity = 1f,
            groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
            groupPosition = 0,
        )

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

    override fun openOriginal(contentUri: String): InputStream =
        ByteArrayInputStream(contentUri.toByteArray())
}
