package com.stratocanvas.animekit.core.ml

import android.graphics.Bitmap
import kotlinx.coroutines.flow.StateFlow

object MlContract {
    val ANALYSIS_REVISION: String = listOf(
        BuildConfig.ML_DETECTOR_SHA256,
        BuildConfig.ML_FEATURE_SHA256,
        BuildConfig.ML_METRICS_SHA256,
        "preprocess-1",
        "postprocess-1",
        "classification-1",
    ).joinToString(":")

    val EMBEDDING_MODEL_VERSION: String = BuildConfig.ML_EMBEDDING_MODEL_VERSION

    const val DETECTOR_SIZE = 640
    const val FEATURE_SIZE = 384
    const val EMBEDDING_DIMENSIONS = 768
    const val DETECTOR_CONFIDENCE = 0.368f
    const val DETECTOR_IOU = 0.7f
    const val HEAD_PADDING_RATIO = 0.1f
    const val CCIP_THRESHOLD = 0.17847511429108218f
    const val OPTICS_MAX_EPSILON = 0.1836453739562513f
    const val OPTICS_MINIMUM_SAMPLES = 5
    const val OPTICS_XI = 0.05f
}

data class NormalizedBox(
    val minX: Float,
    val minY: Float,
    val maxX: Float,
    val maxY: Float,
) {
    init {
        require(listOf(minX, minY, maxX, maxY).all(Float::isFinite))
        require(maxX > minX && maxY > minY)
    }

    fun padded(ratio: Float): NormalizedBox {
        require(ratio.isFinite() && ratio >= 0f)
        val width = maxX - minX
        val height = maxY - minY
        return NormalizedBox(
            minX = (minX - width * ratio).coerceAtLeast(0f),
            minY = (minY - height * ratio).coerceAtLeast(0f),
            maxX = (maxX + width * ratio).coerceAtMost(1f),
            maxY = (maxY + height * ratio).coerceAtMost(1f),
        )
    }
}

data class HeadDetectionResult(
    val box: NormalizedBox,
    val confidence: Float,
)

enum class InferenceModel {
    Detector,
    Feature,
    Metrics,
}

enum class InferenceBackend {
    QnnGpu,
    Cpu,
}

sealed interface BackendFallbackReason {
    val diagnostic: String

    data class QnnUnavailable(override val diagnostic: String) : BackendFallbackReason
    data class RegistrationFailed(override val diagnostic: String) : BackendFallbackReason
    data class GraphAllocationFailed(override val diagnostic: String) : BackendFallbackReason
    data class WarmupFailed(override val diagnostic: String) : BackendFallbackReason
}

data class ModelBackendStatus(
    val sha256: String,
    val backend: InferenceBackend,
    val fallbackReason: BackendFallbackReason? = null,
)

sealed interface InferenceBackendStatus {
    data object NotPrepared : InferenceBackendStatus
    data object Preparing : InferenceBackendStatus
    data class Ready(
        val models: Map<InferenceModel, ModelBackendStatus>,
        val diagnosticMessages: List<String>,
    ) : InferenceBackendStatus

    data class Failed(val error: BackendPreparationException) : InferenceBackendStatus
}

sealed class InferenceException(message: String, cause: Throwable? = null) : Exception(message, cause)

class ModelIntegrityException(message: String, cause: Throwable? = null) :
    InferenceException(message, cause)

class InvalidImageInputException(message: String) : InferenceException(message)

class InvalidModelOutputException(message: String, cause: Throwable? = null) :
    InferenceException(message, cause)

class InvalidEmbeddingDimensionException(val actual: Int) :
    InferenceException("Expected ${MlContract.EMBEDDING_DIMENSIONS} embedding values, found $actual")

class BackendPreparationException(message: String, cause: Throwable? = null) :
    InferenceException(message, cause)

interface InferenceEngine {
    suspend fun prepare()
    suspend fun detectHeads(image: Bitmap): List<HeadDetectionResult>
    suspend fun extractEmbedding(image: Bitmap, box: NormalizedBox): FloatArray
    suspend fun pairwiseDistances(embeddings: List<FloatArray>): DistanceMatrix
    val backendStatus: StateFlow<InferenceBackendStatus>
}
