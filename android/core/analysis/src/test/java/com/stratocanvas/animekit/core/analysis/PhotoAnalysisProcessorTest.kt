package com.stratocanvas.animekit.core.analysis

import android.graphics.Bitmap
import com.stratocanvas.animekit.core.domain.AnalysisCandidate
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterCandidate
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.ml.DistanceMatrix
import com.stratocanvas.animekit.core.ml.HeadDetectionResult
import com.stratocanvas.animekit.core.ml.InferenceBackendStatus
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.InvalidModelOutputException
import com.stratocanvas.animekit.core.ml.NormalizedBox
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class PhotoAnalysisProcessorTest {
    @Test
    fun completedRunReturnsWithoutPreparingOrClaiming() = runBlocking {
        val completedRun = run(state = AnalysisRunState.Completed, totalPhotos = 3, succeeded = 3)
        val repository = FakeAnalysisRepository(completedRun)
        val inference = FakeInferenceEngine()
        val processor = processor(repository, inference) { error("Decoder must not run") }

        val outcome = processor.process(completedRun.id)

        assertEquals(AnalysisProcessorOutcome.Completed(completedRun), outcome)
        assertFalse(inference.prepared)
        assertEquals(0, repository.claimCount)
    }

    @Test
    fun resumedRunRepairsAffectedAggregatesBeforeClaiming() = runBlocking {
        val characterId = 7L
        val repository = FakeAnalysisRepository(
            run(
                state = AnalysisRunState.Running,
                totalPhotos = 1,
                succeeded = 1,
                affectedCharacterIds = setOf(characterId),
            ),
        )
        repository.headsByCharacter[characterId] = listOf(head(characterId))
        val processor = processor(repository, FakeInferenceEngine()) { error("Decoder must not run") }

        val outcome = processor.process(RUN_ID)

        assertTrue(outcome is AnalysisProcessorOutcome.Completed)
        assertTrue(repository.events.indexOf("aggregate:$characterId") < repository.events.indexOf("claim"))
        assertEquals(PHOTO_ID, repository.aggregates.getValue(characterId)?.representativePhotoId)
    }

    @Test
    fun inferenceFailureIsCheckpointedForThePhotoAndRunContinues() = runBlocking {
        val repository = FakeAnalysisRepository(run(totalPhotos = 1))
        repository.candidates += candidate(PHOTO_ID)
        val processor = processor(repository, FakeInferenceEngine()) {
            throw InvalidModelOutputException("bad detector output")
        }

        val outcome = processor.process(RUN_ID)

        assertTrue(outcome is AnalysisProcessorOutcome.Completed)
        assertEquals(AnalysisFailureKind.Contract, repository.failures.single().kind)
        assertEquals(PHOTO_ID, repository.failures.single().photoId)
        assertEquals(2, repository.claimCount)
    }

    @Test
    fun completionClustersAndPersistsUnresolvedHeads() = runBlocking {
        val repository = FakeAnalysisRepository(run())
        repository.unresolved += listOf(
            head(characterId = null, id = "unresolved-b"),
            head(characterId = null, id = "unresolved-a"),
        )

        val outcome = processor(repository, FakeInferenceEngine()) {
            error("Decoder must not run")
        }.process(RUN_ID)

        assertTrue(outcome is AnalysisProcessorOutcome.Completed)
        assertEquals(setOf("unresolved-a", "unresolved-b"), repository.groupAssignments.keys)
        assertTrue(repository.groupAssignments.values.all(String::isNotBlank))
    }

    @Test
    fun characterRegistrationBuildsAggregateAndCreatesCharacterFromPersistedGroup() = runBlocking {
        val repository = FakeAnalysisRepository(run())
        repository.unresolved += head(characterId = null, id = "unresolved").copy(
            unresolvedGroupId = "group",
        )
        val service = CharacterAssignmentService(
            repository = repository,
            inference = FakeInferenceEngine(),
            clock = Clock.fixed(Instant.ofEpochMilli(NOW), ZoneOffset.UTC),
        )

        val characterId = service.createCharacter("group", "Hero")

        assertEquals(NEW_CHARACTER_ID, characterId)
        assertEquals("Hero", repository.createdCharacterLabel)
        assertEquals(setOf("unresolved"), repository.createdCharacterHeadIds)
        assertEquals(PHOTO_ID, repository.createdCharacterAggregate?.representativePhotoId)
    }

    @Test
    fun characterRegistrationAssignsToExistingNormalizedLabel() = runBlocking {
        val repository = FakeAnalysisRepository(run()).apply {
            matchingCharacterId = 7L
            unresolved += head(characterId = null, id = "unresolved").copy(
                unresolvedGroupId = "group",
            )
            headsByCharacter[7L] = listOf(head(characterId = 7L, id = "existing"))
        }
        val service = CharacterAssignmentService(repository, FakeInferenceEngine())

        val characterId = service.createCharacter("group", "  hEro  ")

        assertEquals(7L, characterId)
        assertEquals(7L, repository.assignedCharacterId)
        assertEquals(setOf("unresolved"), repository.assignedHeadIds)
        assertEquals(null, repository.createdCharacterLabel)
    }

    @Test
    fun duplicatePlannerBuildsGroupsAndSelectsHighestResolutionKeeper() {
        val fingerprint = DuplicateFingerprint(0L, 0L, 0L, 0L)
        val smaller = candidate("smaller").photo.copy(width = 100, height = 100)
        val larger = candidate("larger").photo.copy(width = 200, height = 100)

        val groups = DuplicateGroupPlanner.plan(
            listOf(
                DuplicatePhotoHash(smaller, fingerprint, quality = 100),
                DuplicatePhotoHash(larger, fingerprint, quality = 100),
            ),
        )

        assertEquals(1, groups.size)
        assertEquals(listOf("larger", "smaller"), groups.single().photoIds)
        assertEquals("larger", groups.single().recommendedKeeperId)
    }

    @Test
    fun cancellationWhileProcessingPhotoIsPropagated() {
        val repository = FakeAnalysisRepository(run(totalPhotos = 1))
        repository.candidates += candidate(PHOTO_ID)
        val cancellation = CancellationException("stopped")
        val processor = processor(repository, FakeInferenceEngine()) { throw cancellation }

        val thrown = try {
            runBlocking { processor.process(RUN_ID) }
            null
        } catch (error: CancellationException) {
            error
        }

        assertSame(cancellation, thrown)
        assertTrue(repository.failures.isEmpty())
    }

    private fun processor(
        repository: AnalysisRepository,
        inference: InferenceEngine,
        decoder: AnalysisImageDecoder,
    ) = PhotoAnalysisProcessor(
        repository = repository,
        inference = inference,
        imageDecoder = decoder,
        clock = Clock.fixed(Instant.ofEpochMilli(NOW), ZoneOffset.UTC),
        headId = { "head" },
    )

    private fun run(
        state: AnalysisRunState = AnalysisRunState.Queued,
        totalPhotos: Int = 0,
        succeeded: Int = 0,
        affectedCharacterIds: Set<Long> = emptySet(),
    ) = AnalysisRun(
        id = RUN_ID,
        revision = "revision",
        state = state,
        createdAtMillis = NOW,
        startedAtMillis = null,
        finishedAtMillis = NOW.takeIf { state == AnalysisRunState.Completed },
        totalPhotos = totalPhotos,
        succeededPhotos = succeeded,
        failedPhotos = 0,
        currentPhotoId = null,
        lastFailureKind = null,
        lastError = null,
        affectedCharacterIds = affectedCharacterIds,
    )

    private fun candidate(photoId: String) = AnalysisCandidate(
        photo = PhotoAsset(
            id = photoId,
            contentUri = "content://photo/$photoId",
            origin = PhotoOrigin.MediaStore,
            mediaStoreVolume = "external",
            mediaStoreId = 1,
            displayName = null,
            mimeType = "image/jpeg",
            width = null,
            height = null,
            sizeBytes = null,
            dateAddedMillis = NOW,
            dateModifiedMillis = NOW,
        ),
        revision = "revision",
        sourceModifiedMillis = NOW,
    )

    private fun head(characterId: Long?, id: String = "head") = DetectedHead(
        id = id,
        photoId = PHOTO_ID,
        characterId = characterId,
        left = 0f,
        top = 0f,
        right = 1f,
        bottom = 1f,
        confidence = 1f,
        embedding = List(EMBEDDING_SIZE) { 1f },
    )

    private companion object {
        const val RUN_ID = "run"
        const val PHOTO_ID = "photo"
        const val NOW = 1_000L
        const val EMBEDDING_SIZE = 768
        const val NEW_CHARACTER_ID = 42L
    }
}

private class FakeInferenceEngine : InferenceEngine {
    private val mutableStatus = MutableStateFlow<InferenceBackendStatus>(
        InferenceBackendStatus.NotPrepared,
    )
    override val backendStatus: StateFlow<InferenceBackendStatus> = mutableStatus
    var prepared = false

    override suspend fun prepare() {
        prepared = true
    }

    override suspend fun detectHeads(image: Bitmap): List<HeadDetectionResult> = emptyList()

    override suspend fun extractEmbedding(image: Bitmap, box: NormalizedBox): FloatArray =
        FloatArray(768)

    override suspend fun pairwiseDistances(embeddings: List<FloatArray>): DistanceMatrix =
        DistanceMatrix(embeddings.size, FloatArray(embeddings.size * embeddings.size))
}

private class FakeAnalysisRepository(initialRun: AnalysisRun) : AnalysisRepository {
    private var currentRun = initialRun
    private val latestRun = MutableStateFlow<AnalysisRun?>(initialRun)
    override val latestAnalysisRun: Flow<AnalysisRun?> = latestRun
    val candidates = ArrayDeque<AnalysisCandidate>()
    val headsByCharacter = mutableMapOf<Long, List<DetectedHead>>()
    val aggregates = mutableMapOf<Long, CharacterAggregate?>()
    val failures = mutableListOf<PhotoFailure>()
    val events = mutableListOf<String>()
    val unresolved = mutableListOf<DetectedHead>()
    val duplicateHashes = mutableListOf<DuplicatePhotoHash>()
    var groupAssignments: Map<String, String> = emptyMap()
    var duplicateGroupReplacements: List<DuplicateGroupReplacement> = emptyList()
    var createdCharacterLabel: String? = null
    var createdCharacterHeadIds: Set<String> = emptySet()
    var createdCharacterAggregate: CharacterAggregate? = null
    var matchingCharacterId: Long? = null
    var assignedCharacterId: Long? = null
    var assignedHeadIds: Set<String> = emptySet()
    var claimCount = 0

    override suspend fun beginOrResumeRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun = currentRun

    override suspend fun requestAnalysisRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun = currentRun

    override suspend fun run(runId: String): AnalysisRun = currentRun

    override suspend fun claimNextPhoto(runId: String, startedAtMillis: Long): AnalysisCandidate? {
        claimCount += 1
        events += "claim"
        return candidates.removeFirstOrNull()?.also { candidate ->
            currentRun = currentRun.copy(
                state = AnalysisRunState.Running,
                currentPhotoId = candidate.photo.id,
            )
        }
    }

    override suspend fun checkpointSuccess(
        runId: String,
        photoId: String,
        heads: List<DetectedHead>,
        duplicateFingerprint: DuplicateFingerprint,
        duplicateHashQuality: Int,
    ) {
        currentRun = currentRun.copy(
            succeededPhotos = currentRun.succeededPhotos + 1,
            currentPhotoId = null,
        )
    }

    override suspend fun checkpointFailure(
        runId: String,
        photoId: String,
        kind: AnalysisFailureKind,
        message: String,
    ) {
        failures += PhotoFailure(photoId, kind, message)
        currentRun = currentRun.copy(
            failedPhotos = currentRun.failedPhotos + 1,
            currentPhotoId = null,
        )
    }

    override suspend fun markRunRetrying(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
    ) = Unit

    override suspend fun completeRun(runId: String, finishedAtMillis: Long) {
        currentRun = currentRun.copy(
            state = AnalysisRunState.Completed,
            finishedAtMillis = finishedAtMillis,
        )
        latestRun.value = currentRun
    }

    override suspend fun failRun(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
        finishedAtMillis: Long,
    ) = Unit

    override suspend fun cancelRun(runId: String, finishedAtMillis: Long) = Unit

    override suspend fun nearestCharacters(
        embedding: FloatArray,
        count: Int,
    ): List<CharacterCandidate> = emptyList()

    override suspend fun characterIdMatchingLabel(label: String): Long? = matchingCharacterId

    override suspend fun headsForCharacter(characterId: Long): List<DetectedHead> =
        headsByCharacter[characterId].orEmpty()

    override suspend fun updateCharacterAggregate(
        characterId: Long,
        aggregate: CharacterAggregate?,
    ) {
        events += "aggregate:$characterId"
        aggregates[characterId] = aggregate
    }

    override suspend fun availableDuplicatePhotoHashes(): List<DuplicatePhotoHash> = duplicateHashes

    override suspend fun replaceDuplicateGroups(groups: List<DuplicateGroupReplacement>) {
        duplicateGroupReplacements = groups
    }

    override suspend fun unresolvedHeads(): List<DetectedHead> = unresolved

    override suspend fun replaceUnresolvedGroups(assignments: Map<String, String>) {
        groupAssignments = assignments
    }

    override suspend fun assignUnresolvedGroup(
        groupId: String,
        characterId: Long,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        updatedAtMillis: Long,
    ) {
        assignedCharacterId = characterId
        assignedHeadIds = expectedHeadIds
    }

    override suspend fun createCharacterFromUnresolvedGroup(
        groupId: String,
        label: String,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): Long {
        createdCharacterLabel = label
        createdCharacterHeadIds = expectedHeadIds
        createdCharacterAggregate = aggregate
        return 42L
    }
}

private data class PhotoFailure(
    val photoId: String,
    val kind: AnalysisFailureKind,
    val message: String,
)
