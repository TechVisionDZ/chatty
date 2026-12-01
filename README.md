# Global Social Network

A social platform with a React web client, a native Android client, and a Supabase backend,
delivered as a **modular monolith**. This repository is the single source of truth for both clients,
the database schema, the API contracts, and the engineering documentation.

> **Project status:** Phase 01, Step 01 — repository foundation only. There are no product features,
> no authentication flow, no remote infrastructure, and no production credentials in this repository.

## Repository layout

| Path           | Purpose                                                                  |
| -------------- | ------------------------------------------------------------------------ |
| `apps/web`     | React + TypeScript + Vite + Tailwind CSS 4 web application.              |
| `apps/android` | Kotlin + Jetpack Compose Android application (MVVM, Clean Architecture). |
| `supabase/`    | Future migrations, local database configuration, and Edge Functions.     |
| `contracts/`   | OpenAPI specifications and shared JSON Schema models.                    |
| `docs/`        | Architecture decisions, engineering standards, and operational docs.     |
| `.github/`     | Future CI/CD workflows (intentionally not created in this step).         |

The detailed rationale is recorded in [`docs/adr/0002-repository-and-module-structure.md`](docs/adr/0002-repository-and-module-structure.md).

## Prerequisites

| Tool           | Version                                                             |
| -------------- | ------------------------------------------------------------------- |
| Node.js        | 22.12 or newer (developed against 26.13.1)                          |
| npm            | 10.9 or newer (developed against 11.20.0)                           |
| JDK            | 17 or newer (developed against Temurin/OpenJDK 17; JDK 27 not used) |
| Android SDK    | Platform API 36 and API 37, Build Tools 36.0.0 and 37.0.0           |
| Android Studio | Current stable (optional, for the Android module)                   |
| Git            | 2.40 or newer                                                       |

## Getting started

### Web

```bash
npm install
cp apps/web/.env.example apps/web/.env.local   # then set the required public values
npm run dev:web
```

The web client validates required public configuration at startup and fails with an actionable
message if a value is missing or malformed. See
[Environment configuration](docs/environments.md) for the variable contract and future CI/deployment
guidance.

The development server listens on <http://localhost:5173>. The verify pipeline is:

```bash
npm run lint:web
npm run typecheck:web
npm run test:web
npm run build:web
npm run format:check
```

The same sequence is available as `npm run verify:web`.

### Android

```bash
cd apps/android
./gradlew :app:assembleDebug
./gradlew :app:testDebugUnitTest
```

Provide the SDK location through the `ANDROID_HOME` environment variable, or create a local
`apps/android/local.properties` file (ignored by Git). See
[`apps/android/README.md`](apps/android/README.md).

## Documentation

- [Architecture overview](docs/architecture/overview.md)
- [Environment configuration](docs/environments.md)
- [Engineering standards](docs/standards/engineering-standards.md)
- [Security policy](docs/standards/security.md)
- [Git and change conventions](docs/standards/git-and-change-management.md)
- [Architecture decision records](docs/adr/README.md)

## Security

- Never commit credentials, tokens, or service-role keys.
- Never generate or commit signing keystores.
- Only the Supabase publishable (client-safe) key may ever be exposed to a client, and only from the
  environment.
- Real environment values belong in untracked `.env.local` files.

See [`docs/standards/security.md`](docs/standards/security.md) for the full baseline.
