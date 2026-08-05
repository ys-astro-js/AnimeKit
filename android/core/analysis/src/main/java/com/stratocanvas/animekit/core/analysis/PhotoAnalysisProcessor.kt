package com.stratocanvas.animekit.core.analysis

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import com.stratocanvas.animekit.core.domain.AnalysisFailureKind
import com.stratocanvas.animekit.core.domain.AnalysisRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAggregate
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.PhotoUnavailableDuringAnalysisException
import com.stratocanvas.animekit.core.ml.BackendPreparationException
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.InferenceException
import com.stratocanvas.animekit.core.ml.InvalidEmbeddingDimensionException
import com.stratocanvas.animekit.core.ml.InvalidImageInputException
import com.stratocanvas.animekit.core.ml.InvalidModelOutputException
import com.stratocanvas.animekit.core.ml.ClusterHead
import com.stratocanvas.animekit.core.ml.MlContract
import com.stratocanvas.animekit.core.ml.OpticsXiClusterer
import com.stratocanvas.animekit.core.ml.ModelIntegrityException
import com.stratocanvas.animekit.core.ml.DuplicateImageAsset
import com.stratocanvas.animekit.core.ml.DuplicateImageDetector
import com.stratocanvas.animekit.core.ml.PdqHash
import com.stratocanvas.animekit.core.ml.PdqHashValue
import com.stratocanvas.animekit.core.ml.PdqHasher
import com.stratocanvas.animekit.core.ml.PdqPhotoHash
import com.stratocanvas.animekit.core.ml.VectorMath
import java.io.FileNotFoundException
import java.io.IOException
import java.time.Clock
import java.util.UUID
import kotlinx.coroutines.CancellationException

sealed interface AnalysisProcessorOutcome {
    data class Completed(val run: AnalysisRun) : AnalysisProcessorOutcome
    data class RetryableFailure(
        val kind: AnalysisFailureKind,
        val message: String,
        val cause: Throwable,
    ) : AnalysisProcessorOutcome

    data class PermanentFailure(
        val kind: AnalysisFailureKind,
        val message: String,
        val cause: Throwable,
    ) : AnalysisProcessorOutcome
}

class PhotoAnalysisProcessor(
    private val repository: AnalysisRepository,
    private val inference: InferenceEngine,
    private val imageDecoder: AnalysisImageDecoder,
    private val clock: Clock = Clock.systemUTC(),
    private val headId: () -> String = { UUID.randomUUID().toString() },
    private val unresolvedClusterer: OpticsXiClusterer = OpticsXiClusterer(),
    private val duplicateHasher: PhotoDuplicateHasher = PhotoDuplicateHasher(PdqHasher::hash),
) {
    suspend fun process(
        runId: String,
        onProgress: suspend (AnalysisRun) -> Unit = {},
    ): AnalysisProcessorOutcome {
        return try {
            val initialRun = repository.beginOrResumeRun(
                runId = runId,
                revision = MlContract.ANALYSIS_REVISION,
                createdAtMillis = clock.millis(),
            )
            onProgress(initialRun)
            if (initialRun.state == AnalysisRunState.Completed) {
                return AnalysisProcessorOutcome.Completed(initialRun)
            }
            inference.prepare()
            refreshCharacterAggregates(runId)
            while (true) {
                val candidate = repository.claimNextPhoto(runId, clock.millis()) ?: break
                if (processCandidate(runId, candidate.photo.id, candidate.photo.contentUri)) {
                    refreshCharacterAggregates(runId)
                }
                repository.run(runId)?.let { onProgress(it) }
            }
            refreshUnresolvedGroups()
            refreshDuplicateGroups()
            repository.completeRun(runId, clock.millis())
            val completed = requireNotNull(repository.run(runId))
            onProgress(completed)
            AnalysisProcessorOutcome.Completed(completed)
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            error.toProcessorOutcome()
        }
    }

    private suspend fun refreshDuplicateGroups() {
        repository.replaceDuplicateGroups(
            DuplicateGroupPlanner.plan(repository.availableDuplicatePhotoHashes()),
        )
    }

    private suspend fun refreshUnresolvedGroups() {
        val heads = repository.unresolvedHeads().sortedBy(DetectedHead::id)
        if (heads.isEmpty()) {
            repository.replaceUnresolvedGroups(emptyMap())
            return
        }
        val distances = inference.pairwiseDistances(
            heads.map { head -> head.embedding.toFloatArray() },
        )
        val clusters = unresolvedClusterer.cluster(
            heads = heads.map { head -> ClusterHead(head.id, head.embedding.toFloatArray()) },
            distances = distances,
        )
        repository.replaceUnresolvedGroups(
            clusters.flatMap { cluster ->
                cluster.headIds.map { headId -> headId to cluster.representativeHeadId }
            }.toMap(),
        )
    }

    private suspend fun processCandidate(
        runId: String,
        photoId: String,
        contentUri: String,
    ): Boolean {
        var bitmap: Bitmap? = null
        return try {
            val decodedBitmap = imageDecoder.decode(contentUri)
            bitmap = decodedBitmap
            val duplicateHash = duplicateHasher.hash(decodedBitmap)
            val heads = inferForPhoto { inference.detectHeads(decodedBitmap) }.map { detection ->
                val embedding = inferForPhoto {
                    inference.extractEmbedding(decodedBitmap, detection.box)
                }
                val characterId = matchCharacter(embedding)
                DetectedHead(
                    id = headId(),
                    photoId = photoId,
                    characterId = characterId,
                    left = detection.box.minX,
                    top = detection.box.minY,
                    right = detection.box.maxX,
                    bottom = detection.box.maxY,
                    confidence = detection.confidence,
                    embedding = embedding.toList(),
                )
            }
            repository.checkpointSuccess(
                runId = runId,
                photoId = photoId,
                heads = heads,
                duplicateFingerprint = DuplicateFingerprint.fromWords(duplicateHash.hash.words),
                duplicateHashQuality = duplicateHash.quality,
            )
            true
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            val failure = error.photoFailureOrNull() ?: throw error
            repository.checkpointFailure(runId, photoId, failure.first, failure.second)
            false
        } finally {
            bitmap?.recycle()
        }
    }

    private suspend fun matchCharacter(embedding: FloatArray): Long? {
        val candidates = repository.nearestCharacters(embedding, NEAREST_CHARACTER_COUNT)
        if (candidates.isEmpty()) return null
        val distances = inferForPhoto {
            inference.pairwiseDistances(
                listOf(embedding) + candidates.map { it.mergedEmbedding },
            )
        }
        val bestIndex = candidates.indices.minWithOrNull(
            compareBy<Int> { distances[0, it + 1] }.thenBy { candidates[it].id },
        ) ?: return null
        return candidates[bestIndex].id.takeIf {
            distances[0, bestIndex + 1] <= MlContract.CCIP_THRESHOLD
        }
    }

    private suspend fun refreshCharacterAggregates(runId: String) {
        val run = requireNotNull(repository.run(runId))
        run.affectedCharacterIds.sorted().forEach { characterId ->
            val members = repository.headsForCharacter(characterId)
            if (members.isEmpty()) {
                repository.updateCharacterAggregate(characterId, null)
            } else {
                val embeddings = members.map { it.embedding.toFloatArray() }
                val distances = inference.pairwiseDistances(embeddings)
                val medoidIndex = VectorMath.medoidIndex(members.indices.toList(), distances)
                val medoid = members[medoidIndex]
                repository.updateCharacterAggregate(
                    characterId,
                    CharacterAggregate(
                        mergedEmbedding = VectorMath.mergeCcip(embeddings),
                        representativePhotoId = medoid.photoId,
                        representativeHeadId = medoid.id,
                    ),
                )
            }
        }
    }

    private fun Exception.photoFailureOrNull(): Pair<AnalysisFailureKind, String>? = when (this) {
        is PhotoInferenceException -> inferenceCause.toPhotoFailure()
        is PhotoUnavailableDuringAnalysisException ->
            AnalysisFailureKind.SourceMissing to diagnosticMessage()
        is InferenceException -> toPhotoFailure()
        is SecurityException -> AnalysisFailureKind.SourceAccess to diagnosticMessage()
        is FileNotFoundException -> AnalysisFailureKind.SourceMissing to diagnosticMessage()
        is ImageDecoder.DecodeException,
        is IOException,
        is InvalidImageInputException,
        -> AnalysisFailureKind.Decode to diagnosticMessage()
        else -> null
    }

    private fun Exception.toPhotoFailure(): Pair<AnalysisFailureKind, String> = when {
        hasCause<ModelIntegrityException>() ->
            AnalysisFailureKind.ModelIntegrity to diagnosticMessage()
        this is InvalidModelOutputException || this is InvalidEmbeddingDimensionException ->
            AnalysisFailureKind.Contract to diagnosticMessage()
        this is InvalidImageInputException -> AnalysisFailureKind.Decode to diagnosticMessage()
        this is InferenceException -> AnalysisFailureKind.ModelPreparation to diagnosticMessage()
        else -> AnalysisFailureKind.Worker to diagnosticMessage()
    }

    private suspend fun <T> inferForPhoto(block: suspend () -> T): T = try {
        block()
    } catch (cancellation: CancellationException) {
        throw cancellation
    } catch (error: Exception) {
        throw PhotoInferenceException(error)
    }

    private fun Exception.toProcessorOutcome(): AnalysisProcessorOutcome {
        val message = diagnosticMessage()
        return when {
            hasCause<ModelIntegrityException>() -> AnalysisProcessorOutcome.PermanentFailure(
                AnalysisFailureKind.ModelIntegrity,
                message,
                this,
            )
            this is InvalidModelOutputException || this is InvalidEmbeddingDimensionException ->
                AnalysisProcessorOutcome.PermanentFailure(
                    AnalysisFailureKind.Contract,
                    message,
                    this,
                )
            this is BackendPreparationException || this is InferenceException ->
                AnalysisProcessorOutcome.RetryableFailure(
                    AnalysisFailureKind.ModelPreparation,
                    message,
                    this,
                )
            else -> AnalysisProcessorOutcome.RetryableFailure(
                AnalysisFailureKind.Worker,
                message,
                this,
            )
        }
    }

    private inline fun <reified T : Throwable> Throwable.hasCause(): Boolean {
        var current: Throwable? = this
        while (current != null) {
            if (current is T) return true
            current = current.cause
        }
        return false
    }

    private fun Throwable.diagnosticMessage(): String = message ?: javaClass.simpleName

    private companion object {
        const val NEAREST_CHARACTER_COUNT = 5
    }
}

fun interface PhotoDuplicateHasher {
    fun hash(bitmap: Bitmap): PdqHashValue
}

internal object DuplicateGroupPlanner {
    fun plan(hashes: List<DuplicatePhotoHash>): List<DuplicateGroupReplacement> {
        val recordsByPhotoId = hashes.associateBy { record -> record.photo.id }
        return DuplicateImageDetector.groups(
            hashes.map { record ->
                PdqPhotoHash(
                    imageId = record.photo.id,
                    hash = PdqHash(record.fingerprint.words),
                    quality = record.quality,
                )
            },
        ).map { group ->
            val photos = group.imageIds.map { photoId ->
                requireNotNull(recordsByPhotoId[photoId])
            }
            val keeperId = requireNotNull(
                DuplicateImageDetector.recommendedKeeper(
                    photos.map { record ->
                        DuplicateImageAsset(
                            imageId = record.photo.id,
                            pixelWidth = record.photo.width ?: 0,
                            pixelHeight = record.photo.height ?: 0,
                            creationTimeMillis = record.photo.dateAddedMillis,
                        )
                    },
                ),
            )
            DuplicateGroupReplacement(
                id = group.id,
                photoIds = group.imageIds,
                recommendedKeeperId = keeperId,
            )
        }
    }
}

private class PhotoInferenceException(
    val inferenceCause: Exception,
) : Exception(inferenceCause.message, inferenceCause)
