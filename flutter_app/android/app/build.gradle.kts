import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProps = Properties()
val signingPropsFile = rootProject.file("signing.properties")
if (signingPropsFile.exists()) signingPropsFile.inputStream().use { signingProps.load(it) }

// 版本号长期策略（与 tools/version_policy.py、docs/VERSIONING.md 保持一致）：
//   versionCode = major * 1_000_000 + minor * 10_000 + patch * 100
// 同一版本的所有 ABI 共用该 versionCode；这里强制 pubspec 的 +versionCode 与版本名一致，
// 防止只改版本名或回退到旧的 ABI 偏移写法。
val expectedVersionCode = run {
    val name = flutter.versionName
    val match = Regex("^(\\d+)\\.(\\d+)\\.(\\d+)$").matchEntire(name)
        ?: throw GradleException("pubspec.yaml 的版本名必须为 major.minor.patch 形式：$name")
    val major = match.groupValues[1].toInt()
    val minor = match.groupValues[2].toInt()
    val patch = match.groupValues[3].toInt()
    if (major > 2099 || minor > 99 || patch > 99) {
        throw GradleException("版本 $name 超出长期 versionCode 策略范围（major≤2099，minor/patch≤99）")
    }
    major * 1_000_000 + minor * 10_000 + patch * 100
}
if (flutter.versionCode != expectedVersionCode) {
    throw GradleException(
        "pubspec.yaml 的 versionCode（${flutter.versionCode}）与长期策略不符：" +
            "版本 ${flutter.versionName} 应写为 +$expectedVersionCode"
    )
}

android {
    namespace = "com.wayspace"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.wayspace"
        minSdk = 26
        targetSdk = 36
        versionCode = expectedVersionCode
        versionName = flutter.versionName
        // 仅保留中文与英文 AndroidX 资源表，裁剪其余 80+ 语言包。
        resourceConfigurations += listOf("zh", "zh-rCN", "en")

        // 独立 ABI 构建：flutter build apk --target-platform android-arm64（不启用 split-per-abi）时，
        // Flutter 插件在未拆分模式下会把 abiFilters 重置为全部默认 ABI，第三方 SDK（高德）自带的
        // armeabi-v7a 等原生库仍会被打进 APK。这里按 --target-platform 精确裁剪，
        // 让 arm64-v8a 独立正式包只包含 arm64-v8a 原生库，同时与通用包共用同一公式 versionCode。
        val targetPlatforms = (project.findProperty("target-platform") as? String)
            ?.split(",")
            ?.map { it.trim() }
            ?.filter { it.isNotEmpty() }
            ?: emptyList()
        val splitPerAbi = project.findProperty("split-per-abi")?.toString()?.toBoolean() ?: false
        if (!splitPerAbi && targetPlatforms.size == 1) {
            val abi = when (targetPlatforms.single()) {
                "android-arm64" -> "arm64-v8a"
                "android-arm" -> "armeabi-v7a"
                "android-x64" -> "x86_64"
                else -> null
            }
            if (abi != null) {
                ndk {
                    abiFilters.clear()
                    abiFilters.add(abi)
                }
            }
        }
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
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "DebugProbesKt.bin",
                "kotlin-tooling-metadata.json",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "META-INF/DEPENDENCIES",
            )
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
    implementation("androidx.health.connect:connect-client:1.1.0")
    testImplementation("junit:junit:4.13.2")
}
