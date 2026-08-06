package com.stratocanvas.animekit.core.domain

sealed interface CharacterMutationResult {
    data class Changed(
        val changedHeadIds: Set<String> = emptySet(),
        val characterId: Long? = null,
    ) : CharacterMutationResult

    data object Unchanged : CharacterMutationResult

    data object Stale : CharacterMutationResult

    data class ChangedWithReviewRefreshFailure(
        val changedHeadIds: Set<String>,
        val characterId: Long? = null,
        val message: String,
    ) : CharacterMutationResult
}

data class CharacterHeadState(
    val characterId: Long?,
    val unresolvedGroupId: String?,
)

enum class CharacterSortOrder {
    Similarity,
    Alphabetical,
}

data class CharacterRanking(
    val characterId: Long,
    val name: String,
    val matchPercentage: Int?,
)

interface CharacterOrganization {
    suspend fun headStates(headIds: Set<String>): Map<String, CharacterHeadState>

    suspend fun hasUnresolvedHeads(): Boolean

    suspend fun unresolvedGroupHeadIds(groupId: String): Set<String>

    suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
    ): CharacterMutationResult

    suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult

    suspend fun renameCharacter(characterId: Long, name: String): CharacterMutationResult

    suspend fun deleteCharacter(characterId: Long): CharacterMutationResult

    suspend fun mergeUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
    ): CharacterMutationResult

    suspend fun splitUnresolvedGroup(
        groupId: String,
        selectedHeadIds: Set<String>,
        expectedHeadIds: Set<String>,
    ): CharacterMutationResult

    suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult

    suspend fun rankCharacters(
        headIds: Set<String>,
        order: CharacterSortOrder,
    ): List<CharacterRanking>
}

data class CharacterOrganizationRecord(
    val id: Long,
    val name: String,
    val mergedEmbedding: FloatArray?,
)

data class CharacterAggregateUpdate(
    val characterId: Long,
    val expectedHeadIds: Set<String>,
    val aggregate: CharacterAggregate?,
)

data class UnresolvedGroupReplacement(
    val id: String,
    val isManual: Boolean,
    val headIds: List<String>,
    val representativeHeadId: String,
    val mergedEmbedding: FloatArray,
    val recommendedCharacterId: Long?,
    val matchPercentage: Int?,
    val displayOrder: Int,
)

class CharacterNameConflictException(name: String) :
    IllegalArgumentException("A character with the same name already exists: $name")

interface UnresolvedReviewRepository {
    suspend fun organizationCharacters(): List<CharacterOrganizationRecord>

    suspend fun unresolvedHeads(): List<DetectedHead>

    suspend fun manualUnresolvedGroupIds(): Set<String>

    suspend fun replaceUnresolvedGroupMetadata(groups: List<UnresolvedGroupReplacement>)
}

interface CharacterOrganizationRepository : UnresolvedReviewRepository {
    suspend fun headsByIds(headIds: Set<String>): List<DetectedHead>

    suspend fun headsForCharacter(characterId: Long): List<DetectedHead>

    suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
        aggregateUpdates: List<CharacterAggregateUpdate>,
        updatedAtMillis: Long,
    ): CharacterMutationResult

    suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
        sourceAggregateUpdates: List<CharacterAggregateUpdate>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): CharacterMutationResult

    suspend fun renameCharacter(
        characterId: Long,
        name: String,
        updatedAtMillis: Long,
    ): CharacterMutationResult

    suspend fun deleteCharacter(characterId: Long): CharacterMutationResult

    suspend fun replaceManualUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
        replacements: List<UnresolvedGroupReplacement>,
    ): CharacterMutationResult

    suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult
}
