import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import org.jetbrains.kotlin.konan.properties.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val agpMajorVersion = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION
    .substringBefore('.')
    .toInt()
val builtInKotlinProperty = providers.gradleProperty("android.builtInKotlin").orNull
val isBuiltInKotlinEnabled = agpMajorVersion >= 9 &&
        (builtInKotlinProperty == null || builtInKotlinProperty.toBoolean())
if (!isBuiltInKotlinEnabled) {
    apply(plugin = "org.jetbrains.kotlin.android")
}

android {
    namespace = "com.example.piliplus"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.piliplus.a"
        minSdk = flutter.minSdkVersion
        // targetSdk 28 keeps app_data_file execve() allowed on Android 10-16 without Root
        // so PRoot and user-downloaded proxy CLI binaries can execute cleanly.
        targetSdk = 28
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    lint {
        // targetSdk is pinned to 28 intentionally for execve() under app_data_file;
        // prevent AGP lintVitalAnalyzeRelease from aborting release APKs on ExpiredTargetSdkVersion.
        checkReleaseBuilds = false
        abortOnError = false
        disable += setOf("ExpiredTargetSdkVersion", "OldTargetApi")
    }

    packagingOptions.jniLibs.useLegacyPackaging = true

    val keyProperties = Properties().also {
        val properties = rootProject.file("key.properties")
        if (properties.exists())
            it.load(properties.inputStream())
    }

    val defaultKeystore = file("piliplus_release.jks")
    val customStorePath = keyProperties.getProperty("storeFile")?.trim()?.takeIf { it.isNotEmpty() }
    val customKeystore = customStorePath?.let { file(it) }?.takeIf { it.exists() && it.length() > 0L }
    val config = if (customKeystore != null) {
        signingConfigs.create("release") {
            storeFile = customKeystore
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            enableV1Signing = true
            enableV2Signing = true
        }
    } else if (defaultKeystore.exists() && defaultKeystore.length() > 0L) {
        signingConfigs.create("release") {
            storeFile = defaultKeystore
            storePassword = "piliplus"
            keyAlias = "piliplus"
            keyPassword = "piliplus"
            enableV1Signing = true
            enableV2Signing = true
        }
    } else {
        error("Missing Android release keystore: android/app/piliplus_release.jks")
    }

    buildFeatures {
        if (project.hasProperty("dev")) {
            resValues = true
        }
    }

    buildTypes {
        all {
            signingConfig = config ?: signingConfigs["debug"]
        }
        release {
            if (project.hasProperty("dev")) {
                applicationIdSuffix = ".dev"
                resValue(
                    type = "string",
                    name = "app_name",
                    value = "PiliPlus-A dev",
                )
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ".debug"
        }
    }

    applicationVariants.all {
        val variant = this
        variant.outputs.forEach { output ->
            (output as ApkVariantOutputImpl).versionCodeOverride = flutter.versionCode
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
