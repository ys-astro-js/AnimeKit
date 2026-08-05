package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.VectorMath
import java.time.Clock

class CharacterAssignmentService(
    private val repository: AnalysisRepository,
    private val inference: InferenceEngine,
    private val clock: Clock = Clock.systemUTC(),
) {
    suspend fun createCharacter(groupId: String, label: String): Long {
        repository.characterIdMatchingLabel(label)?.let { existingCharacterId ->
            assignToCharacter(groupId, existingCharacterId)
            return existingCharacterId
        }
        val members = unresolvedGroupMembers(groupId)
        inference.prepare()
        val aggregate = aggregate(members)
        return repository.createCharacterFromUnresolvedGroup(
            groupId = groupId,
            label = label,
            expectedHeadIds = members.mapTo(mutableSetOf(), DetectedHead::id),
            aggregate = aggregate,
            createdAtMillis = clock.millis(),
        )
    }

    suspend fun assignToCharacter(groupId: String, characterId: Long) {
        val unresolvedMembers = unresolvedGroupMembers(groupId)
        val allMembers = repository.headsForCharacter(characterId) + unresolvedMembers
        inference.prepare()
        repository.assignUnresolvedGroup(
            groupId = groupId,
            characterId = characterId,
            expectedHeadIds = unresolvedMembers.mapTo(mutableSetOf(), DetectedHead::id),
            aggregate = aggregate(allMembers),
            updatedAtMillis = clock.millis(),
        )
    }

    private suspend fun unresolvedGroupMembers(groupId: String): List<DetectedHead> {
        require(groupId.isNotBlank()) { "Unresolved group ID must not be blank" }
        return repository.unresolvedHeads()
            .filter { head -> head.unresolvedGroupId == groupId }
            .also { heads -> require(heads.isNotEmpty()) { "Unknown unresolved group: $groupId" } }
    }

    private suspend fun aggregate(members: List<DetectedHead>): CharacterAggregate {
        val embeddings = members.map { head -> head.embedding.toFloatArray() }
        val distances = inference.pairwiseDistances(embeddings)
        val representative = members[VectorMath.medoidIndex(members.indices.toList(), distances)]
        return CharacterAggregate(
            mergedEmbedding = VectorMath.mergeCcip(embeddings),
            representativePhotoId = representative.photoId,
            representativeHeadId = representative.id,
        )
    }
}
