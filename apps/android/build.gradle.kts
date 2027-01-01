/**
 * Root build file.
 *
 * AGP 9 compiles Kotlin through its built-in Kotlin support. The explicit
 * kotlin-gradle-plugin classpath entry pins the Kotlin compiler version so the
 * Compose compiler plugin below always matches it.
 */
buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath(libs.kotlin.gradle.plugin)
    }
}

plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.google.services) apply false
}
