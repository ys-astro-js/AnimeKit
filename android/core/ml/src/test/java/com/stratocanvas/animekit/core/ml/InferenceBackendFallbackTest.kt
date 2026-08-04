package com.stratocanvas.animekit.core.ml

import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class InferenceBackendFallbackTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    @Test
    fun concurrentPrepareCreatesAndWarmsEachModelOnce() = runBlocking {
        val factory = FakeBackendFactory()
        val engine = engine(factory)

        List(8) { async { engine.prepare() } }.awaitAll()

        InferenceModel.entries.forEach { model ->
            assertEquals(1, factory.creations[model to InferenceBackend.QnnGpu])
            assertEquals(null, factory.creations[model to InferenceBackend.Cpu])
        }
        assertTrue(engine.backendStatus.value is InferenceBackendStatus.Ready)
    }

    @Test
    fun qnnRegistrationFailureFallsBackOnlyAffectedModel() = runBlocking {
        val reason = BackendFallbackReason.RegistrationFailed("registration")
        val factory = FakeBackendFactory(failedAttempts = mapOf(InferenceModel.Feature to reason))
        val engine = engine(factory)

        engine.prepare()

        val models = (engine.backendStatus.value as InferenceBackendStatus.Ready).models
        assertEquals(InferenceBackend.QnnGpu, models.getValue(InferenceModel.Detector).backend)
        assertEquals(InferenceBackend.Cpu, models.getValue(InferenceModel.Feature).backend)
        assertEquals(reason, models.getValue(InferenceModel.Feature).fallbackReason)
        assertEquals(InferenceBackend.QnnGpu, models.getValue(InferenceModel.Metrics).backend)
    }

    @Test
    fun qnnUnavailableAndGraphAllocationFailuresRemainTyped() = runBlocking {
        listOf<BackendFallbackReason>(
            BackendFallbackReason.QnnUnavailable("unavailable"),
            BackendFallbackReason.GraphAllocationFailed("graph"),
        ).forEach { reason ->
            val engine = engine(FakeBackendFactory(mapOf(InferenceModel.Detector to reason)))
            engine.prepare()
            val status = engine.backendStatus.value as InferenceBackendStatus.Ready
            assertEquals(reason, status.models.getValue(InferenceModel.Detector).fallbackReason)
        }
    }

    @Test
    fun qnnWarmupFailureReplacesSessionAndPreservesReason() = runBlocking {
        val factory = FakeBackendFactory(qnnWarmupFailures = setOf(InferenceModel.Metrics))
        val engine = engine(factory)

        engine.prepare()

        val models = (engine.backendStatus.value as InferenceBackendStatus.Ready).models
        assertEquals(InferenceBackend.Cpu, models.getValue(InferenceModel.Metrics).backend)
        assertTrue(
            models.getValue(InferenceModel.Metrics).fallbackReason is BackendFallbackReason.WarmupFailed,
        )
        assertEquals(InferenceBackend.QnnGpu, models.getValue(InferenceModel.Detector).backend)
        assertEquals(InferenceBackend.QnnGpu, models.getValue(InferenceModel.Feature).backend)
    }

    private fun engine(factory: FakeBackendFactory): AndroidInferenceEngine {
        val files = InferenceModel.entries.associateWith { model ->
            temporaryFolder.newFile("${model.name}-${System.nanoTime()}.onnx")
        }
        return AndroidInferenceEngine(
            modelAssetStore = object : ModelAssetStore {
                override fun prepareModels(): Map<InferenceModel, File> = files
            },
            backendFactory = factory,
        )
    }
}

private class FakeBackendFactory(
    private val failedAttempts: Map<InferenceModel, BackendFallbackReason> = emptyMap(),
    private val qnnWarmupFailures: Set<InferenceModel> = emptySet(),
) : InferenceBackendFactory {
    val creations = ConcurrentHashMap<Pair<InferenceModel, InferenceBackend>, Int>()

    override fun create(
        model: InferenceModel,
        file: File,
        backend: InferenceBackend,
    ): InferenceModelSession {
        check(file.isFile)
        creations.merge(model to backend, 1, Int::plus)
        if (backend == InferenceBackend.QnnGpu) {
            failedAttempts[model]?.let { throw BackendAttemptException(it) }
        }
        return FakeModelSession(
            model,
            fails = backend == InferenceBackend.QnnGpu && model in qnnWarmupFailures,
        )
    }
}

private class FakeModelSession(
    private val model: InferenceModel,
    private val fails: Boolean,
) : InferenceModelSession {
    override fun run(
        values: FloatArray,
        shape: LongArray,
        inputName: String,
        outputName: String,
    ): TensorOutput {
        check(values.isNotEmpty())
        check(inputName.isNotEmpty() && outputName.isNotEmpty())
        if (fails) error("warmup")
        return when (model) {
            InferenceModel.Detector -> TensorOutput(FloatArray(5), longArrayOf(1, 5, 1))
            InferenceModel.Feature -> TensorOutput(
                FloatArray(MlContract.EMBEDDING_DIMENSIONS),
                longArrayOf(1, MlContract.EMBEDDING_DIMENSIONS.toLong()),
            )
            InferenceModel.Metrics -> {
                val batch = shape.first().toInt()
                TensorOutput(FloatArray(batch * batch), longArrayOf(batch.toLong(), batch.toLong()))
            }
        }
    }

    override fun close() = Unit
}
