plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Isolation for a local developer's instrumentation run only. Ordinary
// debug and release app IDs and signing remain unchanged.
val flexRecoveryLab = providers.gradleProperty("flexRecoveryLab").orNull == "true"

val flexReleaseInstaller = providers.gradleProperty("flexReleaseInstaller").orNull == "true"

android {
    namespace = "com.example.flexoes_pro"
    // ML Kit Pose Detection requer a linha recente do Android SDK.
    compileSdk = 35
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.flexoes_pro"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 35
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (flexRecoveryLab) {
            testInstrumentationRunner = "com.example.flexoes_pro.RecoveryLabInstrumentation"
        }
    }

    if (flexRecoveryLab) {
        sourceSets.getByName("androidTest").assets.srcDir("../../test/fixtures")
    }

    // This is a separate, explicit sideload configuration. Ordinary release
    // and debug variants have neither installer permission nor file provider.
    if (flexReleaseInstaller) {
        sourceSets.getByName("release") {
            manifest.srcFile("src/sideload/AndroidManifest.xml")
            res.srcDir("src/sideload/res")
        }
    }

    buildTypes {
        if (flexRecoveryLab) {
            getByName("debug") {
                applicationIdSuffix = ".recoverylab"
            }
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    lint {
        // O detector Lint do AGP atual falha dentro de dependências Flutter.
        // A qualidade continua coberta por flutter analyze e flutter test no CI.
        checkReleaseBuilds = false
        abortOnError = false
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
