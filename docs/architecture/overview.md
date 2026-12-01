# Architecture Overview

## 1. Shape

Global Social Network is a **modular monolith**:

- One repository, one backend platform (Supabase), two first-party clients (web and Android).
- Modules are separated by boundaries in code and by directories in the repository — not by
  independently deployed services.
- No microservices, no Backend-for-Frontend, and no separate API gateway. Supabase provides
  authentication, Postgres, storage, and Edge Functions directly to the clients.

```
┌──────────────────────┐      ┌──────────────────────┐
│  apps/web (React)    │      │ apps/android (Kotlin)│
└──────────┬───────────┘      └──────────┬───────────┘
           │  HTTPS / supabase-js        │  HTTPS / supabase-kt (future)
           └──────────────┬──────────────┘
                          ▼
             ┌──────────────────────────┐
             │ Supabase                 │
             │  • Auth                  │
             │  • Postgres + RLS        │
             │  • Storage               │
             │  • Edge Functions        │
             └──────────────────────────┘
                          ▲
                          │ OpenAPI / JSON Schema
                    ┌─────┴─────┐
                    │ contracts │
                    └───────────┘
```

Web hosting and edge delivery are provided by Cloudflare in a later phase. No hosting,
DNS, or deployment configuration is part of this foundation.

## 2. Technology baseline

| Layer            | Technology                                                   |
| ---------------- | ------------------------------------------------------------ |
| Web              | React 19, TypeScript, Vite, Tailwind CSS 4                   |
| Android          | Kotlin, Jetpack Compose, Material 3, Gradle Kotlin DSL       |
| Android platform | compileSdk 37, targetSdk 36 (Android 16+), minSdk 26         |
| Backend          | Supabase (Postgres, Auth, Storage, Edge Functions)           |
| Edge/hosting     | Cloudflare (future phase)                                    |
| Contracts        | OpenAPI 3.1 and JSON Schema                                  |
| CI/CD            | GitHub Actions (future phase, intentionally not created yet) |

## 3. Web module organization

```
apps/web/src
├── app/          Application composition root (providers, shell wiring)
├── components/   Shared presentational components
│   ├── layout/   Structural chrome (shell, header, footer)
│   └── ui/       Reusable primitives (badges, buttons)
├── pages/        Route-level screens
├── features/     Future domain modules (auth, feed, messaging, ...)
├── lib/          Framework-agnostic utilities (environment, logging)
└── test/         Test setup shared by Vitest
```

Rules:

- `pages` may compose `components` and `features`; `components` must not import from `pages`.
- `features` stay self-contained: their internal data/domain/presentation code lives inside the
  feature directory and is exposed through a small public surface.
- `lib` contains no React code and no product logic.
- Imports use the `@/` alias, which maps to `apps/web/src`.

## 4. Android module organization

A single `:app` Gradle module for the foundation, organized by layer inside the module so that
extraction into Gradle modules stays mechanical if scale requires it:

```
apps/android/app/src/main/kotlin/com/chatty/app
├── GlobalSocialNetworkApp.kt      Application entry point
├── MainActivity.kt               Compose host activity
├── core/
│   ├── designsystem/theme/       Color, typography, and Material 3 theme
│   └── logging/                  Thin logging facade
└── feature/
    └── home/
        ├── data/                 Repositories and data sources (future)
        ├── domain/               Pure Kotlin models and use cases
        └── presentation/         State, ViewModel, and Compose screens
```

Rules:

- `presentation` → `domain` only; `domain` is pure Kotlin with no Android or framework imports.
- `data` implements domain interfaces and is the only layer allowed to talk to Supabase.
- Compose screens are stateless functions; state is hoisted into a `ViewModel` that exposes a
  single immutable `UiState` via `StateFlow`.
- UI strings live in `res/values/strings.xml`; no hard-coded user-facing text in composables
  beyond previews.

## 5. Backend and contracts

- `supabase/migrations` will hold ordered, immutable SQL migrations.
- `supabase/functions` will hold Deno-based Edge Functions when a server-side need is approved.
- `contracts/openapi` and `contracts/schemas` define the cross-client API contract; clients must
  not invent shapes that are not present in the contract.
- Database roles and privilege defaults are governed by
  [ADR-0001](adr/0001-database-roles-and-privileges.md).

No Supabase project, migration, or Edge Function is created in this step.

## 6. Environment configuration

- Web clients read public configuration only from `VITE_*` variables. The required values are
  `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`; `VITE_API_BASE_URL` is optional.
- The parser fails fast at startup when required values are missing, a URL is malformed or not
  HTTP(S), a URL contains embedded credentials, or a value looks like a service-role/secret key.
- Android clients will read configuration from build-time values supplied by CI, never from
  committed secrets.
- Supabase service-role keys and signing keys must never leave the server or a secure CI secret
  store.
- Safe examples live in `apps/web/.env.example`; real values live in untracked files.
- See [Environment configuration](../environments.md) for local, GitHub Actions, and Cloudflare
  guidance.
