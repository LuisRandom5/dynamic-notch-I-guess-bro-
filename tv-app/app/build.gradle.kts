plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.luisrandom.casatv"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.luisrandom.casatv"
        minSdk = 26
        targetSdk = 34
        versionCode = 11
        versionName = "1.10"
    }
    buildFeatures { buildConfig = true }
    buildTypes {
        // Se instala por ADB en la tele de la casa: basta la llave de depuración de esta Mac, pero sin ser depurable
        release { signingConfig = signingConfigs.getByName("debug") }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    // La instala uno mismo, no pasa por Google Play
    lint { checkReleaseBuilds = false }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    // En las pruebas el org.json de Android es de mentira
    testImplementation("org.json:json:20240303")
}
