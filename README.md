# Chatty — Global Social Network

A social platform with a React web client, a native Android client, and a Supabase backend, delivered
as a **modular monolith**. This repository is the single source of truth for both clients, the
database schema, the API contracts, and the engineering documentation.

> **Project status (2026-12-25):** Application code, database migrations, tests, and CI workflows are
> implemented in the repository and validated locally. The remote Supabase project
> (`eipzeawewoyxtkrxexps`) is reachable for Auth, but migrations `01`–`12` have **not** been applied
> remotely and the `chatty` schema is not yet exposed through the remote Data API. No public
> deployment, Cloudflare configuration, store publication, payments, ads, or push notification
> service is configured. See [Project status](docs/PROJECT_STATUS.md) for the verified breakdown.

## Implemented in this repository

- **Web (`apps/web`)** — React 19, TypeScript, Vite, Tailwind CSS 4. Email/password auth, feed,
  post composer (text, media, polls, visibility, community, quote/repost, location, link), post detail with nested comments and likes, hashtag/user search and trending hashtags from the
  database, profiles with follow/block/mute and editing, stories bar/viewer, direct and group
  messaging with attachments and reactions, communities with roles/join requests/invitations/bans,
  notifications with preferences, settings (theme, privacy, data export, deactivate/reactivate,
  delete account), admin/moderation console, and legal pages. The mobile message view shows one
  pane at a time and the mobile navigation bar scrolls when there are many items.
- **Android (`apps/android`)** — Kotlin, Jetpack Compose, Material 3. Email/password sign-in,
  registration, password recovery, session restore, and sign-out plus feed, stories, post
  composer with image/video upload, comments/replies, likes/bookmarks/reposts/polls, profiles and
  editing, follow/block/mute, search/explore, direct and group messaging with attachments and
  reactions, communities, notifications, settings and account lifecycle, reporting, and the
  moderation queue. All reads and writes use the existing `chatty` tables, RPCs, RLS and Storage
  buckets.
- **Database (`supabase/migrations`)** — 12 ordered SQL migrations for the `chatty` schema with RLS,
  grants, constraints, triggers, and server-side RPCs for all core features, moderation, admin,
  settings, search, account lifecycle, and storage policies.
- **Tests** — Vitest unit/component tests for the web client (9 files, 48 tests); JUnit tests for
  Android (3 files, 4 tests); SQL RLS/RPC tests and Node.js concurrency harness run against a
  disposable PostgreSQL 17 cluster.
- **CI (`.github/workflows`)** — `web.yml`, `android.yml`, and `database.yml`, using SHA-pinned
  actions with least-privilege permissions.

## Repository layout

| Path                  | Purpose                                                                |
| --------------------- | ---------------------------------------------------------------------- |
| `apps/web`            | React + TypeScript + Vite + Tailwind CSS 4 web application             |
| `apps/android`        | Kotlin + Jetpack Compose Android application                           |
| `supabase/migrations` | Ordered `chatty` schema migrations (append-only)                       |
| `supabase/tests`      | Disposable PostgreSQL SQL/RLS/RPC and concurrency tests                |
| `contracts`           | OpenAPI and JSON Schema contracts                                      |
| `docs`                | Architecture, setup, database, security, admin, and operational guides |
| `.github/workflows`   | CI workflows (web, Android, database)                                  |

## Prerequisites

| Tool        | Version                                                          |
| ----------- | ---------------------------------------------------------------- |
| Node.js     | 22.12 or newer (validated with v26.15.1)                         |
| npm         | 10.9 or newer (validated with 11.21.3)                           |
| JDK         | 17 or newer (Android build validated with JDK 27, target JVM 17) |
| Android SDK | Platform API 37 and Build Tools 37.0.0 (target SDK 36)           |
| PostgreSQL  | 17 binaries for local SQL tests (`initdb`, `pg_ctl`, `psql`)     |

## Quick start

### Web

```bash
npm ci
cp apps/web/.env.example apps/web/.env.local   # set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY
npm run dev:web
```

The development server listens on <http://localhost:5173>. Full verification:

```bash
npm run verify:web
```

This runs lint, typecheck, 48 Vitest tests, production build, and Prettier check. See
[Web setup](docs/WEB_SETUP.md).

### Android

```bash
cd apps/android
# provide CHATTY_SUPABASE_URL and CHATTY_SUPABASE_ANON_KEY via env, -P, or untracked local.properties
./gradlew :app:testDebugUnitTest :app:assembleDebug
```

See [Mobile setup](docs/MOBILE_SETUP.md) and [Android README](apps/android/README.md).

### Database validation (local, disposable)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File supabase\tests\run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```

The runner creates a temporary PostgreSQL 17 cluster, applies bootstrap + all migrations (including
the reconciliation fixture for `000006`), runs RPC/RLS SQL tests and the concurrency harness, and
deletes the cluster afterwards. Never point `local_bootstrap.sql` at a shared or remote database.

## Documentation

- [Project status](docs/PROJECT_STATUS.md) — verified implemented vs. remaining work
- [Architecture](docs/ARCHITECTURE.md)
- [Database schema](docs/DATABASE_SCHEMA.md) and [migrations](docs/DATABASE_MIGRATIONS.md)
- [Authentication](docs/AUTHENTICATION.md), [security](docs/SECURITY.md), [storage](docs/STORAGE.md),
  [realtime](docs/REALTIME.md)
- [Web setup](docs/WEB_SETUP.md), [mobile setup](docs/MOBILE_SETUP.md),
  [environment variables](docs/ENVIRONMENT_VARIABLES.md)
- [Testing](docs/TESTING.md), [admin guide](docs/ADMIN_GUIDE.md), [API documentation](docs/API_DOCUMENTATION.md)
- [External services](docs/EXTERNAL_SERVICES.md) and [future deployment](docs/FUTURE_DEPLOYMENT.md)
- Existing standards: [architecture overview](docs/architecture/overview.md),
  [environment configuration](docs/environments.md), [security baseline](docs/standards/security.md),
  [engineering standards](docs/standards/engineering-standards.md),
  [ADR index](docs/adr/README.md)

## Security highlights

- Row Level Security (RLS) and column-level grants are enabled on every exposed table in the
  `chatty` schema. Authorization for moderation, admin, communities, and account lifecycle is
  enforced in SQL RPCs, not just hidden in the UI.
- Only public Supabase URL / publishable key values are used by clients. Never commit service-role
  keys, database passwords, JWT secrets, or signing material; `.env.local` and `local.properties`
  are ignored by Git.
- The repository uses hash-based routing (`#/...`) so no SPA server rewrite rules are required for
  the current static hosting approach.
