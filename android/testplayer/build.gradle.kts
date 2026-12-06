plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Fake media source for emulator testing: publishes a MediaSession and "plays" nothing.
android {
    namespace = "com.example.testplayer"
    compileSdk = 35
    buildToolsVersion = "35.0.0"
    defaultConfig {
        applicationId = "com.example.testplayer"
        minSdk = 29
        targetSdk = 35
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
