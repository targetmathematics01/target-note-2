import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = rootProject.file(System.getenv("TARGET_NOTE_SIGNING") ?: "../../.target-note-signing-v2/signing.properties")
val credentials = Properties()
if (signingFile.exists()) signingFile.inputStream().use { credentials.load(it) }

kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

android {
    namespace = "com.targetmathematics.target_note_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }



    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.targetmathematics.target_note_app.v2"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("v2Release") {
            if (signingFile.exists()) {
                storeFile = signingFile.parentFile.resolve(credentials.getProperty("storeFile"))
                keyAlias = credentials.getProperty("keyAlias")
                storePassword = credentials.getProperty("storePassword")
                keyPassword = credentials.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("v2Release")
            proguardFiles("proguard-rules.pro")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(files("libs/tesseract4android-4.8.0.aar"))
}
