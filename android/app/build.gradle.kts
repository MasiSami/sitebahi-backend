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
// The same key signs the sideloaded APKs and the Play bundle. That makes it
// more important than usual, not less: Android refuses to install an update
// whose signature differs from the installed copy, and Play refuses an upload
// signed with anything but the key the first upload used. Lose this file and
// the listing can only ever be replaced by a new one under a new package name.
//
// (Play App Signing re-signs the delivered APKs with Google's own key, but the
// *upload* key is still this one and is still unrecoverable if lost.)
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

    // Pinned, not inherited from `flutter.*`.
    //
    // Play enforces a floor on targetSdk for every new upload and raises it each
    // August, so the number that a release was tested against has to be a fact
    // in this file rather than whatever the installed Flutter happened to default
    // to on the day. It also means `flutter upgrade` cannot silently change the
    // API level of a build that is already live.
    //
    // targetSdk 36 = Android 16, comfortably above Play's current floor (35).
    // minSdk 24 = Android 7.0, which is Flutter's own floor and still covers
    // essentially every phone a site supervisor is carrying.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.sitebahi.sitebahi"
        minSdk = 24
        targetSdk = 36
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
