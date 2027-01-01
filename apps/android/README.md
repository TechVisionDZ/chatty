# Android application

Kotlin + Jetpack Compose + Material 3 Android client, organized by Clean Architecture layers inside
a single `:app` Gradle module. See [`docs/MOBILE_SETUP.md`](../../docs/MOBILE_SETUP.md) for full
setup and feature status.

## Toolchain

| Item        | Value                     |
| ----------- | ------------------------- |
| Gradle      | 9.6.0 (wrapper committed) |
| AGP         | 9.5.3                     |
| Kotlin      | 2.4.21                    |
| Compose BOM | 2026.09.00                |
| compileSdk  | 37                        |
| targetSdk   | 36 (Android 16+)          |
| minSdk      | 26                        |
| JVM target  | 17                        |

`compileSdk` is 37 because current AndroidX artifacts require it; `targetSdk` stays at 36.

## Local setup

1. Install JDK 17 or newer and Android SDK Platform 37 plus Build Tools 37.0.0.
2. Set `ANDROID_HOME` or create an untracked `apps/android/local.properties`:

   ```properties
   sdk.dir=C\:\\Users\\you\\AppData\\Local\\Android\\Sdk
   CHATTY_SUPABASE_URL=https://your-project.supabase.co
   CHATTY_SUPABASE_ANON_KEY=your-publishable-key
   ```

   The Supabase values may instead be provided as Gradle properties (`-PCHATTY_SUPABASE_URL=...`) or
   environment variables of the same names. Only the publishable/anon key belongs in the app; never
   commit real keys. If absent, the app builds and shows setup instructions.

3. Build and test:

   ```bash
   ./gradlew :app:testDebugUnitTest :app:assembleDebug
   ```

   On Windows PowerShell use `.\gradlew.bat`. The local verification passed with 4 unit tests and a
   debug APK. Debug builds use the default Android debug signing key; release signing is not
   configured.

## Implemented

- `core/network/SupabaseClient.kt` — Auth + PostgREST client built from generated `BuildConfig`
  values; `isConfigured` guard.
- `feature/auth` — email/password sign-in, registration, password recovery, session restore,
  sign-out via Supabase Auth.
- `feature/profile` — profile model, PostgREST repository reading `chatty.profiles`, ViewModel,
  Compose profile screen with loading/error/retry and sign-out.
- `MainActivity` — chooses configuration screen, auth flow, or signed-in profile.

The backend's `chatty` schema must be exposed in the remote Data API for the profile read to work
against the hosted project.

## Legacy Phase 01 shell (still tested, not routed)

`feature/home` (`HomeRoute`, `HomeScreen`, `HomeViewModel`, `GetFoundationSnapshotUseCase`) and its
two unit tests remain from the foundation step. `MainActivity` no longer opens `HomeRoute`.

## Firebase push setup

Push notifications use Firebase Cloud Messaging. Place the owner-supplied, git-ignored
`apps/android/app/google-services.json` file in the app module to enable it; without that file the
build still succeeds and push stays disabled. Notification channels, token registration/refresh,
deep links and notification permission handling are implemented. See
[`docs/FIREBASE_SETUP.md`](../../docs/FIREBASE_SETUP.md) for the complete manual checklist. End-to-end
delivery has not been tested yet because no Firebase configuration exists in the repository.
