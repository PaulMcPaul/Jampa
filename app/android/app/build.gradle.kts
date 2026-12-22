import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Notifiche push: serve il file google-services.json scaricato da Firebase
// (va messo in android/app/). Senza il file l'app si costruisce lo stesso,
// ma non riceve le push.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// Firma dell'app e chiave Google Maps: stanno in android/key.properties, fuori
// dal repository. Senza il file l'app si costruisce lo stesso, con la firma di
// prova e la mappa vuota.
val segreti = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val firmaPresente = segreti.getProperty("storeFile") != null

android {
    namespace = "it.jampa.jampa"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "it.jampa.jampa"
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
        manifestPlaceholders["mapsApiKey"] =
            segreti.getProperty("MAPS_API_KEY") ?: "CHIAVE_MANCANTE"
    }

    signingConfigs {
        if (firmaPresente) {
            create("jampa") {
                storeFile = rootProject.file(segreti.getProperty("storeFile"))
                storePassword = segreti.getProperty("storePassword")
                keyAlias = segreti.getProperty("keyAlias")
                keyPassword = segreti.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (firmaPresente) "jampa" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Posizione con l'app chiusa (PosizioneSfondo.kt); stessa versione di geolocator.
    implementation("com.google.android.gms:play-services-location:21.2.0")
}

flutter {
    source = "../.."
}
