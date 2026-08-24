package com.stratocanvas.animekit.core.domain

import kotlinx.coroutines.flow.Flow

enum class AnalysisRunState {
    Queued,
    Running,
    Retrying,
    Completed,
    Failed,
    Cancelled,
}

enum class AnalysisFailureKind {
    SourceAccess,
    SourceMissing,
    Decode,
    ModelPreparation,
    ModelIntegrity,
    Contract,
    Worker,
}

data class AnalysisRun(
    val id: String,
    val revision: String,
    val state: AnalysisRunState,
    val createdAtMillis: Long,
    val startedAtMillis: Long?,
    val finishedAtMillis: Long?,
    val totalPhotos: Int,
    val succeededPhotos: Int,
    val failedPhotos: Int,
    val currentPhotoId: String?,
    val lastFailureKind: AnalysisFailureKind?,
    val lastError: String?,
    val affectedCharacterIds: Set<Long>,
) {
    val processedPhotos: Int
        get() = succeededPhotos + failedPhotos

    val progressFraction: Float
        get() = when {
            totalPhotos > 0 -> processedPhotos.toFloat() / totalPhotos
            state == AnalysisRunState.Completed -> 1f
            else -> 0f
        }

    val isActive: Boolean
        get() = state == AnalysisRunState.Queued ||
            state == AnalysisRunState.Running ||
            state == AnalysisRunState.Retrying

    val isTerminal: Boolean
        get() = !isActive
}

sealed interface AnalysisStatus {
    data object Idle : AnalysisStatus
    data class Current(val run: AnalysisRun) : AnalysisStatus
}

data class AnalysisCandidate(
    val photo: PhotoAsset,
    val revision: String,
    val sourceModifiedMillis: Long?,
)

data class CharacterCandidate(
    val id: Long,
    val mergedEmbedding: FloatArray,
)

data class CharacterAggregate(
    val mergedEmbedding: FloatArray,
    val representativePhotoId: String,
    val representativeHeadId: String,
)

data class DuplicateFingerprint(
    val word0: Long,
    val word1: Long,
    val word2: Long,
    val word3: Long,
) {
    val words: LongArray
        get() = longArrayOf(word0, word1, word2, word3)

    companion object {
        fun fromWords(words: LongArray): DuplicateFingerprint {
            require(words.size == WORD_COUNT) { "PDQ fingerprint must contain $WORD_COUNT words" }
            return DuplicateFingerprint(words[0], words[1], words[2], words[3])
        }

        private const val WORD_COUNT = 4
    }
}

data class DuplicatePhotoHash(
    val photo: PhotoAsset,
    val fingerprint: DuplicateFingerprint,
    val quality: Int,
) {
    init {
        require(quality in MINIMUM_QUALITY..MAXIMUM_QUALITY) {
            "PDQ quality must be between $MINIMUM_QUALITY and $MAXIMUM_QUALITY"
        }
    }

    private companion object {
        const val MINIMUM_QUALITY = 0
        const val MAXIMUM_QUALITY = 100
    }
}

data class DuplicateGroupReplacement(
    val id: String,
    val photoIds: List<String>,
    val recommendedKeeperId: String,
    val minimumSimilarity: Float,
    val groupingVersion: String = DuplicateScanContract.PERSISTENCE_VERSION,
    val groupPosition: Int,
) {
    init {
        require(id.isNotBlank()) { "Duplicate group ID must not be blank" }
        require(photoIds.size >= 2 && photoIds.distinct().size == photoIds.size) {
            "Duplicate group must contain at least two distinct photos"
        }
        require(recommendedKeeperId in photoIds) {
            "Recommended keeper must belong to its duplicate group"
        }
        require(groupingVersion.isNotBlank()) { "Grouping version must not be blank" }
        require(groupPosition >= 0) { "Group position must not be negative" }
        require(minimumSimilarity in 0f..1f) { "Minimum similarity must be between 0 and 1" }
    }
}

class PhotoUnavailableDuringAnalysisException(photoId: String) :
    IllegalStateException("Photo became unavailable during analysis: $photoId")

interface AnalysisRepository : UnresolvedReviewRepository {
    val latestAnalysisRun: Flow<AnalysisRun?>

    suspend fun beginOrResumeRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun

    suspend fun requestAnalysisRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun

    suspend fun requestReanalysisRun(
        photoId: String,
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): ReanalysisRequestResult

    suspend fun run(runId: String): AnalysisRun?

    suspend fun claimNextPhoto(runId: String, startedAtMillis: Long): AnalysisCandidate?

    suspend fun checkpointSuccess(
        runId: String,
        photoId: String,
        heads: List<DetectedHead>,
    )

    suspend fun checkpointFailure(
        runId: String,
        photoId: String,
        kind: AnalysisFailureKind,
        message: String,
    )

    suspend fun markRunRetrying(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
    )

    suspend fun completeRun(runId: String, finishedAtMillis: Long)

    suspend fun failRun(
        runId: String,
        kind: AnalysisFailureKind,
        message: String,
        finishedAtMillis: Long,
    )

    suspend fun cancelRun(runId: String, finishedAtMillis: Long)

    suspend fun nearestCharacters(embedding: FloatArray, count: Int): List<CharacterCandidate>

    suspend fun characterIdMatchingLabel(label: String): Long?

    suspend fun headsForCharacter(characterId: Long): List<DetectedHead>

    suspend fun updateCharacterAggregate(characterId: Long, aggregate: CharacterAggregate?)

    override suspend fun unresolvedHeads(): List<DetectedHead>

    suspend fun replaceUnresolvedGroups(assignments: Map<String, String>)

    suspend fun assignUnresolvedGroup(
        groupId: String,
        characterId: Long,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        updatedAtMillis: Long,
    )

    suspend fun createCharacterFromUnresolvedGroup(
        groupId: String,
        label: String,
        expectedHeadIds: Set<String>,
        aggregate: CharacterAggregate,
        createdAtMillis: Long,
    ): Long
}

interface AnimeKitDataRepository :
    AnimeKitRepository,
    AnalysisRepository,
    AlbumsRepository,
    CharacterOrganizationRepository,
    PhotoViewerRepository,
    DuplicateScanRepository,
    CharacterDataRepository
