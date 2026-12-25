# Testing

All tests run locally; no test points at a shared/remote production database.

## Web (Vitest + Testing Library)

```bash
npm run test:web          # 9 files, 48 tests
npm run verify:web        # lint, typecheck, tests, production build, Prettier check
```

Coverage includes:

- `src/lib/env.test.ts` (existing): config validation and secret rejection.
- `src/lib/format.test.ts`: counts, relative time, file size, hashtags, class names.
- `src/lib/router.test.ts`: hash parsing, defaults, query strings.
- `src/features/social/api.test.ts` (existing): social graph RPC behavior and error handling.
- `src/features/social/components/SocialHome.test.tsx`, `src/pages/HomePage.test.tsx` (existing
  component tests; `HomePage` is no longer the routed entry).
- `src/features/content/api.test.ts`: post creation with media/polls, community visibility override,
  hashtag mapping, likes/bookmarks, poll voting, public media upload path/error handling.
- `src/pages/AdminPage.test.tsx`: server-enforced access message and role lookup errors.
- `src/pages/NotificationsPage.test.tsx`: rendering, preference toggle, read + navigation, mark all.

Tests mock `@/lib/supabase`/feature modules; they do not call the network.

## Database (disposable PostgreSQL 17)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File supabase\tests\run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```

The runner applies `local_bootstrap.sql`, runs migrations `01`–`12` in order (with the stale-counter
reconciliation fixture and assertions around `06`), then executes:

- `social_graph_rpc_test.sql` — follow/block/request/counter RPC behavior and authorization.
- `features_rls_test.sql` — RLS/RPC authorization for migrations 07–12: roles, profiles
  deactivation/suspension visibility, communities, posts/comments/polls/bookmarks, messaging,
  notifications, moderation/admin, search/trending, mutes, account lifecycle/export.
- `run-concurrency-tests.mjs` — three gated races using two concurrent authenticated connections:
  reciprocal follows, and follow racing block in both directions; verifies deadlock freedom, no
  residual follows, blocks persist, counters zero.

Docker is not required. `local_bootstrap.sql` is for disposable databases only. A Linux/CI
equivalent runs in `.github/workflows/database.yml` against a `postgres:17` service container.

## Android (JUnit)

```bash
cd apps/android
./gradlew :app:testDebugUnitTest :app:assembleDebug --console=plain
```

3 files / 4 tests currently: foundation snapshot use case, HomeViewModel snapshot, and
`UserProfileRepositoryTest` (profile JSON parsing and empty-payload failure). The local build also
assembles the debug APK. Release builds/signing and instrumented tests are not configured.

## CI workflows

- `.github/workflows/web.yml` — Node 22, `npm ci`, lint, typecheck, test, build, format check with
  public env values from repository variables or CI placeholders.
- `.github/workflows/android.yml` — JDK 17, Gradle setup, Android SDK platform/build-tools install,
  unit tests + debug assemble, optional test report artifact.
- `.github/workflows/database.yml` — PostgreSQL 17 service, bootstrap + migrations + reconciliation
  - SQL tests + concurrency tests on path changes to `supabase/**` or workflow edits.

The workflows have not yet run on GitHub from this session; local commands were run instead.
