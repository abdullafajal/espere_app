import java.util.Base64

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// Auto-track payments needs a NotificationListenerService. Play Protect blocks sideloaded
// installs (website APK) of apps that declare one, so website builds pass
//   flutter build apk --release -P espere.autoTrack=false
// which removes the listener from the release manifest (see src/sideload/AndroidManifest.xml).
// Play Store builds, debug and `flutter run` keep the feature (default: true).
val autoTrackEnabled = (project.findProperty("espere.autoTrack") as String?)?.toBoolean() ?: true

// Google Play builds (`-P espere.play=true`): the app id is in.espere.app (Play does not take
// com.example ids) and they are signed with the private upload key. Website and test APKs keep
// com.example.espere_app, so phones that installed Espere from the website keep updating.
val playBuild = (project.findProperty("espere.play") as String?)?.toBoolean() ?: false

// Ads (one banner in Reports) exist only in Play builds that also pass both AdMob ids. The ids and
// the switch are dart-defines, read here too, so the Dart code and the manifest always agree:
//   --dart-define=ESPERE_PLAY=true --dart-define=ADMOB_APP_ID=... --dart-define=ADMOB_BANNER_ID=...
//   --dart-define=ADS_ENABLED=false turns every ad off. Without the ids ads are off too.
val dartDefines: Map<String, String> =
    ((project.findProperty("dart-defines") as String?) ?: "")
        .split(",")
        .filter { it.isNotBlank() }
        .map { String(Base64.getDecoder().decode(it)) }
        .associate { it.substringBefore("=") to it.substringAfter("=", "") }
if (dartDefines["ESPERE_PLAY"] == "true" && !playBuild) {
    error("ESPERE_PLAY is only for Google Play builds: pass -P espere.play=true with it.")
}
val admobAppId = dartDefines["ADMOB_APP_ID"].orEmpty()
val adsBuild = playBuild &&
    dartDefines["ESPERE_PLAY"] == "true" &&
    dartDefines["ADS_ENABLED"] != "false" &&
    Regex("ca-app-pub-\\d{16}~\\d{10}").matches(admobAppId) &&
    Regex("ca-app-pub-\\d{16}/\\d{10}").matches(dartDefines["ADMOB_BANNER_ID"].orEmpty())

android {
    namespace = "com.example.espere_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // The code's package (namespace) stays com.example.espere_app; only the id people install changes.
        applicationId = if (playBuild) "in.espere.app" else "com.example.espere_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Google's official test app id unless this is a Play build with ads.
        manifestPlaceholders["admobAppId"] =
            if (adsBuild) admobAppId else "ca-app-pub-3940256099942544~3347511713"
    }

    sourceSets {
        if (!autoTrackEnabled) {
            getByName("release").manifest.srcFile("src/sideload/AndroidManifest.xml")
        } else if (!adsBuild) {
            getByName("release").manifest.srcFile("src/noads/AndroidManifest.xml")
        }
    }

    // Release APKs (website, GitHub Actions and laptop builds alike) are signed with the key in
    // android/app/ci-test.keystore, so every APK can be installed over the website one and
    // Google Sign-In works (its SHA-1 is registered in Firebase). Pass
    // -P espere.ciSigning=false to sign with the local debug key instead.
    // The key is in the repository: never use it as the Play Store upload key.
    val ciSigning = (project.findProperty("espere.ciSigning") as String?)?.toBoolean() ?: true
    // Google Play builds (`flutter build appbundle -P espere.play=true`) are signed with the
    // private upload key instead. It never lives in the repository: the "Build Play bundle"
    // workflow writes it from the UPLOAD_KEYSTORE_BASE64 secret, with its passwords from
    // UPLOAD_STORE_PASSWORD / UPLOAD_KEY_PASSWORD / UPLOAD_KEY_ALIAS (env variables here).
    val playSigning = playBuild
    val uploadStore = System.getenv("UPLOAD_KEYSTORE_PATH")
    signingConfigs {
        create("ciTest") {
            storeFile = file("ci-test.keystore")
            storePassword = "espere-ci-test"
            keyAlias = "ci-test"
            keyPassword = "espere-ci-test"
        }
        if (playSigning) {
            create("upload") {
                storeFile = file(uploadStore ?: error("UPLOAD_KEYSTORE_PATH is not set (Play build)."))
                storePassword = System.getenv("UPLOAD_STORE_PASSWORD")
                keyAlias = System.getenv("UPLOAD_KEY_ALIAS")
                keyPassword = System.getenv("UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                when {
                    playSigning -> "upload"
                    ciSigning -> "ciTest"
                    else -> "debug"
                }
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // On-device text recognition for shared receipt screenshots (model via Play services,
    // so the APK stays small). Images never leave the phone.
    implementation("com.google.android.gms:play-services-mlkit-text-recognition:19.0.1")
}

configurations.all {
    resolutionStrategy.eachDependency {
        if (requested.group == "androidx.glance" && requested.name == "glance-appwidget") {
            useVersion("1.1.0")
            because("1.3.0-alpha01 requires compileSdk 37")
        }
        if (requested.group == "androidx.compose.remote" && requested.name == "remote-creation-android") {
            useVersion("1.0.0-alpha09")
            because("alpha11 requires compileSdk 37")
        }
    }
}
