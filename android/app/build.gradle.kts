// `import java.util.Properties` is required: inside a Gradle Kotlin script the
// bare name `java` resolves to the Java plugin extension, so `java.util.X`
// silently fails to resolve.
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Processes google-services.json into Firebase resources. Applied after the
    // Flutter plugin so the Android plugin it hooks into is already present.
    id("com.google.gms.google-services")
}

// Release signing material lives outside version control — see android/key.properties.
val keystoreProperties = Properties()
run {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "dev.focusforge.focusforge"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // The goal widgets use java.time on Android 7/7.1 as well as newer
        // devices. Desugar those APIs for our minimum SDK 24.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.focusforge.focusforge"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystoreProperties.getProperty("storeFile") != null) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
            // All three schemes on purpose:
            //  v1 (JAR)      — required by Android 6 and below (minSdk is 24, so
            //                  it is only a compatibility belt-and-braces here).
            //  v2 (APK Sig)  — Android 7+; whole-file integrity, faster verify.
            //  v3 (APK Sig)  — Android 9+; adds key rotation support.
            // AGP disables v1 by default once minSdk >= 24, so it is forced on.
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    buildTypes {
        release {
            isDebuggable = false
            signingConfig = signingConfigs.getByName("release")
            // Flutter supplies the optimized Android defaults and its plugin
            // consumer rules. Keep R8 enabled so Play receives its metadata
            // and the exact mapping for this bundle.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }
        }
    }

    // Native libraries are stored compressed. The universal APK people
    // sideload carries three ABIs (about 77 MB uncompressed, which put the
    // file near 90 MB); compressed it stays well under 85 MB, and Android
    // unpacks only the phone's own ABI when installing.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}

// The delivered file says what it is — `focusforge-1.0.0.apk`, not
// `app-release.apk`. A copy rather than a rename: the Flutter tool reads the
// APK it expects at the path it expects, and the build directory carries both
// names. The version is the app's own, so the two cannot drift apart.
//
// It hangs off the assemble task rather than being a task of its own: a task
// that declares `outputs/flutter-apk` as an output has Gradle's stale-output
// cleanup delete the `app-release.apk` the Flutter plugin puts there.
tasks.matching { it.name == "assembleRelease" }.configureEach {
    doLast {
        copy {
            from(layout.buildDirectory.file("outputs/apk/release/app-release.apk"))
            into(layout.buildDirectory.dir("outputs/flutter-apk"))
            rename { "focusforge-${flutter.versionName}.apk" }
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

android {
    testOptions { unitTests.isReturnDefaultValues = true }
}
dependencies {
    // Fix GHSA-xxph-c9ww-hj94 in the transitive Firebase/Guava graph.
    implementation("com.google.guava:guava:33.7.2-android")
    implementation("androidx.activity:activity-ktx:1.13.0")
    implementation("androidx.core:core:1.17.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

configurations.configureEach {
    if (name.contains("RuntimeClasspath", ignoreCase = true)) {
        exclude(group = "com.google.firebase", module = "firebase-appcheck-safetynet")
        exclude(group = "com.google.android.gms", module = "play-services-safetynet")
    }
}
