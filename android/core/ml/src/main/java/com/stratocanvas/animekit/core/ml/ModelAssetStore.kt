package com.stratocanvas.animekit.core.ml

import android.content.Context
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.nio.file.StandardCopyOption

internal data class ModelSpec(
    val model: InferenceModel,
    val fileName: String,
    val sha256: String,
    val inputName: String,
    val outputName: String,
    val warmupShape: LongArray,
)

private fun buildConfigShape(value: String): LongArray = value.split(',').map(String::toLong).toLongArray()

internal val modelSpecs = listOf(
    ModelSpec(
        InferenceModel.Detector,
        BuildConfig.ML_DETECTOR_FILE_NAME,
        BuildConfig.ML_DETECTOR_SHA256,
        BuildConfig.ML_DETECTOR_INPUT_NAME,
        BuildConfig.ML_DETECTOR_OUTPUT_NAME,
        buildConfigShape(BuildConfig.ML_DETECTOR_WARMUP_SHAPE),
    ),
    ModelSpec(
        InferenceModel.Feature,
        BuildConfig.ML_FEATURE_FILE_NAME,
        BuildConfig.ML_FEATURE_SHA256,
        BuildConfig.ML_FEATURE_INPUT_NAME,
        BuildConfig.ML_FEATURE_OUTPUT_NAME,
        buildConfigShape(BuildConfig.ML_FEATURE_WARMUP_SHAPE),
    ),
    ModelSpec(
        InferenceModel.Metrics,
        BuildConfig.ML_METRICS_FILE_NAME,
        BuildConfig.ML_METRICS_SHA256,
        BuildConfig.ML_METRICS_INPUT_NAME,
        BuildConfig.ML_METRICS_OUTPUT_NAME,
        buildConfigShape(BuildConfig.ML_METRICS_WARMUP_SHAPE),
    ),
)

private val modelSpecsByModel = modelSpecs.associateBy(ModelSpec::model)

internal fun modelSpec(model: InferenceModel): ModelSpec = modelSpecsByModel.getValue(model)

internal interface ModelAssetStore {
    fun prepareModels(): Map<InferenceModel, File>
}

internal class AndroidModelAssetStore(context: Context) : ModelAssetStore {
    private val assets = context.assets
    private val root = File(context.noBackupFilesDir, "ml-models")

    override fun prepareModels(): Map<InferenceModel, File> = modelSpecs.associate { spec ->
        val directory = File(root, spec.sha256)
        val destination = File(directory, spec.fileName)
        if (!destination.isFile || sha256(destination) != spec.sha256) {
            directory.mkdirs()
            if (!directory.isDirectory) {
                throw ModelIntegrityException("Could not create model directory: $directory")
            }
            val temporary = File(directory, ".${spec.fileName}.tmp")
            try {
                assets.open(spec.fileName).use { input ->
                    FileOutputStream(temporary).use { output ->
                        input.copyTo(output)
                        output.fd.sync()
                    }
                }
                val actualHash = sha256(temporary)
                if (actualHash != spec.sha256) {
                    throw ModelIntegrityException(
                        "Model hash mismatch for ${spec.fileName}: $actualHash",
                    )
                }
                java.nio.file.Files.move(
                    temporary.toPath(),
                    destination.toPath(),
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING,
                )
            } catch (error: ModelIntegrityException) {
                temporary.delete()
                throw error
            } catch (error: Exception) {
                temporary.delete()
                throw ModelIntegrityException("Could not prepare ${spec.fileName}", error)
            }
        }
        spec.model to destination
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
