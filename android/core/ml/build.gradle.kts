import groovy.json.JsonSlurper
import java.security.MessageDigest

plugins {
    alias(libs.plugins.android.library)
}

data class ModelContract(
    val runtimeName: String,
    val fileName: String,
    val sha256: String,
    val sizeBytes: Long,
    val inputName: String,
    val outputName: String,
    val warmupShape: List<Long>,
)

fun Map<*, *>.requiredString(key: String): String = this[key] as? String
    ?: error("model-contract.json is missing string '$key'")

fun Map<*, *>.requiredList(key: String): List<*> = this[key] as? List<*>
    ?: error("model-contract.json is missing list '$key'")

fun Any?.requiredObject(description: String): Map<*, *> = this as? Map<*, *>
    ?: error("model-contract.json contains an invalid $description")

fun String.asBuildConfigString(): String = "\"${replace("\\", "\\\\").replace("\"", "\\\"")}\""

val modelContractFile = rootProject.layout.projectDirectory.file("phase0/model-contract.json")
val rootContract = JsonSlurper().parse(modelContractFile.asFile).requiredObject("root object")
val modelRoot = rootProject.layout.projectDirectory.dir("../${rootContract.requiredString("modelRoot")}")
val modelContracts = rootContract.requiredList("models").map { rawModel ->
    val model = rawModel.requiredObject("model entry")
    val input = model.requiredList("inputs").single().requiredObject("model input")
    val output = model.requiredList("outputs").single().requiredObject("model output")
    ModelContract(
        runtimeName = model.requiredString("runtimeName"),
        fileName = model.requiredString("file"),
        sha256 = model.requiredString("sha256"),
        sizeBytes = (model["sizeBytes"] as? Number)?.toLong()
            ?: error("model-contract.json is missing numeric 'sizeBytes'"),
        inputName = input.requiredString("name"),
        outputName = output.requiredString("name"),
        warmupShape = input.requiredList("shape").map { dimension ->
            when (dimension) {
                is Number -> dimension.toLong()
                "batch" -> 1L
                is String -> error("model-contract.json contains unsupported input dimension '$dimension'")
                else -> error("model-contract.json contains an invalid input dimension")
            }
        },
    )
}
check(
    modelContracts.size == 3 &&
        modelContracts.map(ModelContract::runtimeName).toSet() == setOf("DETECTOR", "FEATURE", "METRICS"),
) {
    "model-contract.json must define DETECTOR, FEATURE, and METRICS runtime models"
}
val archiveContract = rootContract["archive"].requiredObject("archive")
val embeddingModelVersion = archiveContract.requiredString("embeddingModelVersion")
check(embeddingModelVersion.isNotBlank()) {
    "model-contract.json archive.embeddingModelVersion must not be blank"
}

val verifyMlModels by tasks.registering {
    inputs.files(modelContracts.map { modelRoot.file(it.fileName) })
    doLast {
        modelContracts.forEach { contract ->
            val model = modelRoot.file(contract.fileName).asFile
            check(model.isFile) { "Missing ML model: ${model.absolutePath}" }
            check(model.length() == contract.sizeBytes) {
                "Unexpected size for ${contract.fileName}: ${model.length()}"
            }
            val digest = MessageDigest.getInstance("SHA-256")
            val actualHash = model.inputStream().use { input ->
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    digest.update(buffer, 0, count)
                }
                digest.digest().joinToString("") { "%02x".format(it) }
            }
            check(actualHash == contract.sha256) {
                "Unexpected SHA-256 for ${contract.fileName}: $actualHash"
            }
        }
    }
}

android {
    namespace = "com.stratocanvas.animekit.core.ml"
    compileSdk = 37

    defaultConfig {
        minSdk = 30
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        modelContracts.forEach { contract ->
            val prefix = "ML_${contract.runtimeName}"
            buildConfigField("String", "${prefix}_FILE_NAME", contract.fileName.asBuildConfigString())
            buildConfigField("String", "${prefix}_SHA256", contract.sha256.asBuildConfigString())
            buildConfigField("String", "${prefix}_INPUT_NAME", contract.inputName.asBuildConfigString())
            buildConfigField("String", "${prefix}_OUTPUT_NAME", contract.outputName.asBuildConfigString())
            buildConfigField(
                "String",
                "${prefix}_WARMUP_SHAPE",
                contract.warmupShape.joinToString(",").asBuildConfigString(),
            )
        }
        buildConfigField(
            "String",
            "ML_EMBEDDING_MODEL_VERSION",
            embeddingModelVersion.asBuildConfigString(),
        )
        ndk {
            abiFilters += "arm64-v8a"
        }
        externalNativeBuild {
            cmake {
                cppFlags += "-std=c++17"
            }
        }
    }

    ndkVersion = "29.0.14206865"

    buildFeatures {
        buildConfig = true
    }

    sourceSets {
        getByName("main") {
            assets.directories.add(modelRoot.asFile.absolutePath)
        }
        getByName("androidTest") {
            assets.directories.add(rootProject.layout.projectDirectory.dir("phase3/golden").asFile.absolutePath)
        }
    }

    androidResources {
        noCompress += "onnx"
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.31.6"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        abortOnError = true
        // Phase 3 intentionally ships native ML/PDQ code only for the locked arm64-v8a contract.
        disable += "ChromeOsAbiSupport"
        warningsAsErrors = true
    }
}

dependencies {
    implementation(project(":core:domain"))
    implementation(libs.kotlinx.coroutines.core)
    implementation(libs.onnxruntime.android.qnn)

    testImplementation(libs.junit4)
    testImplementation(libs.kotlinx.serialization.json)
    androidTestImplementation(libs.androidx.test.junit)
    androidTestImplementation(libs.androidx.test.runner)
}

tasks.named("preBuild").configure {
    dependsOn(verifyMlModels)
}
