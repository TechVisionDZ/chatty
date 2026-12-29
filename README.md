# Chatty — Global Social Networking Platform

Chatty is a full-featured global social networking platform featuring a React web client, a native Android client, and a Supabase backend, delivered as a **modular monolith**. This repository serves as the single source of truth for both client applications, the database schema, API contracts, and comprehensive engineering documentation.

---

## Project Overview

Chatty bridges web and mobile ecosystems with a unified social experience. It provides real-time messaging, rich media post composition, community management, robust user profiles, admin moderation consoles, and granular privacy controls backed by PostgreSQL Row Level Security (RLS).

---

## Key Features

### Web Client (`apps/web`)
- **Core Experience:** Built with React 19, TypeScript, Vite, and Tailwind CSS 4.
- **Authentication:** Email/password sign-in, registration, and session management.
- **Social Feed:** Rich post composer supporting text, media attachments, polls, visibility settings, community targeting, quote/repost, location tagging, and link previews. Dedicated "For You" and Following feeds with cursor pagination and hashtag/user search.
- **Interactions:** Post details with nested comment threads, comment editing, likes, bookmarks, and reposts.
- **Messaging:** Direct and group messaging with attachments, reactions, thread replies, message editing, older-message pagination, and conversation mute options.
- **Communities:** Group creation, role management, join requests, invitations, and ban enforcement.
- **Profiles & Discovery:** User profiles with follow/block/mute controls, profile editing, stories bar/viewer, and trending hashtags.
- **Notifications & Settings:** Notification center with preferences and realtime updates; settings for theme customization, password changes, privacy toggles, data export, account deactivation/reactivation, and deletion.
- **Administration:** Dedicated admin and moderation consoles with moderation queues and reporting tools.

### Android Client (`apps/android`)
- **Core Experience:** Built with Kotlin, Jetpack Compose, and Material 3.
- **Authentication & Security:** Secure email/password authentication, registration, password recovery via `chatty://reset-password` deep links, session persistence, and secure sign-out.
- **Feed & Composition:** Support for For You and Following feeds, local account-isolated draft saving, stories viewer, and multimedia post composer.
- **Social & Discovery:** People search, community search, profile management, follow/block/mute controls, and reading through optimized profile views (`profiles_public` / `get_my_profile()`).
- **Realtime Messaging:** Direct and group chats powered by Supabase Realtime (with slow polling fallback), message reactions, replies, editing, group member management, and older-message pagination.
- **Notifications & Lifecycle:** In-app notification delivery while running, theme preference persistence, account lifecycle management, and reporting queues.

### Backend & Database (`supabase/migrations`)
- **PostgreSQL Schema:** Ordered SQL migrations implementing the core `chatty` schema.
- **Security & Authorization:** Row Level Security (RLS) policies, column-level grants, constraints, and triggers applied to all tables.
- **Server-Side RPCs:** Encapsulated business logic, admin operations, search functions, moderation queues, and pagination queries executed securely via PL/pgSQL RPCs.

---

## Technology Stack

| Layer | Technologies |
| :--- | :--- |
| **Web Client** | React 19, TypeScript, Vite, Tailwind CSS 4, Vitest |
| **Android Client** | Kotlin, Jetpack Compose, Material 3, Supabase Kotlin SDK, JUnit |
| **Backend & Storage** | Supabase (PostgreSQL 17, Auth, Realtime, Storage, SQL Migrations & RPCs) |
| **Tooling & CI** | GitHub Actions, Node.js, npm, Gradle, PowerShell test harnesses |

---

## Repository Structure

```text
chatty/
├── apps/
│   ├── web/               # React + TypeScript + Vite + Tailwind CSS 4 web app
│   └── android/           # Kotlin + Jetpack Compose Android app
├── supabase/
│   ├── migrations/        # Ordered SQL migrations for the chatty schema
│   └── tests/             # Disposable PostgreSQL test suite & concurrency harness
├── contracts/             # OpenAPI and JSON Schema API contracts
├── docs/                  # Architecture, setup, database, security, and admin guides
└── .github/workflows/     # CI workflows (web, Android, database)
```

---

## Prerequisites

- **Node.js:** v22.12 or newer
- **npm:** v10.9 or newer
- **JDK:** JDK 17 or newer (target JVM 17)
- **Android SDK:** Platform API 37 and Build Tools 37.0.0 (Target SDK 36)
- **PostgreSQL:** PostgreSQL 17 binaries for local SQL testing (`initdb`, `pg_ctl`, `psql`)

---

## Quick Start & Setup Instructions

### Web Application
1. Install dependencies:
   ```bash
   npm ci
   ```
2. Configure environment variables in `apps/web/.env.local`:
   ```env
   VITE_SUPABASE_URL=your_supabase_url
   VITE_SUPABASE_PUBLISHABLE_KEY=your_supabase_publishable_key
   ```
3. Run the development server:
   ```bash
   npm run dev:web
   ```
4. Run verification (lint, typecheck, tests, build):
   ```bash
   npm run verify:web
   ```
   *For detailed instructions, see [Web Setup](docs/WEB_SETUP.md).*

### Android Application
1. Navigate to the Android module (`apps/android`).
2. Provide Supabase credentials (`CHATTY_SUPABASE_URL` and `CHATTY_SUPABASE_ANON_KEY`) via environment variables, Gradle properties, or an untracked `local.properties` file.
3. Build and test:
   ```bash
   ./gradlew :app:testDebugUnitTest :app:assembleDebug
   ```
   *For detailed instructions, see [Mobile Setup](docs/MOBILE_SETUP.md) and [Android README](apps/android/README.md).*

### Database Validation & Local Testing
To run local SQL RLS, RPC, and concurrency tests against a disposable PostgreSQL 17 cluster:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File supabase\tests\run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```
*Note: Never point `local_bootstrap.sql` at a shared or remote database.*

---

## Database Migration Execution vs. Migration-History Synchronization

It is important to distinguish between **migration-history synchronization** and **actual SQL migration execution**:
- **Migration-History Synchronization:** Managing migration tracking tables and version metadata (e.g. `supabase migration history` or CLI tracking states) ensures that deployment pipelines and Supabase CLI tools recognize which migration versions have been recorded as applied.
- **Actual SQL Migration Execution:** The physical execution of SQL DDL/DML statements against the PostgreSQL database engine (creating tables, functions, RLS policies, views, and grants). 

Applying migrations requires executing the SQL migration files directly against the database (via PostgreSQL client, Supabase SQL Editor, or migration runner), whereas synchronization aligns version metadata tracking without re-running idempotent statements if already executed.

---

## Testing

- **Web Tests:** Vitest unit and component test suites (`npm test`).
- **Android Tests:** JUnit unit tests (`./gradlew test`).
- **Database Tests:** SQL RLS/RPC test scripts and Node.js concurrency harnesses executed against isolated PostgreSQL test clusters.

---

## Deployment & Operations

- **Current Status:** Applications and database schemas are fully implemented and verified locally. No automated production deployment or cloud hosting infrastructure is pre-configured in this repository.
- **CI Pipelines:** GitHub Actions workflows (`.github/workflows/`) run automated checks for web, Android, and database components using least-privilege permissions.

---

## Security

- **Row Level Security (RLS):** Enabled and enforced on every table in the `chatty` schema, complemented by strict column-level grants.
- **RPC Authorization:** Sensitive business logic, moderation actions, and community administration are enforced server-side via PL/pgSQL RPCs.
- **Credential Hygiene:** Client applications use strictly public Supabase URLs and publishable/anon keys. Service-role keys, database passwords, and signing secrets are never exposed in client code.
- **Security Reports:** Please report vulnerabilities privately to **[contact@techvisiondz.com](mailto:contact@techvisiondz.com)**.

---

## License & Copyright

- **License:** Proprietary License. See [LICENSE](LICENSE).
- **Copyright:** Copyright © 2026 TECH VISION DZ. All Rights Reserved. Owned by Younes Meliani. See [COPYRIGHT.md](COPYRIGHT.md).
- **Contributing:** See [CONTRIBUTING.md](CONTRIBUTING.md).
