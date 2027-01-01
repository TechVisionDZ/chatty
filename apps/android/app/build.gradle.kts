import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// Firebase is optional until the project owner supplies google-services.json.
// The file is git-ignored and never committed. Without it the app still builds
// and runs, with push disabled.
val googleServicesJsonFile = file("google-services.json")
val firebaseConfigured = googleServicesJsonFile.isFile
if (firebaseConfigured) {
    apply(plugin = "com.google.gms.google-services")
}

val localProperties =
    Properties().apply {
        val file = rootProject.file("local.properties")
        if (file.exists()) {
            file.inputStream().use { load(it) }
        }
    }

fun secretOrEmpty(name: String): String =
    (project.findProperty(name) as String?)
        ?: System.getenv(name)
        ?: localProperties.getProperty(name)
        ?: ""

val supabaseUrl = secretOrEmpty("CHATTY_SUPABASE_URL")
val supabaseAnonKey = secretOrEmpty("CHATTY_SUPABASE_ANON_KEY")

// Release signing credentials come from environment variables only.
// Never store them in Gradle properties, source files or the repository.
val releaseKeystorePath = System.getenv("ANDROID_KEYSTORE_PATH").orEmpty().trim()
val releaseKeystorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD").orEmpty()
val releaseKeyAlias = System.getenv("ANDROID_KEY_ALIAS").orEmpty().trim()
val releaseKeyPassword = System.getenv("ANDROID_KEY_PASSWORD").orEmpty()

val missingReleaseSigningVars =
    buildList {
        if (releaseKeystorePath.isEmpty()) add("ANDROID_KEYSTORE_PATH")
        if (releaseKeystorePassword.isEmpty()) add("ANDROID_KEYSTORE_PASSWORD")
        if (releaseKeyAlias.isEmpty()) add("ANDROID_KEY_ALIAS")
        if (releaseKeyPassword.isEmpty()) add("ANDROID_KEY_PASSWORD")
    }
val releaseSigningConfigured = missingReleaseSigningVars.isEmpty()
val releaseKeystoreFile =
    releaseKeystorePath.takeIf { it.isNotEmpty() }?.let { rootProject.file(it) }

// A signed release is requested by release tasks and aggregate build tasks.
val releaseBuildRequested =
    gradle.startParameter.taskNames.any { requestedTask ->
        val taskName = requestedTask.substringAfterLast(':').lowercase()
        taskName.contains("release") || taskName == "assemble" || taskName == "bundle" || taskName == "build"
    }

if (releaseBuildRequested && !releaseSigningConfigured) {
    throw GradleException(
        "Release signing credentials are missing. A signed release build needs these " +
            "environment variables: ${missingReleaseSigningVars.joinToString(", ")}.",
    )
}

if (releaseBuildRequested && releaseSigningConfigured && releaseKeystoreFile?.isFile != true) {
    throw GradleException(
        "Release keystore file was not found at the path in ANDROID_KEYSTORE_PATH.",
    )
}

fun javaString(value: String): String =
    "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n") + "\""

android {
    namespace = "chatty.techvisiondz.com"
    compileSdk = 37

    defaultConfig {
        applicationId = "chatty.techvisiondz.com"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
        buildConfigField("String", "SUPABASE_URL", javaString(supabaseUrl))
        buildConfigField("String", "SUPABASE_ANON_KEY", javaString(supabaseAnonKey))
        buildConfigField("boolean", "SUPABASE_CONFIGURED", (supabaseUrl.isNotBlank() && supabaseAnonKey.isNotBlank()).toString())
        buildConfigField("boolean", "FIREBASE_CONFIGURED", firebaseConfigured.toString())
    }
    signingConfigs {
        if (releaseSigningConfigured) {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = releaseKeystorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }
    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            isMinifyEnabled = false
            // Signed only when all release signing environment variables are set.
            signingConfig = signingConfigs.findByName("release")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    implementation(platform(libs.androidx.compose.bom))
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)
    implementation(libs.supabase.auth)
    implementation(libs.supabase.postgrest)
    implementation(libs.ktor.client.android)
    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.extended)

    debugImplementation(libs.androidx.compose.ui.tooling)

    testImplementation(libs.junit)
}
