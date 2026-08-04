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
)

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

interface AnalysisRepository {
    val latestAnalysisRun: Flow<AnalysisRun?>

    suspend fun beginOrResumeRun(
        runId: String,
        revision: String,
        createdAtMillis: Long,
    ): AnalysisRun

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

    suspend fun headsForCharacter(characterId: Long): List<DetectedHead>

    suspend fun updateCharacterAggregate(characterId: Long, aggregate: CharacterAggregate?)
}

interface AnimeKitDataRepository : AnimeKitRepository, AnalysisRepository
