plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "com.stratocanvas.animekit.core.analysis"
    compileSdk = 37

    defaultConfig { minSdk = 30 }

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
    implementation(project(":core:domain"))
    implementation(project(":core:ml"))
    implementation(libs.kotlinx.coroutines.core)
    implementation(libs.work.runtime)

    testImplementation(libs.junit4)
    testImplementation(libs.kotlinx.coroutines.test)
}
