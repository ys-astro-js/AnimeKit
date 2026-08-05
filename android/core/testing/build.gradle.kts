plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "com.stratocanvas.animekit.core.testing"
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
    api(libs.junit4)
}
