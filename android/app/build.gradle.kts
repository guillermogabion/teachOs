plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.teacheros"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.teacheros"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // minSdk = flutter.minSdkVersion
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters += "arm64-v8a"  // or whichever your test device/emulator uses
        }
    }

    // teachos.gguf must not be deflate-compressed inside the APK:
    // AssetManager.openFd() (used by ModelAssetChannelHandler.kt) throws
    // on a compressed zip entry, since a compressed entry has no fixed
    // byte offset/length to hand back. This also avoids decompression
    // overhead on every native read.
    androidResources {
        noCompress += "gguf"
    }

    buildTypes {
        release {
            // Made explicit rather than relying on whatever implicit
            // default was making :app:minifyReleaseWithR8 run — R8 was
            // clearly shrinking (hence the missing-class failure) even
            // though this file never said so.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Official OpenCV Android SDK, published directly to Maven Central
    // since OpenCV 4.9.0 -- no local module import needed. Check
    // https://central.sonatype.com/artifact/org.opencv/opencv for whatever
    // is newest when you build this.
    implementation("org.opencv:opencv:4.11.0")
    implementation("org.tensorflow:tensorflow-lite:2.14.0")
    implementation(files("libs/llama-cpp-dart.aar"))
}