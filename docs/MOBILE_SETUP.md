# Mobile Setup (Android)

## Current implementation

The Android client (`apps/android`) is Kotlin + Jetpack Compose + Material 3 in a single `:app`
module using MVVM/Clean Architecture folders. It currently provides:

- Backend configuration guard: if `CHATTY_SUPABASE_URL` / `CHATTY_SUPABASE_ANON_KEY` are blank, the
  app shows setup instructions instead of crashing.
- Authentication via Supabase Auth email/password: sign in, register (username + display name
  metadata), password recovery email, session restore, sign-out.
- Signed-in profile screen that loads the user's row from `chatty.profiles` via PostgREST
  (`app.postgrest.from("chatty", "profiles").select(...) { filter { eq("id", userId) } }`), with
  loading, retry, and error states. If the `chatty` schema is not exposed remotely, the profile
  error card is shown while sign-out remains available.
- `INTERNET` permission in the manifest.

The legacy Phase 01 `HomeRoute` foundation shell remains in the codebase and its unit tests still
run, but `MainActivity` no longer routes to it.

## Not yet implemented on Android

Feed, post composer, comments, stories, messaging, communities, notifications, settings,
moderation/admin, media upload, push notifications, and deep links. The web client is the complete
feature reference and the same Supabase RPCs/RLS can be reused.

## Toolchain

| Item        | Value                     |
| ----------- | ------------------------- |
| Gradle      | 9.6.0 wrapper (committed) |
| AGP         | 9.5.3                     |
| Kotlin      | 2.4.21                    |
| Compose BOM | 2026.09.00                |
| compileSdk  | 37                        |
| targetSdk   | 36                        |
| minSdk      | 26                        |
| JVM target  | 17                        |

## Configuration

Provide the public Supabase values using any of (highest precedence first):

1. Gradle properties: `-PCHATTY_SUPABASE_URL=... -PCHATTY_SUPABASE_ANON_KEY=...`
2. Environment variables with the same names
3. Untracked `apps/android/local.properties`:

```properties
sdk.dir=C\:\\Users\\you\\AppData\\Local\\Android\\Sdk
CHATTY_SUPABASE_URL=https://your-project.supabase.co
CHATTY_SUPABASE_ANON_KEY=your-publishable-key
```

Only the publishable/anon key belongs in the client. Never add a service-role key. The file is
git-ignored. When values are absent the app still builds and displays setup instructions.

## Build and test

```bash
cd apps/android
export ANDROID_HOME="$HOME/AppData/Local/Android/Sdk"   # PowerShell: $env:ANDROID_HOME = ...
./gradlew :app:testDebugUnitTest :app:assembleDebug --console=plain
```

Windows PowerShell: `.\gradlew.bat :app:testDebugUnitTest :app:assembleDebug --console=plain`.
Validated locally: build successful with 4 unit tests passing and a debug APK produced. Release
signing and store packaging are intentionally not configured.

## Backend prerequisite

Remote `chatty` schema exposure is required for the signed-in profile fetch to succeed against the
hosted project. Until then, Auth requests can succeed while the profile card reports an error.
