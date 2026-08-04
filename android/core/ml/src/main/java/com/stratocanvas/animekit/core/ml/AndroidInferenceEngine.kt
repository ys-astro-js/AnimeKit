package com.stratocanvas.animekit.core.ml

import android.content.Context
import android.graphics.Bitmap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

class AndroidInferenceEngine internal constructor(
    private val modelAssetStore: ModelAssetStore,
    private val backendFactory: InferenceBackendFactory,
    private val backendPreference: BackendPreference = BackendPreference.QnnGpuWithCpuFallback,
) : InferenceEngine {
    constructor(context: Context) : this(
        AndroidModelAssetStore(context.applicationContext),
        OrtInferenceBackendFactory(),
    )

    private val prepareMutex = Mutex()
    private val mutableBackendStatus = MutableStateFlow<InferenceBackendStatus>(
        InferenceBackendStatus.NotPrepared,
    )
    override val backendStatus: StateFlow<InferenceBackendStatus> = mutableBackendStatus.asStateFlow()
    private var runners: Map<InferenceModel, ModelRunner>? = null

    override suspend fun prepare() {
        prepareMutex.withLock {
            when (val status = mutableBackendStatus.value) {
                is InferenceBackendStatus.Ready -> return
                is InferenceBackendStatus.Failed -> throw status.error
                InferenceBackendStatus.NotPrepared,
                InferenceBackendStatus.Preparing,
                -> Unit
            }
            mutableBackendStatus.value = InferenceBackendStatus.Preparing
            val preparedRunners = linkedMapOf<InferenceModel, ModelRunner>()
            try {
                val files = withContext(Dispatchers.IO) { modelAssetStore.prepareModels() }
                val statuses = linkedMapOf<InferenceModel, ModelBackendStatus>()
                modelSpecs.forEach { spec ->
                    val file = files[spec.model]
                        ?: throw ModelIntegrityException("Missing prepared model ${spec.fileName}")
                    val prepared = prepareModel(spec, file)
                    preparedRunners[spec.model] = prepared.runner
                    statuses[spec.model] = ModelBackendStatus(
                        sha256 = spec.sha256,
                        backend = prepared.backend,
                        fallbackReason = prepared.fallbackReason,
                    )
                }
                runners = preparedRunners
                mutableBackendStatus.value = InferenceBackendStatus.Ready(
                    models = statuses,
                    diagnosticMessages = statuses.values.mapNotNull { it.fallbackReason?.diagnostic },
                )
            } catch (cancellation: CancellationException) {
                preparedRunners.values.forEach(ModelRunner::close)
                runners = null
                mutableBackendStatus.value = InferenceBackendStatus.NotPrepared
                throw cancellation
            } catch (error: Exception) {
                preparedRunners.values.forEach(ModelRunner::close)
                runners = null
                val preparationError = error as? BackendPreparationException
                    ?: BackendPreparationException("Inference preparation failed", error)
                mutableBackendStatus.value = InferenceBackendStatus.Failed(preparationError)
                throw preparationError
            }
        }
    }

    override suspend fun detectHeads(image: Bitmap): List<HeadDetectionResult> {
        val spec = modelSpec(InferenceModel.Detector)
        val transformAndTensor = ImagePreprocessor.detectorTensor(image)
        val output = runner(InferenceModel.Detector).run(
            transformAndTensor.values,
            spec.warmupShape,
            spec.inputName,
            spec.outputName,
        )
        return YoloPostprocessor.nonMaximumSuppression(
            YoloPostprocessor.decode(output.values, output.shape, transformAndTensor.transform),
        ).mapNotNull { prediction ->
            val minX = (prediction.minX / transformAndTensor.transform.originalWidth).coerceAtLeast(0f)
            val minY = (prediction.minY / transformAndTensor.transform.originalHeight).coerceAtLeast(0f)
            val maxX = (prediction.maxX / transformAndTensor.transform.originalWidth).coerceAtMost(1f)
            val maxY = (prediction.maxY / transformAndTensor.transform.originalHeight).coerceAtMost(1f)
            if (maxX <= minX || maxY <= minY) null
            else HeadDetectionResult(
                NormalizedBox(minX, minY, maxX, maxY).padded(MlContract.HEAD_PADDING_RATIO),
                prediction.confidence,
            )
        }
    }

    override suspend fun extractEmbedding(image: Bitmap, box: NormalizedBox): FloatArray {
        val spec = modelSpec(InferenceModel.Feature)
        val output = runner(InferenceModel.Feature).run(
            ImagePreprocessor.featureTensor(image, box),
            spec.warmupShape,
            spec.inputName,
            spec.outputName,
        )
        if (output.values.size != MlContract.EMBEDDING_DIMENSIONS) {
            throw InvalidEmbeddingDimensionException(output.values.size)
        }
        if (output.values.any { !it.isFinite() }) {
            throw InvalidModelOutputException("Embedding contains a non-finite value")
        }
        return output.values
    }

    override suspend fun pairwiseDistances(embeddings: List<FloatArray>): DistanceMatrix {
        if (embeddings.isEmpty()) return DistanceMatrix(0, FloatArray(0))
        embeddings.forEach { embedding ->
            if (embedding.size != MlContract.EMBEDDING_DIMENSIONS) {
                throw InvalidEmbeddingDimensionException(embedding.size)
            }
            if (embedding.any { !it.isFinite() }) {
                throw InvalidModelOutputException("Embedding contains a non-finite value")
            }
        }
        val spec = modelSpec(InferenceModel.Metrics)
        val output = runner(InferenceModel.Metrics).run(
            embeddings.flatMap { it.asIterable() }.toFloatArray(),
            longArrayOf(embeddings.size.toLong(), MlContract.EMBEDDING_DIMENSIONS.toLong()),
            spec.inputName,
            spec.outputName,
        )
        if (output.values.size != embeddings.size * embeddings.size) {
            throw InvalidModelOutputException("Unexpected CCIP distance matrix size")
        }
        return DistanceMatrix(embeddings.size, output.values)
    }

    private suspend fun runner(model: InferenceModel): ModelRunner {
        prepare()
        return runners?.get(model) ?: throw BackendPreparationException("$model is not prepared")
    }

    private suspend fun prepareModel(spec: ModelSpec, file: java.io.File): PreparedRunner {
        if (backendPreference == BackendPreference.CpuOnly) {
            val cpuRunner = ModelRunner(
                withContext(Dispatchers.Default) {
                    backendFactory.create(spec.model, file, InferenceBackend.Cpu)
                },
            )
            try {
                warmup(spec, cpuRunner)
            } catch (cancellation: CancellationException) {
                cpuRunner.close()
                throw cancellation
            } catch (error: Exception) {
                cpuRunner.close()
                throw BackendPreparationException("${spec.model.name} CPU warmup failed", error)
            }
            return PreparedRunner(cpuRunner, InferenceBackend.Cpu, null)
        }
        var qnnSession: InferenceModelSession? = null
        val fallbackReason = try {
            qnnSession = withContext(Dispatchers.Default) {
                backendFactory.create(spec.model, file, InferenceBackend.QnnGpu)
            }
            val runner = ModelRunner(qnnSession)
            try {
                warmup(spec, runner)
                return PreparedRunner(runner, InferenceBackend.QnnGpu, null)
            } catch (cancellation: CancellationException) {
                runner.close()
                throw cancellation
            } catch (error: Exception) {
                runner.close()
                BackendFallbackReason.WarmupFailed(
                    "${spec.model.name} QNN warmup failed: ${error.message ?: error.javaClass.simpleName}",
                )
            }
        } catch (error: BackendAttemptException) {
            qnnSession?.close()
            error.reason
        }

        val cpuSession = withContext(Dispatchers.Default) {
            backendFactory.create(spec.model, file, InferenceBackend.Cpu)
        }
        val cpuRunner = ModelRunner(cpuSession)
        try {
            warmup(spec, cpuRunner)
        } catch (cancellation: CancellationException) {
            cpuRunner.close()
            throw cancellation
        } catch (error: Exception) {
            cpuRunner.close()
            throw BackendPreparationException("${spec.model.name} CPU warmup failed", error)
        }
        return PreparedRunner(cpuRunner, InferenceBackend.Cpu, fallbackReason)
    }

    private suspend fun warmup(spec: ModelSpec, runner: ModelRunner) {
        val count = spec.warmupShape.fold(1L, Long::times)
        if (count > Int.MAX_VALUE) throw BackendPreparationException("Warmup tensor is too large")
        runner.run(FloatArray(count.toInt()), spec.warmupShape, spec.inputName, spec.outputName)
    }

    private data class PreparedRunner(
        val runner: ModelRunner,
        val backend: InferenceBackend,
        val fallbackReason: BackendFallbackReason?,
    )
}

internal enum class BackendPreference {
    QnnGpuWithCpuFallback,
    CpuOnly,
}

internal class ModelRunner(private val session: InferenceModelSession) : AutoCloseable {
    private val mutex = Mutex()

    suspend fun run(
        values: FloatArray,
        shape: LongArray,
        inputName: String,
        outputName: String,
    ): TensorOutput = mutex.withLock {
        withContext(Dispatchers.Default) {
            session.run(values, shape, inputName, outputName)
        }
    }

    override fun close() = session.close()
}
