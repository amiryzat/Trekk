plugins { id("com.android.application") }

android {
    namespace = "com.amiryzat.fakebank"
    compileSdk { version = release(36) { minorApiLevel = 1 } }
    defaultConfig { applicationId = "com.amiryzat.fakebank"; minSdk = 26; targetSdk = 36 }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    // One pretend app per bank, so transfers between two banks can be tested.
    flavorDimensions += "bank"
    productFlavors {
        create("ryt") { dimension = "bank"; applicationIdSuffix = ".ryt"; resValue("string", "name", "Ryt Bank TEST") }
        create("tng") { dimension = "bank"; applicationIdSuffix = ".tng"; resValue("string", "name", "TNG eWallet TEST") }
    }
    buildFeatures { resValues = true }
}
