package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.CharacterOrganizationRecord
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.UnresolvedGroupReplacement
import com.stratocanvas.animekit.core.domain.UnresolvedReviewRepository
import com.stratocanvas.animekit.core.ml.ClusterHead
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.MlContract
import com.stratocanvas.animekit.core.ml.OpticsXiClusterer
import com.stratocanvas.animekit.core.ml.VectorMath

class UnresolvedReviewRefresher(
    private val repository: UnresolvedReviewRepository,
    private val inference: InferenceEngine,
    private val clusterer: OpticsXiClusterer = OpticsXiClusterer(),
) {
    suspend fun refresh() {
        val heads = repository.unresolvedHeads().sortedBy(DetectedHead::id)
        if (heads.isEmpty()) {
            repository.replaceUnresolvedGroupMetadata(emptyList())
            return
        }
        inference.prepare()
        val manualGroupIds = repository.manualUnresolvedGroupIds()
        val automaticHeads = heads.filter { head -> head.unresolvedGroupId !in manualGroupIds }
        val automaticGroups = automaticGroups(automaticHeads)
        val manualGroups = heads
            .filter { head -> head.unresolvedGroupId in manualGroupIds }
            .groupBy { head -> requireNotNull(head.unresolvedGroupId) }
            .toSortedMap()
            .map { (groupId, members) -> makeGroup(groupId, isManual = true, members) }
        val characters = repository.organizationCharacters()
        val recommended = (automaticGroups + manualGroups).map { group ->
            group.withRecommendation(characters)
        }
        val merged = mergeAutomaticGroupsWithSameRecommendation(recommended).map { group ->
            group.withRecommendation(characters)
        }
        val ordered = suggestionsFirstBySimilarity(merged)
        repository.replaceUnresolvedGroupMetadata(
            ordered.mapIndexed { index, group -> group.toReplacement(index) },
        )
    }

    private suspend fun automaticGroups(heads: List<DetectedHead>): List<PlannedGroup> {
        if (heads.isEmpty()) return emptyList()
        val distances = inference.pairwiseDistances(
            heads.map { head -> head.embedding.toFloatArray() },
        )
        val headsById = heads.associateBy(DetectedHead::id)
        return clusterer.cluster(
            heads = heads.map { head -> ClusterHead(head.id, head.embedding.toFloatArray()) },
            distances = distances,
        ).map { cluster ->
            val members = cluster.headIds.map(headsById::getValue)
            PlannedGroup(
                id = cluster.representativeHeadId,
                isManual = false,
                members = members,
                representativeHeadId = cluster.representativeHeadId,
                mergedEmbedding = cluster.mergedEmbedding,
            )
        }
    }

    private suspend fun makeGroup(
        id: String,
        isManual: Boolean,
        members: List<DetectedHead>,
    ): PlannedGroup {
        require(members.isNotEmpty()) { "Unresolved group must contain heads" }
        val embeddings = members.map { head -> head.embedding.toFloatArray() }
        val representative = if (members.size == 1) {
            members.single()
        } else {
            val distances = inference.pairwiseDistances(embeddings)
            members[VectorMath.medoidIndex(members.indices.toList(), distances)]
        }
        return PlannedGroup(
            id = id,
            isManual = isManual,
            members = members,
            representativeHeadId = representative.id,
            mergedEmbedding = VectorMath.mergeCcip(embeddings),
        )
    }

    private suspend fun mergeAutomaticGroupsWithSameRecommendation(
        groups: List<PlannedGroup>,
    ): List<PlannedGroup> {
        val automaticByCharacterId = groups
            .filter { group -> !group.isManual && group.recommendedCharacterId != null }
            .groupBy { group -> requireNotNull(group.recommendedCharacterId) }
        val emittedCharacterIds = mutableSetOf<Long>()
        return buildList {
            groups.forEach { group ->
                val characterId = group.recommendedCharacterId
                if (group.isManual || characterId == null) {
                    add(group)
                } else if (emittedCharacterIds.add(characterId)) {
                    val matching = automaticByCharacterId.getValue(characterId)
                    if (matching.size == 1) {
                        add(group)
                    } else {
                        add(
                            makeGroup(
                                id = matching.first().id,
                                isManual = false,
                                members = matching.flatMap(PlannedGroup::members),
                            ),
                        )
                    }
                }
            }
        }
    }

    private fun suggestionsFirstBySimilarity(groups: List<PlannedGroup>): List<PlannedGroup> {
        val suggestions = groups.filter { group -> group.recommendedCharacterId != null }
        val remaining = groups.filter { group -> group.recommendedCharacterId == null }.toMutableList()
        if (remaining.isEmpty()) return suggestions
        val ordered = mutableListOf(remaining.removeAt(0))
        while (remaining.isNotEmpty()) {
            val current = ordered.last()
            val nearestIndex = remaining.indices.minWithOrNull(
                compareBy<Int> { index -> current.distanceTo(remaining[index]) }.thenBy { it },
            ) ?: error("Non-empty unresolved groups did not produce a nearest group")
            ordered += remaining.removeAt(nearestIndex)
        }
        return suggestions + ordered
    }

    private fun PlannedGroup.withRecommendation(
        characters: List<CharacterOrganizationRecord>,
    ): PlannedGroup {
        if (!mergedEmbedding.hasUsableEmbedding()) return copy(
            recommendedCharacterId = null,
            matchPercentage = null,
        )
        val nearest = characters.mapNotNull { character ->
            val embedding = character.mergedEmbedding
                ?.takeIf { it.size == mergedEmbedding.size && it.hasUsableEmbedding() }
                ?: return@mapNotNull null
            val distance = VectorMath.ccipDistance(mergedEmbedding, embedding)
            if (distance.isFinite()) CharacterDistance(character.id, distance) else null
        }.minWithOrNull(
            compareBy<CharacterDistance>(CharacterDistance::distance)
                .thenBy(CharacterDistance::characterId),
        )
        return if (nearest != null && nearest.distance <= MlContract.CCIP_THRESHOLD) {
            copy(
                recommendedCharacterId = nearest.characterId,
                matchPercentage = VectorMath.ccipMatchPercentage(nearest.distance),
            )
        } else {
            copy(recommendedCharacterId = null, matchPercentage = null)
        }
    }

    private fun PlannedGroup.distanceTo(other: PlannedGroup): Float {
        if (mergedEmbedding.size != other.mergedEmbedding.size ||
            !mergedEmbedding.hasUsableEmbedding() ||
            !other.mergedEmbedding.hasUsableEmbedding()
        ) {
            return Float.POSITIVE_INFINITY
        }
        return VectorMath.ccipDistance(mergedEmbedding, other.mergedEmbedding)
            .takeIf(Float::isFinite) ?: Float.POSITIVE_INFINITY
    }

    private fun PlannedGroup.toReplacement(displayOrder: Int): UnresolvedGroupReplacement =
        UnresolvedGroupReplacement(
            id = id,
            isManual = isManual,
            headIds = membersFarthestFromCenter(members, mergedEmbedding).map(DetectedHead::id),
            representativeHeadId = representativeHeadId,
            mergedEmbedding = mergedEmbedding,
            recommendedCharacterId = recommendedCharacterId,
            matchPercentage = matchPercentage,
            displayOrder = displayOrder,
        )

    private fun FloatArray.hasUsableEmbedding(): Boolean =
        size == MlContract.EMBEDDING_DIMENSIONS && all(Float::isFinite) &&
            VectorMath.l2Norm(this) > Float.MIN_VALUE

    private data class PlannedGroup(
        val id: String,
        val isManual: Boolean,
        val members: List<DetectedHead>,
        val representativeHeadId: String,
        val mergedEmbedding: FloatArray,
        val recommendedCharacterId: Long? = null,
        val matchPercentage: Int? = null,
    )

    private data class CharacterDistance(
        val characterId: Long,
        val distance: Float,
    )
}

internal fun membersFarthestFromCenter(
    members: List<DetectedHead>,
    centerEmbedding: FloatArray,
): List<DetectedHead> = members.withIndex()
    .sortedWith(
        compareByDescending<IndexedValue<DetectedHead>> { (_, member) ->
            member.embedding.toFloatArray()
                .takeIf { embedding -> embedding.size == centerEmbedding.size }
                ?.let { embedding -> VectorMath.ccipDistance(embedding, centerEmbedding) }
                ?.takeIf(Float::isFinite) ?: Float.NEGATIVE_INFINITY
        }.thenBy(IndexedValue<DetectedHead>::index),
    )
    .map(IndexedValue<DetectedHead>::value)
