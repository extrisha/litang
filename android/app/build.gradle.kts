import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Reuse the existing x86_64 emulator for local checks; release remains arm64.
val runtimeTestX64 = providers.gradleProperty("litangRuntimeTest").orNull == "true"
if (runtimeTestX64 && gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    throw GradleException("litangRuntimeTest is only for local debug/profile checks")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasKeyProperties = keystorePropertiesFile.exists()
if (hasKeyProperties) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.example.project_usst"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    androidResources {
        localeFilters += listOf("zh", "en")
        ignoreAssetsPattern = "!.svn:!.git:!.ds_store:!*.scc:.*:!CVS:!thumbs.db:!picasa.ini:!*~:!*LiberationSans-Regular.ttf:!*Japan*:!*JIS*:!*Korea*:!*KSC*:!*KS-*:!*UniKS*:!*CNS*:!*B5*:!*ETen*:!*HKscs*:!*90ms*:!*90pv*:!*78-*:!*83pv*:!*Add-*:!*Ext-*:!*RKSJ*:!*NWP-*:!*WP-*:!EUC-H:!EUC-V"
    }

    compileOptions {
        // flutter_local_notifications 依赖 java.time 等 API，需要脱糖
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        if (hasKeyProperties) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.project_usst"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters.clear()
            abiFilters += if (runtimeTestX64) listOf("x86_64") else listOf("arm64-v8a")
        }
    }

    packaging {
        jniLibs {
            // 直链分发 APK：启用 DEFLATE 压缩 .so（实测可减小约 15 MB 下载体积）
            useLegacyPackaging = true
            excludes += listOf("lib/armeabi-v7a/**")
            if (!runtimeTestX64) excludes += "lib/x86_64/**"
        }
        resources {
            // 剔除 pdfbox-android 传递依赖 BouncyCastle 中无用的后量子加密(PQC)码表与冗余元数据（约 4 MB）
            excludes += listOf(
                "org/bouncycastle/pqc/**",
                "org/bouncycastle/x509/CertPathReviewerMessages*.properties",
                "META-INF/*.version",
                "META-INF/proguard/**",
                "DebugProbesKt.bin",
                "kotlin-tooling-metadata.json",
            )
        }
    }

    buildTypes {
        release {
            // 正式发布签名（若配置了 key.properties 则用正式密钥，否则回退至 debug 签名）
            signingConfig = if (hasKeyProperties) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
}
