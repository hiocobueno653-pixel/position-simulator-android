import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProps = Properties()
val signingPropsFile = rootProject.file("signing.properties")
if (signingPropsFile.exists()) signingPropsFile.inputStream().use { signingProps.load(it) }
val amapProps = Properties()
val amapFile = listOf(rootProject.file("amap.properties"), rootProject.file("../../android/amap.properties")).firstOrNull { it.exists() }
amapFile?.inputStream()?.use { amapProps.load(it) }
val amapKey = (System.getenv("AMAP_ANDROID_KEY") ?: amapProps.getProperty("androidKey", "")).trim()
require(amapKey.isEmpty() || amapKey.matches(Regex("[a-fA-F0-9]{32}"))) { "AMAP_ANDROID_KEY must be an Android SDK key" }

android {
    namespace = "com.tinghai.campusrun"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion
    buildFeatures { buildConfig = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tinghai.campusrun"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["amapAndroidKey"] = amapKey
        buildConfigField("String", "AMAP_ANDROID_KEY", "\"$amapKey\"")
    }

    signingConfigs {
        if (signingPropsFile.exists()) {
            create("release") {
                storeFile = rootProject.file(signingProps.getProperty("storeFile"))
                storePassword = signingProps.getProperty("storePassword")
                keyAlias = signingProps.getProperty("keyAlias")
                keyPassword = signingProps.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles("proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.amap.api:3dmap-location-search:11.3.100_loc11.3.101_sea9.8.1")
}
