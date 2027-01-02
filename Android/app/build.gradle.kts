plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.amiryzat.trekk"
    compileSdk { version = release(36) { minorApiLevel = 1 } }
    defaultConfig {
        applicationId = "com.amiryzat.trekk"
        minSdk = 29
        targetSdk = 36
        versionCode = 171
        versionName = "0.31.1"
        // The Xiaomi 15T and the Mac's emulator. Add others here for older or Intel devices: the receipt reader is native code, about 11 MB for each.
        ndk { abiFilters += "arm64-v8a" }
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    sourceSets["main"].assets.srcDir("../../Trekk/ReleaseNotes")
    buildFeatures { compose = true }
    // What goes on the phone. Signed with the same key as the debug build, so either one updates the other and keeps its data.
    buildTypes { release { signingConfig = signingConfigs.getByName("debug") } }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.02.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.0")
    // Reads receipt text on the phone. Its usage reporting is removed in AndroidManifest.xml.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Finds a bank's QR in a picture, with its model in the app.
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    // Cuts an item out of a picture. Google Play fetches its model once; the picture stays on the phone.
    implementation("com.google.android.gms:play-services-mlkit-subject-segmentation:16.0.0-beta1")
    // Gemini Nano, the model Android runs on the phone. Same reporting removal as above.
    implementation("com.google.mlkit:genai-prompt:1.0.0")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("junit:junit:4.13.2")
}
