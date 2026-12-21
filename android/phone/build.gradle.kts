plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

// Den for Android phones: the same catalogs, sources and library as the TV app
// (android/shared), with touch screens of its own.
android {
    namespace = "com.brionmario.den.phone"
    compileSdk = 36

    defaultConfig {
        // Its own app, so a phone can hold it next to a TV copy and each updates from its own APK.
        applicationId = "com.brionmario.den.phone"
        minSdk = 24
        targetSdk = 36
        versionCode = providers.gradleProperty("denVersionCode").get().toInt()
        versionName = providers.gradleProperty("denVersionName").get()
    }

    // Release signing only from the environment, like the TV app: the same release key.
    val releaseKeystore = System.getenv("DEN_TV_KEYSTORE")
    signingConfigs {
        if (!releaseKeystore.isNullOrBlank()) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("DEN_TV_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("DEN_TV_KEY_ALIAS")
                keyPassword = System.getenv("DEN_TV_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Without a release key the local debug key signs it, so it can replace a debug install.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    lint {
        abortOnError = true
        warningsAsErrors = false
    }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation(project(":shared"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.foundation)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.navigation.compose)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.datasource.okhttp)
    implementation(libs.media3.ui)
    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)

    testImplementation(libs.junit)
}
