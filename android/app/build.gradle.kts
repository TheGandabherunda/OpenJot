import java.io.FileInputStream
import java.util.Properties

val keystoreProperties = Properties()
val keystorePropertiesFile = project.rootProject.file("key.properties")

if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "org.thegandabherunda.openjot"
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    lint {
        checkReleaseBuilds = false
    }

    defaultConfig {
        applicationId = "org.thegandabherunda.openjot"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystoreProperties.isNotEmpty()) {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        getByName("release") {
            if (keystoreProperties.isNotEmpty()) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            dependenciesInfo {
                includeInApk = false
                includeInBundle = false
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.concurrent:concurrent-futures:1.2.0")
}

// Keep app-*-release.apk intact for Flutter CLI, while also emitting
// versioned copies (e.g. OpenJot-v2.0.0-arm64-v8a-release.apk) locally.
val releaseVersionName = flutter.versionName
val releaseApkDir = layout.buildDirectory.dir("outputs/apk/release")
val flutterApkDir = layout.buildDirectory.dir("outputs/flutter-apk")
tasks.matching { it.name == "assembleRelease" }.configureEach {
    doLast {
        val srcDir = releaseApkDir.get().asFile
        val dstDir = flutterApkDir.get().asFile
        dstDir.mkdirs()
        srcDir.listFiles()
            ?.filter { it.isFile && it.name.startsWith("app-") && it.name.endsWith("-release.apk") }
            ?.forEach { apk ->
                val targetName = "OpenJot-v$releaseVersionName-${apk.name.removePrefix("app-")}"
                apk.copyTo(dstDir.resolve(targetName), overwrite = true)
            }
        val singleApk = srcDir.resolve("app-release.apk")
        if (singleApk.isFile) {
            singleApk.copyTo(
                dstDir.resolve("OpenJot-v$releaseVersionName-release.apk"),
                overwrite = true,
            )
        }
    }
}
