import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (local builds) or from CI environment
// variables (KEYSTORE_PATH, KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD). Neither the keystore
// nor key.properties is ever committed. With neither present, release falls back to debug signing.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    (keyProps.getProperty(prop) ?: System.getenv(env))?.takeIf { it.isNotBlank() }
val releaseStore = signingValue("storeFile", "KEYSTORE_PATH")
val hasReleaseKey = releaseStore != null && file(releaseStore).exists() &&
    signingValue("storePassword", "KEYSTORE_PASSWORD") != null && signingValue("keyAlias", "KEY_ALIAS") != null

// Partner Mode relay (optional). Read from the LAINE_RELAY_URL / LAINE_RELAY_ANON_KEY environment
// variables, or from --dart-define values of the same names. Empty means Partner sync is off in
// this build (the "Preview Partner View" still works). The anon key is a public client key: the
// relay only exposes five RPCs and stores ciphertext.
fun dartDefine(name: String): String? {
    val raw = project.findProperty("dart-defines") as String? ?: return null
    return raw.split(",").mapNotNull {
        try {
            Base64.getDecoder().decode(it).toString(Charsets.UTF_8)
        } catch (e: IllegalArgumentException) {
            null
        }
    }.firstOrNull { it.startsWith("$name=") }?.substringAfter("=")
}
fun relayValue(name: String): String =
    (System.getenv(name)?.takeIf { it.isNotBlank() } ?: dartDefine(name) ?: "").trim().replace("\"", "")

android {
    namespace = "com.laine.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.laine.app"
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
        buildConfigField("String", "LAINE_RELAY_URL", "\"${relayValue("LAINE_RELAY_URL")}\"")
        buildConfigField("String", "LAINE_RELAY_ANON_KEY", "\"${relayValue("LAINE_RELAY_ANON_KEY")}\"")
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(releaseStore!!)
                storePassword = signingValue("storePassword", "KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "KEY_PASSWORD") ?: signingValue("storePassword", "KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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
    // FileProvider (report PDF, update installer) and NotificationCompat (reminders).
    implementation("androidx.core:core:1.13.1")
    // BiometricPrompt for optional fingerprint / face unlock of the real vault.
    implementation("androidx.biometric:biometric:1.1.0")
}
