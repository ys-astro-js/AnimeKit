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

internal val modelSpecs = listOf(
    ModelSpec(
        InferenceModel.Detector,
        "head_detect_v2.0_n.onnx",
        "01c63f47d6dec4fb3880a8fe63344585a6ad6d2839a6733033507077a3e0be45",
        "images",
        "output0",
        longArrayOf(1, 3, MlContract.DETECTOR_SIZE.toLong(), MlContract.DETECTOR_SIZE.toLong()),
    ),
    ModelSpec(
        InferenceModel.Feature,
        "ccip_caformer_24_feat.onnx",
        "8d553d789d1e4e9213fb2d63eef1d437b1a7d06f90dcdade8bc457ef010010a3",
        "input",
        "output",
        longArrayOf(1, 3, MlContract.FEATURE_SIZE.toLong(), MlContract.FEATURE_SIZE.toLong()),
    ),
    ModelSpec(
        InferenceModel.Metrics,
        "ccip_caformer_24_metrics.onnx",
        "7e4646fdfbe369ad485b227ec47ac4092c98b8deef3af44e19fdbd8ba7bc25c1",
        "input",
        "output",
        longArrayOf(1, MlContract.EMBEDDING_DIMENSIONS.toLong()),
    ),
)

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
