import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing — keystore env contract. The keystore is NEVER in the repo;
// `tools/release-secrets.sh` materializes a RAM-disk keystore.properties and
// exports the env vars (KEYSTORE_PROPERTIES points at that file).
val keystoreProps = Properties().apply {
    val f = System.getenv("KEYSTORE_PROPERTIES")?.let { File(it) }
    if (f != null && f.isFile) f.inputStream().use { load(it) }
}
fun keyProp(prop: String, env: String): String? =
    keystoreProps.getProperty(prop) ?: System.getenv(env)
val keystoreEnv = mapOf(
    "ANDROID_KEYSTORE_PATH" to keyProp("storeFile", "ANDROID_KEYSTORE_PATH"),
    "ANDROID_KEYSTORE_PASSWORD" to keyProp("storePassword", "ANDROID_KEYSTORE_PASSWORD"),
    "ANDROID_KEYSTORE_ALIAS" to keyProp("keyAlias", "ANDROID_KEYSTORE_ALIAS"),
    "ANDROID_KEY_ALIAS_PASSWORD" to keyProp("keyPassword", "ANDROID_KEY_ALIAS_PASSWORD"),
)
val releaseSigningConfigured = keystoreEnv.values.all { !it.isNullOrBlank() }

android {
    namespace = "com.qallariy.ruway"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications uses java.time and friends, which need
        // the desugared core library on minSdk 21.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.qallariy.ruway"
        // sherpa_onnx's Android plugin declares minSdk 21.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Per-environment flavors. Every flavor keeps applicationId
    // "com.qallariy.ruway" (an applicationIdSuffix would break the store
    // identity). AGP reserves product-flavor names starting with "test", so the
    // testing environment's flavor is "dev". Only one flavor is installable at
    // a time.
    flavorDimensions += "env"
    productFlavors {
        create("dev") { dimension = "env" }
        create("staging") { dimension = "env" }
        create("prod") { dimension = "env" }
    }

    signingConfigs {
        if (releaseSigningConfigured) {
            create("release") {
                storeFile = file(keystoreEnv.getValue("ANDROID_KEYSTORE_PATH")!!)
                storePassword = keystoreEnv.getValue("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = keystoreEnv.getValue("ANDROID_KEYSTORE_ALIAS")
                keyPassword = keystoreEnv.getValue("ANDROID_KEY_ALIAS_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Debug builds keep the default debug signing; release NEVER falls
            // back to the debug key (see the guard below).
            signingConfig = if (releaseSigningConfigured)
                signingConfigs.getByName("release")
            else
                null
        }
    }
}

// Fail-fast guard: with any keystore env unset, or the keystore file missing,
// every release-packaging task dies before producing an unsigned artifact.
val releaseKeystoreFile: File? =
    keystoreEnv["ANDROID_KEYSTORE_PATH"]?.let { if (it.isBlank()) null else File(it) }
// Product flavors make every packaging task carry the flavor in its name
// (`bundleDevRelease`, `packageProdRelease`, ...), so match the release suffix
// rather than the unflavored names.
tasks.matching {
    it.name.matches(Regex("^(assemble|bundle|package)\\w*Release\$"))
}.configureEach {
    doFirst {
        val missing = keystoreEnv.filterValues { it.isNullOrBlank() }.keys
        if (missing.isNotEmpty()) {
            throw GradleException(
                "Android release signing is not configured: set ANDROID_KEYSTORE_PATH, " +
                    "ANDROID_KEYSTORE_ALIAS, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS_PASSWORD " +
                    "(or KEYSTORE_PROPERTIES from tools/release-secrets.sh). " +
                    "Release builds NEVER fall back to the debug key."
            )
        }
        if (releaseKeystoreFile == null || !releaseKeystoreFile.isFile) {
            throw GradleException(
                "Android release signing keystore not found at " +
                    "'${keystoreEnv["ANDROID_KEYSTORE_PATH"]}' (ANDROID_KEYSTORE_PATH). " +
                    "Keep the .jks in the vault — never in the repo."
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}

// ── Workaround: strip dev-only integration_test from GeneratedPluginRegistrant ──
// Flutter's `flutter pub get` generates GeneratedPluginRegistrant.java listing all
// plugins including dev dependencies. The integration_test plugin's native code
// is excluded from release builds by the Flutter Gradle Plugin, but the registrant
// still references it, causing a compilation error.
// https://github.com/flutter/flutter/issues/56591
tasks.whenTaskAdded {
    if (name.startsWith("compileRelease") && name.endsWith("WithJavac")) {
        doFirst {
            val registrant = file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java")
            if (registrant.exists()) {
                val cleaned = registrant.readText().replace(
                    Regex(
                        """\s*try \{\s*flutterEngine\.getPlugins\(\)\.add\(new dev\.flutter\.plugins\.integration_test\.IntegrationTestPlugin\(\)\);\s*\} catch \(Exception e\) \{\s*Log\.e\(TAG, "Error registering plugin integration_test, dev\.flutter\.plugins\.integration_test\.IntegrationTestPlugin", e\);\s*\}"""
                    ),
                    ""
                )
                registrant.writeText(cleaned)
            }
        }
    }
}
