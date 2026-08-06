package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.CharacterAggregateUpdate
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.CharacterOrganizationRepository
import com.stratocanvas.animekit.core.domain.CharacterRanking
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.UnresolvedGroupReplacement
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.VectorMath
import java.text.Collator
import java.text.Normalizer
import java.time.Clock
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.CancellationException

class CharacterOrganizationService(
    private val repository: CharacterOrganizationRepository,
    private val inference: InferenceEngine,
    private val clock: Clock = Clock.systemUTC(),
    private val groupId: () -> String = { UUID.randomUUID().toString() },
    private val reviewRefresher: UnresolvedReviewRefresher =
        UnresolvedReviewRefresher(repository, inference),
) : CharacterOrganization {
    override suspend fun headStates(headIds: Set<String>): Map<String, CharacterHeadState> =
        repository.headsByIds(headIds).associate { head -> head.id to head.state() }

    override suspend fun hasUnresolvedHeads(): Boolean = repository.unresolvedHeads().isNotEmpty()

    override suspend fun unresolvedGroupHeadIds(groupId: String): Set<String> {
        require(groupId.isNotBlank()) { "Unresolved group ID must not be blank" }
        return repository.unresolvedHeads()
            .asSequence()
            .filter { head -> head.unresolvedGroupId == groupId }
            .mapTo(mutableSetOf(), DetectedHead::id)
    }

    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
    ): CharacterMutationResult {
        if (expectedAssignments.isEmpty()) return CharacterMutationResult.Unchanged
        val selected = expectedHeads(expectedAssignments) ?: return CharacterMutationResult.Stale
        if (selected.all { head ->
                head.characterId == targetCharacterId &&
                    (targetCharacterId != null || head.unresolvedGroupId == null)
            }
        ) {
            return CharacterMutationResult.Unchanged
        }
        val affectedCharacterIds = expectedAssignments.values
            .mapNotNullTo(mutableSetOf(), CharacterHeadState::characterId)
            .apply { targetCharacterId?.let(::add) }
        val aggregateUpdates = aggregateUpdatesAfterAssignment(
            selected = selected,
            affectedCharacterIds = affectedCharacterIds,
            targetCharacterId = targetCharacterId,
        )
        val result = repository.assignHeads(
            expectedAssignments = expectedAssignments,
            targetCharacterId = targetCharacterId,
            aggregateUpdates = aggregateUpdates,
            updatedAtMillis = clock.millis(),
        )
        return refreshReviewAfter(result)
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult {
        val trimmedName = name.trim()
        require(trimmedName.isNotEmpty()) { "Character name must not be empty" }
        val existing = repository.organizationCharacters().firstOrNull { character ->
            character.name.normalizedName() == trimmedName.normalizedName()
        }
        if (existing != null) return assignHeads(expectedAssignments, existing.id)
        val selected = expectedHeads(expectedAssignments) ?: return CharacterMutationResult.Stale
        if (selected.isEmpty()) return CharacterMutationResult.Unchanged
        val sourceCharacterIds = expectedAssignments.values
            .mapNotNullTo(mutableSetOf(), CharacterHeadState::characterId)
        val sourceUpdates = aggregateUpdatesAfterAssignment(
            selected = selected,
            affectedCharacterIds = sourceCharacterIds,
            targetCharacterId = null,
        )
        val result = repository.createCharacter(
            name = trimmedName,
            expectedAssignments = expectedAssignments,
            sourceAggregateUpdates = sourceUpdates,
            aggregate = requireNotNull(aggregate(selected)),
            createdAtMillis = clock.millis(),
        )
        return refreshReviewAfter(result)
    }

    override suspend fun renameCharacter(characterId: Long, name: String): CharacterMutationResult =
        repository.renameCharacter(characterId, name, clock.millis())

    override suspend fun deleteCharacter(characterId: Long): CharacterMutationResult =
        refreshReviewAfter(repository.deleteCharacter(characterId))

    override suspend fun mergeUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
    ): CharacterMutationResult {
        if (expectedMembershipByGroup.size < 2) return CharacterMutationResult.Unchanged
        val memberIds = expectedMembershipByGroup.values.flatten().toSet()
        val members = repository.headsByIds(memberIds)
        if (members.size != memberIds.size || members.any { it.characterId != null }) {
            return CharacterMutationResult.Stale
        }
        val replacement = manualGroup(groupId(), members, displayOrder = 0)
        val result = repository.replaceManualUnresolvedGroups(
            expectedMembershipByGroup,
            listOf(replacement),
        )
        return refreshReviewAfter(result)
    }

    override suspend fun splitUnresolvedGroup(
        groupId: String,
        selectedHeadIds: Set<String>,
        expectedHeadIds: Set<String>,
    ): CharacterMutationResult {
        val separatedIds = selectedHeadIds.intersect(expectedHeadIds)
        if (separatedIds.isEmpty() || expectedHeadIds.size < 2) {
            return CharacterMutationResult.Unchanged
        }
        val members = repository.headsByIds(expectedHeadIds)
        if (members.size != expectedHeadIds.size || members.any { head ->
                head.characterId != null || head.unresolvedGroupId != groupId
            }
        ) {
            return CharacterMutationResult.Stale
        }
        val membersById = members.associateBy(DetectedHead::id)
        val separated = separatedIds.map(membersById::getValue)
        val remaining = expectedHeadIds.subtract(separatedIds).map(membersById::getValue)
        val replacements = buildList {
            add(manualGroup(this@CharacterOrganizationService.groupId(), separated, 0))
            if (remaining.isNotEmpty()) {
                add(manualGroup(this@CharacterOrganizationService.groupId(), remaining, 1))
            }
        }
        val result = repository.replaceManualUnresolvedGroups(
            expectedMembershipByGroup = mapOf(groupId to expectedHeadIds),
            replacements = replacements,
        )
        return refreshReviewAfter(result)
    }

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult = refreshReviewAfter(
        repository.removeUnresolvedHeads(expectedAssignments),
    )

    override suspend fun rankCharacters(
        headIds: Set<String>,
        order: CharacterSortOrder,
    ): List<CharacterRanking> {
        val collator = Collator.getInstance(Locale.getDefault())
        val characters = repository.organizationCharacters()
        if (order == CharacterSortOrder.Alphabetical) {
            return characters.sortedWith { left, right ->
                collator.compare(left.name, right.name).takeUnless { it == 0 }
                    ?: left.id.compareTo(right.id)
            }.map { CharacterRanking(it.id, it.name, null) }
        }
        val selected = repository.headsByIds(headIds)
        val selectedEmbedding = selected
            .takeIf { it.size == headIds.size && it.isNotEmpty() }
            ?.map { it.embedding.toFloatArray() }
            ?.takeIf { embeddings -> embeddings.all(FloatArray::isUsableEmbedding) }
            ?.let(VectorMath::mergeCcip)
        return characters.map { character ->
            val distance = selectedEmbedding?.let { selectedVector ->
                character.mergedEmbedding
                    ?.takeIf { it.size == selectedVector.size && it.isUsableEmbedding() }
                    ?.let { VectorMath.ccipDistance(selectedVector, it) }
                    ?.takeIf(Float::isFinite)
            }
            RankedCharacter(
                ranking = CharacterRanking(
                    characterId = character.id,
                    name = character.name,
                    matchPercentage = distance?.let(VectorMath::ccipMatchPercentage),
                ),
                distance = distance,
            )
        }.sortedWith { left, right ->
            when {
                left.distance != null && right.distance == null -> -1
                left.distance == null && right.distance != null -> 1
                left.distance != null && right.distance != null && left.distance != right.distance ->
                    left.distance.compareTo(right.distance)
                else -> collator.compare(left.ranking.name, right.ranking.name)
                    .takeUnless { it == 0 }
                    ?: left.ranking.characterId.compareTo(right.ranking.characterId)
            }
        }.map(RankedCharacter::ranking)
    }

    private suspend fun expectedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): List<DetectedHead>? {
        val heads = repository.headsByIds(expectedAssignments.keys)
        if (heads.size != expectedAssignments.size) return null
        return heads.takeIf { current ->
            current.all { head -> expectedAssignments[head.id] == head.state() }
        }
    }

    private suspend fun aggregateUpdatesAfterAssignment(
        selected: List<DetectedHead>,
        affectedCharacterIds: Set<Long>,
        targetCharacterId: Long?,
    ): List<CharacterAggregateUpdate> {
        if (affectedCharacterIds.isEmpty()) return emptyList()
        return affectedCharacterIds.map { characterId ->
            val current = repository.headsForCharacter(characterId)
            val currentIds = current.mapTo(mutableSetOf(), DetectedHead::id)
            val remaining = current.filterNot { head -> selected.any { it.id == head.id } }
            val updated = if (characterId == targetCharacterId) {
                remaining + selected
            } else {
                remaining
            }
            CharacterAggregateUpdate(
                characterId = characterId,
                expectedHeadIds = currentIds,
                aggregate = aggregate(updated),
            )
        }
    }

    private suspend fun aggregate(members: List<DetectedHead>): CharacterAggregate? {
        if (members.isEmpty()) return null
        require(members.all { it.embedding.size == EMBEDDING_DIMENSION }) {
            "Every embedding must contain $EMBEDDING_DIMENSION values"
        }
        inference.prepare()
        val embeddings = members.map { it.embedding.toFloatArray() }
        val distances = inference.pairwiseDistances(embeddings)
        val representative = members[VectorMath.medoidIndex(members.indices.toList(), distances)]
        return CharacterAggregate(
            mergedEmbedding = VectorMath.mergeCcip(embeddings),
            representativePhotoId = representative.photoId,
            representativeHeadId = representative.id,
        )
    }

    private suspend fun manualGroup(
        id: String,
        members: List<DetectedHead>,
        displayOrder: Int,
    ): UnresolvedGroupReplacement {
        val aggregate = requireNotNull(aggregate(members))
        return UnresolvedGroupReplacement(
            id = id,
            isManual = true,
            headIds = membersFarthestFromCenter(members, aggregate.mergedEmbedding)
                .map(DetectedHead::id),
            representativeHeadId = aggregate.representativeHeadId,
            mergedEmbedding = aggregate.mergedEmbedding,
            recommendedCharacterId = null,
            matchPercentage = null,
            displayOrder = displayOrder,
        )
    }

    private suspend fun refreshReviewAfter(
        result: CharacterMutationResult,
    ): CharacterMutationResult {
        if (result !is CharacterMutationResult.Changed) return result
        return try {
            reviewRefresher.refresh()
            result
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            CharacterMutationResult.ChangedWithReviewRefreshFailure(
                changedHeadIds = result.changedHeadIds,
                characterId = result.characterId,
                message = error.message ?: error.javaClass.simpleName,
            )
        }
    }

    private fun DetectedHead.state() = CharacterHeadState(characterId, unresolvedGroupId)

    private data class RankedCharacter(
        val ranking: CharacterRanking,
        val distance: Float?,
    )

    private companion object {
        const val EMBEDDING_DIMENSION = 768
    }
}

private fun FloatArray.isUsableEmbedding(): Boolean =
    size == 768 && all(Float::isFinite) && VectorMath.l2Norm(this) > Float.MIN_VALUE

private fun String.normalizedName(): String = Normalizer
    .normalize(this, Normalizer.Form.NFD)
    .replace(COMBINING_MARKS, "")
    .lowercase(Locale.ROOT)

private val COMBINING_MARKS = "\\p{M}+".toRegex()
