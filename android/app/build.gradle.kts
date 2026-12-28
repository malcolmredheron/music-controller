plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}


// Stamp the build into versionName so `dumpsys package` shows exactly which build is installed:
// the git commit locally, or, where there is no git checkout, the hash of the input tree that caos'
// Android rules pass as `-PcaosInputHash`.
fun git(vararg args: String): String = try {
    providers.exec { commandLine("git", *args) }.standardOutput.asText.get().trim()
} catch (e: Exception) { "" }
val gitVersion = (findProperty("caosInputHash") as String?)?.let { "caos-$it" }
    ?: (git("rev-parse", "--short", "HEAD").ifEmpty { "nogit" } +
        (if (git("status", "--porcelain").isNotEmpty()) "+dirty" else ""))

android {
    namespace = "com.example.musiccontroller"
    compileSdk = 35
    buildToolsVersion = "35.0.0"
    defaultConfig {
        applicationId = "com.example.musiccontroller"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "0.1-$gitVersion"
        // -Pgarmin.tethered=true: talk to the Connect IQ simulator over adb instead of a real watch.
        buildConfigField("boolean", "GARMIN_TETHERED", (findProperty("garmin.tethered") == "true").toString())
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true; buildConfig = true }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("com.getpebble:pebblekit:4.0.1")
    implementation("com.garmin.connectiq:ciq-companion-app-sdk:2.4.0@aar")
}
