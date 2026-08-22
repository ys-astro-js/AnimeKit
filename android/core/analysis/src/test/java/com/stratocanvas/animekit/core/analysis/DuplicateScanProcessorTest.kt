package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicateHashRecord
import com.stratocanvas.animekit.core.domain.photoFormatLabel
import com.stratocanvas.animekit.core.domain.resolveDuplicateGroup
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.DuplicateScanRepository
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DuplicateScanProcessorTest {
    @Test
    fun emptyCandidatesClearGroupsAndComplete() = runBlocking {
        val repository = FakeDuplicateScanRepository()
        repository.groups = listOf(group("old", listOf(photo("a"), photo("b"))))
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { error("must not hash") },
        )

        val outcome = processor.process()

        assertEquals(DuplicateScanOutcome.Completed, outcome)
        assertTrue(repository.groups.isEmpty())
        assertEquals(DuplicateScanState.Ready, repository.scanState.value)
    }

    @Test
    fun storedHashesAreReusedAndCreationTimeChangeRegroupsWithoutRehash() = runBlocking {
        val older = photo("a", width = 200, height = 200, creationTimeMillis = 500)
        val newer = photo("b", width = 200, height = 200, creationTimeMillis = 100)
        val repository = FakeDuplicateScanRepository(
            candidates = listOf(older, newer),
            stored = listOf(older, newer).map { asset -> hash(asset) },
        )
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { error("must not rehash") },
        )

        val outcome = processor.process()

        assertEquals(DuplicateScanOutcome.Completed, outcome)
        assertEquals(listOf("a", "b"), repository.groups.single().photoIds)
        assertEquals("b", repository.groups.single().recommendedKeeperId)
    }

    @Test
    fun checkpointedHashesResumeOnTheNextScan() = runBlocking {
        val photos = listOf(photo("a"), photo("b"), photo("c"), photo("d"))
        val repository = FakeDuplicateScanRepository(candidates = photos)
        var failOnC = true
        val hashed = mutableListOf<String>()
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { asset ->
                if (failOnC && asset.id == "c") error("hash failed")
                hashed += asset.id
                hashRecord(asset)
            },
            maxConcurrency = 1,
            checkpointSize = 2,
        )

        val first = processor.process()
        assertTrue(first is DuplicateScanOutcome.Failed)
        assertEquals(listOf("a", "b"), repository.storedHashes.map { it.photo.id }.sorted())
        assertTrue(repository.groups.isEmpty())

        failOnC = false
        hashed.clear()
        val second = processor.process()
        assertEquals(DuplicateScanOutcome.Completed, second)
        assertEquals(listOf("c", "d"), hashed)
        assertEquals(1, repository.groups.size)
    }

    @Test
    fun failureAndCancellationPreserveExistingGroups() = runBlocking {
        val repository = FakeDuplicateScanRepository(
            candidates = listOf(photo("a"), photo("b")),
            groups = listOf(group("old", listOf(photo("x"), photo("y")))),
        )
        val failing = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { error("hash failed") },
        )
        assertTrue(failing.process() is DuplicateScanOutcome.Failed)
        assertEquals("old", repository.groups.single().id)
        assertEquals(DuplicateScanState.Failed, repository.scanState.value)

        val cancellation = CancellationException("stopped")
        val cancelled = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { throw cancellation },
        )
        val thrown = try {
            cancelled.process()
            null
        } catch (error: CancellationException) {
            error
        }
        assertTrue(thrown is CancellationException)
        assertEquals("old", repository.groups.single().id)
    }

    @Test
    fun nativeLinkFailureBecomesAVisibleScanFailure() = runBlocking {
        val repository = FakeDuplicateScanRepository(
            candidates = listOf(photo("a"), photo("b")),
        )
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer {
                throw UnsatisfiedLinkError("missing animekit_pdq")
            },
        )

        val outcome = processor.process()

        assertEquals(
            DuplicateScanOutcome.Failed("missing animekit_pdq"),
            outcome,
        )
        assertEquals(DuplicateScanState.Failed, repository.scanState.value)
    }

    @Test
    fun successfulScanReplacesGroupsAtomically() = runBlocking {
        val first = photo("a", width = 50, height = 50)
        val second = photo("b", width = 200, height = 200)
        val repository = FakeDuplicateScanRepository(
            candidates = listOf(first, second),
            groups = listOf(group("old", listOf(photo("x"), photo("y")))),
        )
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer { asset -> hashRecord(asset) },
        )

        assertEquals(DuplicateScanOutcome.Completed, processor.process())
        assertEquals(listOf("a", "b"), repository.groups.single().photoIds)
        assertEquals("b", repository.groups.single().recommendedKeeperId)
        assertEquals(DuplicateScanState.Ready, repository.scanState.value)
    }

    @Test
    fun persistedPhotoPickerCandidatesAreScannedWithoutBroadLibraryAccess() = runBlocking {
        val photos = listOf("a", "b").map { id ->
            photo(id).copy(
                origin = PhotoOrigin.PhotoPicker,
                mediaStoreVolume = null,
                mediaStoreId = null,
            )
        }
        val repository = FakeDuplicateScanRepository(candidates = photos)
        val processor = DuplicateScanProcessor(
            repository = repository,
            hashComputer = DuplicatePhotoHashComputer(::hashRecord),
        )

        assertEquals(DuplicateScanOutcome.Completed, processor.process())
        assertEquals(1, repository.candidateReadCount)
        assertEquals(listOf("a", "b"), repository.groups.single().photoIds)
        assertEquals(DuplicateScanState.Ready, repository.scanState.value)
    }

    @Test
    fun contractCheckpointsEveryConcurrentBatchLikeIos() {
        assertEquals(
            DuplicateScanContract.MAX_CONCURRENT_HASHES,
            DuplicateScanContract.HASH_CHECKPOINT_SIZE,
        )
    }
}

private class FakeDuplicateScanRepository(
    var candidates: List<PhotoAsset> = emptyList(),
    stored: List<DuplicatePhotoHash> = emptyList(),
    var groups: List<DuplicateGroupReplacement> = emptyList(),
) : DuplicateScanRepository {
    private val storedHashesById = stored.associateBy { record -> record.photo.id }.toMutableMap()
    override val scanState = MutableStateFlow<DuplicateScanState>(DuplicateScanState.Idle)
    val storedHashes: List<DuplicatePhotoHash>
        get() = storedHashesById.values.toList()
    var candidateReadCount = 0

    override suspend fun duplicateScanCandidates(): List<PhotoAsset> {
        candidateReadCount += 1
        return candidates
    }

    override suspend fun validStoredHashes(photoIds: List<String>): List<DuplicatePhotoHash> =
        photoIds.mapNotNull(storedHashesById::get)

    override suspend fun saveDuplicateHashes(records: List<DuplicateHashRecord>) {
        records.forEach { record ->
            val photo = candidates.first { candidate -> candidate.id == record.photoId }
            storedHashesById[record.photoId] = DuplicatePhotoHash(
                photo = photo,
                fingerprint = record.fingerprint,
                quality = record.quality,
            )
        }
    }

    override suspend fun replaceDuplicateGroups(groups: List<DuplicateGroupReplacement>) {
        this.groups = groups
    }

    override suspend fun beginDuplicateScan(total: Int) {
        scanState.value = DuplicateScanState.Scanning(0, total)
    }

    override suspend fun checkpointDuplicateScanProgress(completed: Int, total: Int) {
        scanState.value = DuplicateScanState.Scanning(completed, total)
    }

    override suspend fun completeDuplicateScan() {
        scanState.value = DuplicateScanState.Ready
    }

    override suspend fun failDuplicateScan() {
        scanState.value = DuplicateScanState.Failed
    }

    override suspend fun cancelDuplicateScan() = Unit
}

private fun photo(
    id: String,
    width: Int = 100,
    height: Int = 100,
    creationTimeMillis: Long? = 1L,
) = PhotoAsset(
    id = id,
    contentUri = "content://$id",
    origin = PhotoOrigin.MediaStore,
    mediaStoreVolume = "external",
    mediaStoreId = id.hashCode().toLong(),
    displayName = "$id.jpg",
    mimeType = "image/jpeg",
    width = width,
    height = height,
    sizeBytes = 1,
    dateAddedMillis = 1,
    dateModifiedMillis = 1,
    creationTimeMillis = creationTimeMillis,
)

private fun hash(photo: PhotoAsset) = DuplicatePhotoHash(
    photo = photo,
    fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
    quality = 100,
)

private fun hashRecord(photo: PhotoAsset) = DuplicateHashRecord(
    photoId = photo.id,
    fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L),
    quality = 100,
    hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
    sourceModifiedMillis = photo.dateModifiedMillis,
)

private fun group(id: String, photos: List<PhotoAsset>) = DuplicateGroupReplacement(
    id = id,
    photoIds = photos.map(PhotoAsset::id),
    recommendedKeeperId = photos.first().id,
    minimumSimilarity = 1f,
    groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
    groupPosition = 0,
)

class DuplicateGroupResolutionTest {
    @Test
    fun resolveDuplicateGroupPrefersExactIdThenGreaterOverlapThenEarlierOrder() {
        val first = summary("group-a", listOf("p1", "p2", "p3"))
        val second = summary("group-b", listOf("p2", "p3", "p4"))
        val groups = listOf(first, second)

        assertEquals(first, resolveDuplicateGroup(groups, "group-a", listOf("p2", "p3")))
        assertEquals(second, resolveDuplicateGroup(groups, "missing", listOf("p2", "p3", "p4")))
        assertEquals(first, resolveDuplicateGroup(groups, "missing", listOf("p2", "p3")))
        assertNull(resolveDuplicateGroup(groups, "missing", listOf("p1", "p4")))
    }

    @Test
    fun photoFormatLabelUsesCommonImageTypes() {
        assertEquals("JPG", photoFormatLabel("image/jpeg"))
        assertEquals("PNG", photoFormatLabel("image/png"))
        assertEquals("HEIC", photoFormatLabel("image/heic"))
        assertEquals("WEBP", photoFormatLabel("image/webp"))
        assertEquals("", photoFormatLabel(null))
        assertEquals("TIFF", photoFormatLabel("image/tiff"))
    }

    private fun summary(id: String, photoIds: List<String>) = DuplicateGroupSummary(
        id = id,
        orderedPhotos = photoIds.map { photo(it) },
        recommendedKeeper = photo(photoIds.first()),
        minimumSimilarity = 1f,
    )
}
