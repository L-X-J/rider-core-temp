plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.icxl.icxl_rtemp_companion"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.icxl.icxl_rtemp_companion"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            proguardFiles("proguard-rules.pro")
            // The JL AAR also carries other ABIs. Don't advertise them when
            // only the arm64 Flutter engine is included in the APK.
            if (project.findProperty("target-platform") == "android-arm64") {
                ndk.abiFilters.retainAll(setOf("arm64-v8a"))
            }
            // Keep the publishing key out of Gradle and Flutter plugins. The release
            // workflow signs the unsigned APK on a separate runner with apksigner.
            signingConfig = if (providers.environmentVariable("RIDER_UNSIGNED_APK").orNull == "1") {
                null
            } else {
                signingConfigs.getByName("debug") // flutter run --release and test APKs
            }
        }
    }
}

dependencies {
    implementation(files("libs/jl_bt_ota_V1.11.0_11015-release.aar"))
}

flutter {
    source = "../.."
}
