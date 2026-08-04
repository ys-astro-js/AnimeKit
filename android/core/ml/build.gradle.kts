import java.security.MessageDigest

plugins {
    alias(libs.plugins.android.library)
}

data class ModelContract(
    val fileName: String,
    val sha256: String,
    val sizeBytes: Long,
)

val modelRoot = rootProject.layout.projectDirectory.dir("../ios/AnimeAlbum/Resources/Models")
val modelContracts = listOf(
    ModelContract(
        "head_detect_v2.0_n.onnx",
        "01c63f47d6dec4fb3880a8fe63344585a6ad6d2839a6733033507077a3e0be45",
        6_128_894,
    ),
    ModelContract(
        "ccip_caformer_24_feat.onnx",
        "8d553d789d1e4e9213fb2d63eef1d437b1a7d06f90dcdade8bc457ef010010a3",
        75_352_207,
    ),
    ModelContract(
        "ccip_caformer_24_metrics.onnx",
        "7e4646fdfbe369ad485b227ec47ac4092c98b8deef3af44e19fdbd8ba7bc25c1",
        1_649,
    ),
)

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
        minSdk = 28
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
    androidTestImplementation(libs.androidx.test.junit)
}

tasks.named("preBuild").configure {
    dependsOn(verifyMlModels)
}
