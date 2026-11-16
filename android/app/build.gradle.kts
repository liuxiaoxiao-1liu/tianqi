import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// P0-1 正式签名：口令与证书路径只放在不入库的 android/key.properties（见 .gitignore）。
// 文件缺失时回落到 debug 签名，保证 CI / 新克隆仍能构建（发布包必须存在该文件）。
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.qinglan.weather"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // P2-2：flutter_local_notifications（v10 起）的 AAR metadata 要求宿主
        // 启用 core library desugaring，否则 :app:checkDebugAarMetadata 直接失败。
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.qinglan.weather"
        // 最低 Android 8.0（API 26）—— 覆盖 95%+ 在用设备，Flutter 默认下限（设计文档 §1.3 / D6）
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                // 相对 android/（key.properties 所在目录）解析，不是 android/app/。
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (hasReleaseKeystore) {
                    signingConfigs.getByName("release")
                } else {
                    // 仅用于「没有证书的本地/CI 构建」，正式发布包必须带 key.properties。
                    logger.warn(
                        "WARNING: android/key.properties 缺失，release 包回落到 debug 签名，不可上架。",
                    )
                    signingConfigs.getByName("debug")
                }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// P2-2：与上面的 isCoreLibraryDesugaringEnabled 配套（插件 README 要求）。
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
