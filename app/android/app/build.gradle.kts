import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from environment variables (CI) or from
// android/key.properties (local, git-ignored). Without either, release builds
// fall back to the debug key so `flutter run --release` keeps working.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

fun signingValue(env: String, property: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() } ?: keyProperties.getProperty(property)

val releaseStoreFile = signingValue("ZENI_KEYSTORE_PATH", "storeFile")

android {
    namespace = "io.github.quentinemusee.zeni"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.quentinemusee.zeni"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = signingValue("ZENI_KEYSTORE_PASSWORD", "storePassword")
                keyAlias = signingValue("ZENI_KEY_ALIAS", "keyAlias")
                keyPassword = signingValue("ZENI_KEY_PASSWORD", "keyPassword")
            }
        }
    }

    flavorDimensions += "environment"
    productFlavors {
        create("dev") {
            dimension = "environment"
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
            manifestPlaceholders["appName"] = "Zeni Dev"
            manifestPlaceholders["bankReturnPath"] = "/dev/bank/return"
            manifestPlaceholders["invitePath"] = "/dev/invite"
            manifestPlaceholders["authLinksPath"] = "/dev/auth/"
        }
        create("prod") {
            dimension = "environment"
            manifestPlaceholders["appName"] = "Zeni"
            manifestPlaceholders["bankReturnPath"] = "/bank/return"
            manifestPlaceholders["invitePath"] = "/invite"
            manifestPlaceholders["authLinksPath"] = "/auth/"
        }
    }

    // The layouts of the widget are tried without a phone.
    testOptions.unitTests.isIncludeAndroidResources = true

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation(platform("com.google.firebase:firebase-bom:35.3.0"))
    // CrashReports.kt
    implementation("com.google.firebase:firebase-crashlytics")
    // Pushes.kt
    implementation("com.google.firebase:firebase-messaging")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
}

flutter {
    source = "../.."
}
