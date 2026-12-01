# Android application

Kotlin + Jetpack Compose + Material 3 Android client, organized by Clean Architecture layers inside
a single `:app` Gradle module.

## Toolchain

| Item        | Value                                                   |
| ----------- | ------------------------------------------------------- |
| Gradle      | 9.6.0 (wrapper committed)                               |
| AGP         | 9.5.3 (built-in Kotlin support enabled)                 |
| Kotlin      | 2.4.21 (pinned through the buildscript classpath)       |
| Compose BOM | 2026.09.00 (latest BOM compatible with compileSdk 37.0) |
| compileSdk  | 37                                                      |
| targetSdk   | 36 (Android 16+)                                        |
| minSdk      | 26                                                      |
| Java / JVM  | 17                                                      |

`compileSdk` is 37 because current AndroidX artifacts (Compose 1.13, core-ktx 1.19) require it.
`targetSdk` stays at the approved Android 16 baseline (API 36).

## Local setup

1. Install a JDK 17 or newer (JDK 17 is the validated baseline) and make it available to Gradle.
2. Install Android SDK Platform 36 and 37 plus Build Tools 36.0.0 and 37.0.0.
3. Either export `ANDROID_HOME`, or create an untracked `local.properties` file:

   ```properties
   sdk.dir=C\:\\Users\\you\\AppData\\Local\\Android\\Sdk
   ```

4. Build and test:

   ```bash
   ./gradlew :app:assembleDebug
   ./gradlew :app:testDebugUnitTest
   ```

The `debug` build uses the default debug signing configuration created by the Android SDK. No
release keystore exists in this repository, and release signing is out of scope.

## Package structure

```
com.chatty.app
├── GlobalSocialNetworkApp.kt      Application entry point
├── MainActivity.kt               Compose host activity
├── core/
│   ├── designsystem/theme/       Brand colors and the single Material 3 theme
│   └── logging/                  Logging facade
└── feature/home/
    ├── data/                     Repositories and data sources (future)
    ├── domain/                   Pure Kotlin models and use cases
    └── presentation/             UiState, ViewModel, and Compose screens
```

Dependencies are declared only in `gradle/libs.versions.toml`; module build files reference catalog
aliases. Do not hard-code versions in module scripts.

## Scope of this step

No networking, authentication, persistence, or product UI is implemented. The manifest declares no
`INTERNET` permission yet.
