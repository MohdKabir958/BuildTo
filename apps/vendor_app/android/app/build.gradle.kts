import java.util.Properties
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services") apply false
}

// FCM remains enabled by default. A local debug APK can explicitly omit project-specific Firebase wiring.
val disableFirebaseForDebug = providers.gradleProperty("disableFirebase").orNull == "true"
if (disableFirebaseForDebug && gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    throw GradleException("Firebase may be disabled only for local debug builds. Configure an owned Firebase project for release.")
}
if (!disableFirebaseForDebug) apply(plugin = "com.google.gms.google-services")

val marketBrand = Properties().apply {
    rootProject.file("../../../branding/android.properties").inputStream().use { load(it) }
}

android {
    buildFeatures { compose = true }
    sourceSets.getByName("main").java.srcDir(rootProject.file("../../../packages/grozo_clerk/android/src/main/kotlin"))
    namespace = "site.kraveo.vendor"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications uses java.time APIs that need desugaring on older Android versions.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        manifestPlaceholders["GROZO_AUTH_MODE"] = providers.environmentVariable("GROZO_AUTH_MODE").getOrElse("legacy")
        manifestPlaceholders["CLERK_PUBLISHABLE_KEY"] = providers.environmentVariable("CLERK_PUBLISHABLE_KEY").getOrElse("")
        applicationId = marketBrand.getProperty("vendor.applicationId")
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val signingKeys = listOf("ANDROID_KEYSTORE_PATH", "ANDROID_KEYSTORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD")
    val releaseRequested = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
    if (releaseRequested && signingKeys.any { System.getenv(it).isNullOrBlank() }) {
        throw GradleException("Release requires an owned keystore: configure ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD.")
    }
    // Shared staging keystore (scripts/qa/prepare_staging_signing.sh):
    // one stable signer for both apps' profile builds so CI can pin it.
    // All four env values or none; partial wiring fails instead of
    // silently falling back to the ephemeral debug key. With none set
    // the profile build keeps the debug signer and CI labels it
    // UNPINNED. Release signing below is separate and unchanged.
    val stagingKeys = listOf(
        "SPLYZO_STAGING_KEYSTORE_PATH", "SPLYZO_STAGING_KEYSTORE_PASSWORD",
        "SPLYZO_STAGING_KEY_ALIAS", "SPLYZO_STAGING_KEY_PASSWORD")
    val stagingPresent = stagingKeys.filter { !System.getenv(it).isNullOrBlank() }
    if (stagingPresent.isNotEmpty() && stagingPresent.size != stagingKeys.size) {
        throw GradleException(
            "Partial shared staging signing env: set all of " +
            stagingKeys.joinToString(", ") + " or none.")
    }
    val useStagingSigner = stagingPresent.size == stagingKeys.size
    signingConfigs {
        create("ownedRelease") {
            System.getenv("ANDROID_KEYSTORE_PATH")?.let { storeFile = file(it) }
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
        if (useStagingSigner) {
            create("sharedStaging") {
                storeFile = file(System.getenv("SPLYZO_STAGING_KEYSTORE_PATH"))
                storePassword = System.getenv("SPLYZO_STAGING_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("SPLYZO_STAGING_KEY_ALIAS")
                keyPassword = System.getenv("SPLYZO_STAGING_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("ownedRelease")
        }
        if (useStagingSigner) {
            getByName("profile") {
                signingConfig = signingConfigs.getByName("sharedStaging")
            }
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// Official native Clerk UI includes the core API; no community Flutter auth package.
dependencies {
    implementation("com.clerk:clerk-android-ui:1.2.1")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.10.0")
    implementation(platform("androidx.compose:compose-bom:2026.06.01"))
    implementation("androidx.compose.material3:material3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
}
