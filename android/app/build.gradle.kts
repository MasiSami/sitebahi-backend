import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Release signing
//
// SITEBAHI is sideloaded, not published to the Play Store. That makes the
// signing key more important than usual, not less: Android will refuse to
// install an update whose signature differs from the installed copy, so every
// release has to be signed with the SAME key or users must uninstall (and lose
// nothing, since data survives — but it is still a bad experience).
//
// The key is never committed. Put it in android/key.properties:
//
//     storeFile=C:/keys/sitebahi.jks
//     storePassword=...
//     keyAlias=sitebahi
//     keyPassword=...
//
// If that file is absent the build falls back to the debug key so that
// `flutter run --release` and a quick test APK still work. A fallback build
// prints a warning rather than failing, but it must not be the one handed out.
// ---------------------------------------------------------------------------
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKey = keystorePropertiesFile.exists()
if (hasReleaseKey) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.sitebahi.sitebahi"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.sitebahi.sitebahi"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // The app ships one language and formats its own money and dates, so
        // the bundled resource languages are trimmed to keep the APK small.
        resourceConfigurations += listOf("en")
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String?
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "SITEBAHI: android/key.properties not found — signing the release build with " +
                        "the DEBUG key. Do not distribute this APK."
                )
                signingConfigs.getByName("debug")
            }
            // Dart is already compiled to native code; this shrinks the small
            // Java/Kotlin plugin layer and strips unused resources.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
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
