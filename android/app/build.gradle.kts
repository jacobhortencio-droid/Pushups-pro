import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.util.Base64
import javax.naming.ldap.LdapName

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Isolation for a local developer's instrumentation run only. Ordinary
// debug and release app IDs and signing remain unchanged.
val flexRecoveryLab = providers.gradleProperty("flexRecoveryLab").orNull == "true"

val flexReleaseInstaller = providers.gradleProperty("flexReleaseInstaller").orNull == "true"
val flexUpdateLab = providers.gradleProperty("flexUpdateLab").orNull == "true"
require(!flexUpdateLab || flexReleaseInstaller) { "The update lab requires the sideload build." }

// Only the opt-in distribution build can use these inputs. The ordinary
// quality/beta release and the SQLite debug lab retain their existing IDs.
class ReleaseIdentity(
    val packageName: String,
    val keystore: File,
    val storePassword: String,
    val keyAlias: String,
    val keyPassword: String,
    val storeType: String,
)

fun checkedReleaseIdentity(
    env: (String) -> String?,
    encodedDefines: String?,
    projectDirectory: File,
): ReleaseIdentity {
    fun required(name: String) = requireNotNull(env(name)?.takeIf(String::isNotBlank)) {
        "Sideload signing: missing " + name
    }
    val pkg = required("FLEXOES_RELEASE_PACKAGE")
    require(pkg.length <= 150 && Regex("[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+").matches(pkg) &&
        !pkg.startsWith("com.example.") && !pkg.startsWith("android.")) {
        "Sideload signing: use an approved, non-beta application ID."
    }
    val signer = required("FLEXOES_RELEASE_SIGNER_SHA256")
    require(Regex("[a-f0-9]{64}").matches(signer)) { "Sideload signing: invalid public SHA-256." }
    val expectedDefines = mapOf(
        "FLEXOES_ENABLE_RELEASE_CHECK" to "true",
        "FLEXOES_ENABLE_RELEASE_INSTALL" to "true",
        "FLEXOES_RELEASE_PACKAGE" to pkg,
        "FLEXOES_RELEASE_SIGNER_SHA256" to signer,
    )
    val defines = try {
        encodedDefines.orEmpty().split(',').filter(String::isNotEmpty).map {
            String(Base64.getDecoder().decode(it), Charsets.UTF_8)
        }
    } catch (_: IllegalArgumentException) {
        error("Sideload signing: invalid Flutter configuration.")
    }
    for ((name, value) in expectedDefines) {
        require(defines.filter { it.substringBefore('=') == name } == listOf(name + "=" + value)) {
            "Sideload signing: missing, duplicated or mismatched Flutter define " + name
        }
    }

    val keyFile = File(required("FLEXOES_RELEASE_KEYSTORE"))
    require(keyFile.isAbsolute && keyFile.isFile &&
        !keyFile.canonicalFile.toPath().startsWith(projectDirectory.canonicalFile.toPath())) {
        "Sideload signing: provide an absolute keystore path outside the repository."
    }
    val alias = required("FLEXOES_RELEASE_KEY_ALIAS")
    val storePassword = required("FLEXOES_RELEASE_STORE_PASSWORD")
    val keyPassword = required("FLEXOES_RELEASE_KEY_PASSWORD")
    val storeChars = storePassword.toCharArray()
    val keyChars = keyPassword.toCharArray()
    val (cert, storeType) = try {
        val store = KeyStore.getInstance(keyFile, storeChars)
        require(store.getKey(alias, keyChars) is PrivateKey)
        (store.getCertificate(alias) as X509Certificate) to store.type
    } catch (_: Exception) {
        error("Sideload signing: cannot open the selected signing alias.")
    } finally {
        storeChars.fill('\u0000')
        keyChars.fill('\u0000')
    }
    val debugName = LdapName(cert.subjectX500Principal.name).rdns.any {
        it.type.equals("CN", ignoreCase = true) && it.value.toString().equals("Android Debug", ignoreCase = true)
    }
    val fingerprint = MessageDigest.getInstance("SHA-256").digest(cert.encoded)
        .joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
    require(!debugName && fingerprint == signer) {
        "Sideload signing: debug or unexpected certificate refused."
    }
    return ReleaseIdentity(pkg, keyFile, storePassword, alias, keyPassword, storeType)
}

val flexReleaseIdentity = if (flexReleaseInstaller) {
    require(!flexRecoveryLab) { "Sideload and recovery-debug modes cannot be combined." }
    checkedReleaseIdentity(
        { providers.environmentVariable(it).orNull },
        providers.gradleProperty("dart-defines").orNull,
        rootProject.projectDir.parentFile,
    ).also {
        require(it.packageName.endsWith(".upgradelab") == flexUpdateLab) {
            "The local update lab requires a separate .upgradelab application ID."
        }
    }
} else null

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
        applicationId = flexReleaseIdentity?.packageName ?: "com.example.flexoes_pro"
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
        if (flexReleaseInstaller) {
            manifestPlaceholders["flexUpdateLab"] = flexUpdateLab.toString()
        }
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

    flexReleaseIdentity?.let { distribution ->
        signingConfigs.create("flexDistribution") {
            storeFile = distribution.keystore
            storePassword = distribution.storePassword
            keyAlias = distribution.keyAlias
            keyPassword = distribution.keyPassword
            storeType = distribution.storeType
        }
    }

    buildTypes {
        if (flexRecoveryLab) {
            getByName("debug") {
                applicationIdSuffix = ".recoverylab"
            }
        }
        release {
            signingConfig = signingConfigs.getByName(
                if (flexReleaseIdentity != null) "flexDistribution" else "debug"
            )
        }
    }

    lint {
        // O detector Lint do AGP atual falha dentro de dependências Flutter.
        // A qualidade continua coberta por flutter analyze e flutter test no CI.
        checkReleaseBuilds = false
        abortOnError = false
    }
}

androidComponents {
    if (flexReleaseIdentity != null) {
        beforeVariants(selector().all()) { variant ->
            if (variant.buildType != "release") variant.enable = false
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
