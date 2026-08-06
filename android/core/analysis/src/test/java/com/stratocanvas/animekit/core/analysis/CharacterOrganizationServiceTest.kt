package com.stratocanvas.animekit.core.analysis

import android.graphics.Bitmap
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterAggregateUpdate
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganizationRecord
import com.stratocanvas.animekit.core.domain.CharacterOrganizationRepository
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.UnresolvedGroupReplacement
import com.stratocanvas.animekit.core.ml.DistanceMatrix
import com.stratocanvas.animekit.core.ml.HeadDetectionResult
import com.stratocanvas.animekit.core.ml.InferenceBackendStatus
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.NormalizedBox
import com.stratocanvas.animekit.core.ml.VectorMath
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.sqrt

class CharacterOrganizationServiceTest {
    @Test
    fun existingNormalizedNameCreationReassignsWithoutCreatingDuplicate() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            characters += CharacterOrganizationRecord(7, "Héro", basis(0))
            heads += head("selected", null, "group", basis(0))
            heads += head("existing", 7, null, basis(0))
        }
        val service = service(repository)
        val expected = mapOf("selected" to CharacterHeadState(null, "group"))

        val result = service.createCharacter("  HERO  ", expected)

        assertEquals(CharacterMutationResult.Changed(setOf("selected")), result)
        assertEquals(7L, repository.lastAssignmentTarget)
        assertEquals(expected, repository.lastExpectedAssignments)
        assertEquals(0, repository.createCalls)
    }

    @Test
    fun similarityRankingPlacesInvalidAggregatesLastWithStableTieBreaks() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            heads += head("selected", null, "group", basis(0))
            characters += CharacterOrganizationRecord(2, "Beta", basis(1))
            characters += CharacterOrganizationRecord(3, "Alpha", null)
            characters += CharacterOrganizationRecord(1, "Alpha", basis(0))
        }

        val rankings = service(repository).rankCharacters(
            setOf("selected"),
            CharacterSortOrder.Similarity,
        )

        assertEquals(listOf(1L, 2L, 3L), rankings.map { it.characterId })
        assertEquals(100, rankings.first().matchPercentage)
        assertNull(rankings.last().matchPercentage)
    }

    @Test
    fun committedAssignmentExposesReviewRefreshFailureSeparately() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            heads += head("selected", 1, null, basis(0))
            characters += CharacterOrganizationRecord(1, "Source", basis(0))
            failReviewRefresh = true
        }

        val result = service(repository).assignHeads(
            mapOf("selected" to CharacterHeadState(1, null)),
            targetCharacterId = null,
        )

        assertTrue(result is CharacterMutationResult.ChangedWithReviewRefreshFailure)
        assertEquals(
            setOf("selected"),
            (result as CharacterMutationResult.ChangedWithReviewRefreshFailure).changedHeadIds,
        )
    }

    @Test
    fun reviewRefreshUsesThresholdIdTieBreakAndFarthestMemberOrder() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            characters += CharacterOrganizationRecord(2, "Second", basis(0))
            characters += CharacterOrganizationRecord(1, "First", basis(0))
            heads += head("near-a", null, "z-near", basis(0))
            heads += head("near-b", null, "z-near", basis(0))
            heads += head("far", null, "z-near", basis(1))
            heads += head("outside", null, "a-outside", negativeBasis(0))
            manualGroupIds += setOf("z-near", "a-outside")
        }

        UnresolvedReviewRefresher(repository, TestInferenceEngine()).refresh()

        val near = repository.replacements.first { it.id == "z-near" }
        val outside = repository.replacements.first { it.id == "a-outside" }
        assertEquals("z-near", repository.replacements.first().id)
        assertEquals(1L, near.recommendedCharacterId)
        assertEquals("far", near.headIds.first())
        assertNull(outside.recommendedCharacterId)
    }

    @Test
    fun partialSplitCreatesDistinctManualGroupsForSelectedAndRemainingHeads() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            heads += head("first", null, "original", basis(0))
            heads += head("second", null, "original", basis(1))
            heads += head("third", null, "original", basis(2))
        }
        val generatedIds = ArrayDeque(listOf("selected-group", "remaining-group"))
        val service = CharacterOrganizationService(
            repository = repository,
            inference = TestInferenceEngine(),
            groupId = { generatedIds.removeFirst() },
        )

        val result = service.splitUnresolvedGroup(
            groupId = "original",
            selectedHeadIds = setOf("first"),
            expectedHeadIds = setOf("first", "second", "third"),
        )

        assertEquals(CharacterMutationResult.Changed(setOf("first", "second", "third")), result)
        assertEquals(
            setOf("selected-group", "remaining-group"),
            repository.lastManualReplacements.map { it.id }.toSet(),
        )
        assertEquals(listOf("first"), repository.lastManualReplacements[0].headIds)
        assertEquals(setOf("second", "third"), repository.lastManualReplacements[1].headIds.toSet())
    }

    @Test
    fun automaticGroupsWithSameRecommendationAreMerged() = runBlocking {
        val repository = FakeOrganizationRepository().apply {
            characters += CharacterOrganizationRecord(1, "Center", basis(0))
            repeat(5) { index ->
                heads += head("positive-$index", null, null, angledBasis(positive = true))
                heads += head("negative-$index", null, null, angledBasis(positive = false))
            }
        }

        UnresolvedReviewRefresher(repository, TestInferenceEngine()).refresh()

        assertEquals(1, repository.replacements.size)
        assertEquals(10, repository.replacements.single().headIds.size)
        assertEquals(1L, repository.replacements.single().recommendedCharacterId)
    }

    private fun service(repository: FakeOrganizationRepository) = CharacterOrganizationService(
        repository = repository,
        inference = TestInferenceEngine(),
        clock = Clock.fixed(Instant.ofEpochMilli(1_000), ZoneOffset.UTC),
        groupId = { "manual" },
    )

    private fun head(
        id: String,
        characterId: Long?,
        groupId: String?,
        embedding: FloatArray,
    ) = DetectedHead(
        id = id,
        photoId = "photo-$id",
        characterId = characterId,
        left = 0f,
        top = 0f,
        right = 1f,
        bottom = 1f,
        confidence = 1f,
        embedding = embedding.toList(),
        unresolvedGroupId = groupId,
    )

    private fun basis(index: Int): FloatArray = FloatArray(768).apply { this[index] = 1f }

    private fun negativeBasis(index: Int): FloatArray = FloatArray(768).apply { this[index] = -1f }

    private fun angledBasis(positive: Boolean): FloatArray = FloatArray(768).apply {
        val component = (1.0 / sqrt(2.0)).toFloat()
        this[0] = component
        this[1] = if (positive) component else -component
    }
}

private class TestInferenceEngine : InferenceEngine {
    override val backendStatus: StateFlow<InferenceBackendStatus> = MutableStateFlow(
        InferenceBackendStatus.NotPrepared,
    )

    override suspend fun prepare() = Unit

    override suspend fun detectHeads(image: Bitmap): List<HeadDetectionResult> = emptyList()

    override suspend fun extractEmbedding(image: Bitmap, box: NormalizedBox): FloatArray =
        FloatArray(768)

    override suspend fun pairwiseDistances(embeddings: List<FloatArray>): DistanceMatrix =
        DistanceMatrix(
            embeddings.map { left ->
                FloatArray(embeddings.size) { index ->
                    VectorMath.ccipDistance(left, embeddings[index])
                }
            },
        )
}

private class FakeOrganizationRepository : CharacterOrganizationRepository {
    val characters = mutableListOf<CharacterOrganizationRecord>()
    val heads = mutableListOf<DetectedHead>()
    val manualGroupIds = mutableSetOf<String>()
    var replacements: List<UnresolvedGroupReplacement> = emptyList()
    var lastAssignmentTarget: Long? = null
    var lastExpectedAssignments: Map<String, CharacterHeadState> = emptyMap()
    var createCalls = 0
    var failReviewRefresh = false
    var lastManualReplacements: List<UnresolvedGroupReplacement> = emptyList()

    override suspend fun organizationCharacters(): List<CharacterOrganizationRecord> = characters

    override suspend fun unresolvedHeads(): List<DetectedHead> = heads.filter { it.characterId == null }

    override suspend fun manualUnresolvedGroupIds(): Set<String> = manualGroupIds

    override suspend fun replaceUnresolvedGroupMetadata(groups: List<UnresolvedGroupReplacement>) {
        if (failReviewRefresh) error("refresh failed")
        replacements = groups
    }

    override suspend fun headsByIds(headIds: Set<String>): List<DetectedHead> =
        heads.filter { it.id in headIds }

    override suspend fun headsForCharacter(characterId: Long): List<DetectedHead> =
        heads.filter { it.characterId == characterId }

    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
        aggregateUpdates: List<CharacterAggregateUpdate>,
        updatedAtMillis: Long,
    ): CharacterMutationResult {
        lastExpectedAssignments = expectedAssignments
        lastAssignmentTarget = targetCharacterId
        return CharacterMutationResult.Changed(expectedAssignments.keys)
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
        sourceAggregateUpdates: List<CharacterAggregateUpdate>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): CharacterMutationResult {
        createCalls += 1
        return CharacterMutationResult.Changed(expectedAssignments.keys, 99)
    }

    override suspend fun renameCharacter(
        characterId: Long,
        name: String,
        updatedAtMillis: Long,
    ): CharacterMutationResult = CharacterMutationResult.Changed(characterId = characterId)

    override suspend fun deleteCharacter(characterId: Long): CharacterMutationResult =
        CharacterMutationResult.Changed(characterId = characterId)

    override suspend fun replaceManualUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
        replacements: List<UnresolvedGroupReplacement>,
    ): CharacterMutationResult {
        lastManualReplacements = replacements
        return CharacterMutationResult.Changed(expectedMembershipByGroup.values.flatten().toSet())
    }

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult = CharacterMutationResult.Changed(expectedAssignments.keys)
}
