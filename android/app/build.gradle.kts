import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val amapProperties = Properties()
val amapFile = rootProject.file("amap.properties")
if (amapFile.exists()) amapFile.inputStream().use { amapProperties.load(it) }
val amapAndroidKey = (System.getenv("AMAP_ANDROID_KEY") ?: amapProperties.getProperty("androidKey", "")).trim()
require(amapAndroidKey.isEmpty() || amapAndroidKey.matches(Regex("[0-9a-fA-F]{32}"))) { "AMAP_ANDROID_KEY must be a 32-character Android SDK key" }

android {
    namespace = "com.tinghai.campusrun"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.tinghai.campusrun"
        minSdk = 26
        targetSdk = 36
        versionCode = 40200
        versionName = "4.2.0"
        buildConfigField("String", "AMAP_ANDROID_KEY", "\"$amapAndroidKey\"")
        manifestPlaceholders["amapAndroidKey"] = amapAndroidKey
    }

    val localSigning = Properties()
    val signingFile = rootProject.file("signing.properties")
    if (signingFile.exists()) signingFile.inputStream().use { localSigning.load(it) }
    signingConfigs {
        if (signingFile.exists()) create("localRelease") {
            storeFile = rootProject.file(localSigning.getProperty("storeFile"))
            storePassword = localSigning.getProperty("storePassword")
            keyAlias = localSigning.getProperty("keyAlias")
            keyPassword = localSigning.getProperty("keyPassword")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("localRelease")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
    buildFeatures { buildConfig = true }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("com.amap.api:3dmap-location-search:11.3.100_loc11.3.101_sea9.8.1")
    testImplementation("junit:junit:4.13.2")
}
