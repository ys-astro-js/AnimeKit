plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.stratocanvas.animekit.core.designsystem"
    compileSdk = 37

    defaultConfig { minSdk = 30 }

    buildFeatures { compose = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        abortOnError = true
        warningsAsErrors = true
    }
}

dependencies {
    api(platform(libs.compose.bom))
    api(libs.compose.animation)
    api(libs.compose.ui)
    api(libs.compose.foundation.layout)
    api(libs.material3)
    implementation(libs.kotlinx.coroutines.core)
    testImplementation(libs.junit4)
}
