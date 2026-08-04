package com.stratocanvas.animekit.core.ml

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.os.Build
import java.io.File
import java.nio.FloatBuffer

internal data class TensorOutput(
    val values: FloatArray,
    val shape: LongArray,
)

internal interface InferenceModelSession : AutoCloseable {
    fun run(
        values: FloatArray,
        shape: LongArray,
        inputName: String,
        outputName: String,
    ): TensorOutput
}

internal interface InferenceBackendFactory {
    fun create(model: InferenceModel, file: File, backend: InferenceBackend): InferenceModelSession
}

internal class BackendAttemptException(
    val reason: BackendFallbackReason,
    cause: Throwable? = null,
) : Exception(reason.diagnostic, cause)

internal class OrtInferenceBackendFactory(
    private val environment: OrtEnvironment = OrtEnvironment.getEnvironment(),
) : InferenceBackendFactory {
    override fun create(
        model: InferenceModel,
        file: File,
        backend: InferenceBackend,
    ): InferenceModelSession {
        val options = OrtSession.SessionOptions()
        try {
            // ORT 1.26 ALL_OPT incorrectly applies SimplifiedLayerNorm fusion to the
            // pinned FP16 feature graph. BASIC_OPT preserves the converted graph contract.
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.BASIC_OPT)
            if (backend == InferenceBackend.QnnGpu) {
                if (Build.SUPPORTED_ABIS.none { it == "arm64-v8a" }) {
                    throw BackendAttemptException(
                        BackendFallbackReason.QnnUnavailable("QNN GPU requires arm64-v8a"),
                    )
                }
                if (OrtEnvironment.getAvailableProviders().none { it.name == "QNN" }) {
                    throw BackendAttemptException(
                        BackendFallbackReason.QnnUnavailable("QNN execution provider is unavailable"),
                    )
                }
                options.addConfigEntry("session.disable_cpu_ep_fallback", "1")
                try {
                    options.addQnn(mapOf("backend_type" to "gpu"))
                } catch (error: Exception) {
                    throw BackendAttemptException(
                        BackendFallbackReason.RegistrationFailed(
                            "${model.name} QNN registration failed: ${error.message ?: error.javaClass.simpleName}",
                        ),
                        error,
                    )
                }
            }
            val session = try {
                environment.createSession(file.absolutePath, options)
            } catch (error: Exception) {
                if (backend == InferenceBackend.QnnGpu) {
                    throw BackendAttemptException(
                        BackendFallbackReason.GraphAllocationFailed(
                            "${model.name} was not fully allocated to QNN GPU: ${error.message ?: error.javaClass.simpleName}",
                        ),
                        error,
                    )
                }
                throw BackendPreparationException("Could not create ${model.name} CPU session", error)
            }
            return OrtModelSession(environment, session, options)
        } catch (error: Exception) {
            options.close()
            throw error
        }
    }
}

private class OrtModelSession(
    private val environment: OrtEnvironment,
    private val session: OrtSession,
    private val options: OrtSession.SessionOptions,
) : InferenceModelSession {
    override fun run(
        values: FloatArray,
        shape: LongArray,
        inputName: String,
        outputName: String,
    ): TensorOutput {
        OnnxTensor.createTensor(environment, FloatBuffer.wrap(values), shape).use { input ->
            session.run(mapOf(inputName to input), setOf(outputName)).use { result ->
                val output = result.get(outputName).orElseThrow {
                    InvalidModelOutputException("Missing output $outputName")
                } as? OnnxTensor ?: throw InvalidModelOutputException("$outputName is not a tensor")
                val buffer = output.floatBuffer
                    ?: throw InvalidModelOutputException("$outputName is not a float tensor")
                val outputValues = FloatArray(buffer.remaining())
                buffer.get(outputValues)
                val outputShape = (output.info as TensorInfo).shape
                return TensorOutput(outputValues, outputShape)
            }
        }
    }

    override fun close() {
        session.close()
        options.close()
    }
}
