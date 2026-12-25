# Project Status

Verified on 2026-12-25 from the local working tree. Nothing in this document claims remote changes
that were not performed.

## A. Initial audit (summary)

The starting repository was the Phase 01/03 foundation: a React/Vite/Tailwind web shell with
environment validation, a Kotlin/Compose Android shell, Supabase migrations `01`–`06` written but
unapplied remotely, a SQL test runner for those migrations, and no GitHub Actions workflows. The
remote project `eipzeawewoyxtkrxexps` responded to `/auth/v1/health` (200), while `public.profiles`
returned 404 and `chatty.profiles` returned 406 because the `chatty` schema is not exposed to the
remote Data API. The Android app still launched the Phase 01 `HomeRoute` shell and had no
`INTERNET` permission.

## B. Implemented in this change set

### Database (migrations `000007`–`000012`)

- Profiles extended with social/profile fields, suspension/deactivation columns, protected columns,
  user roles (`admin`, `moderator`) with RLS, helpers `is_admin`, `is_moderator`,
  `is_account_blocked`, and `user_preferences` with RLS.
- Communities, memberships (roles and statuses), invitations, visibility helpers, membership-count
  trigger, and RPCs for create/join/leave/approve/reject/invite/respond/role/remove/ban.
- Posts extended with visibility (`public`, `followers`, `private`, `community`), community,
  reposts/quotes, link preview fields, location, edit state, hidden state; `post_media`, likes,
  comments with nesting/likes, bookmarks and collections, hashtags, mentions, polls/votes; RPCs
  `create_post`, `vote_poll`, plus search/trending/follow-list helpers.
- Stories and views with privacy checks and `create_story`; conversations, members, messages,
  reactions with direct/group RPCs, read markers, member roles; storage buckets (`posts`,
  `post-videos`, `stories`, `community-media`, `avatars`, `covers`, private `message-media`) and
  storage policies; guarded realtime publication additions.
- Notifications and notification preferences with triggers for social/message events and a
  `push_notification` helper; `mark_all_notifications_read`.
- Reports, moderation actions, audit logs, platform settings (seeded keys), moderation/admin RPCs,
  search RPCs, account lifecycle RPCs (`touch_activity`, deactivate/reactivate/delete/export).
- New `features_rls_test.sql` covering migrations 07–12 integrated into the local runner.

### Web application

- Hash router, theme persistence (light/dark/system), formatting helpers, shared UI primitives
  (`Avatar`, `Modal`, `ErrorBoundary`, `CookieConsent`, style constants).
- Feature API modules for content, profile, messages, notifications, communities, stories, settings,
  and moderation.
- Pages: Feed, Explore, Post detail, Profile (posts/followers/following/saved, editing), Messages
  (direct/group, attachments, reactions, realtime subscription), Communities and Community detail,
  Notifications (preferences and navigation), Settings (theme, privacy, notifications, blocked/muted
  lists, data export download, deactivate/reactivate/delete), Admin console, Legal.
- App shell with responsive navigation, unread badges, mobile bottom nav, footer legal links, and
  sign-out; session restore and auth-state routing.
- Tests: 9 Vitest files, 48 tests passing; lint, typecheck, build, Prettier all passing.

### Android application

- Supabase URL/anon key are supplied at build time from `CHATTY_SUPABASE_URL` and
  `CHATTY_SUPABASE_ANON_KEY` (Gradle property, environment variable, or untracked
  `local.properties`); no key is hard-coded in tracked source. When unconfigured, the app shows
  setup instructions instead of crashing.
- `MainActivity` now routes between a configuration screen, the Supabase Auth screen
  (login/register/recovery), and a signed-in profile screen that loads the user's row from
  `chatty.profiles` through PostgREST, with retry, error state, and sign-out.
- `INTERNET` permission added; unit tests for profile JSON parsing added.

### CI

- `.github/workflows/web.yml`, `android.yml`, `database.yml` created with SHA-pinned actions,
  `permissions: contents: read`, concurrency groups, and no secrets echoed. Workflows have not yet
  executed on GitHub because the repository has not been pushed by this session.

## C. Database

All 12 migrations and the SQL test suites pass against a disposable PostgreSQL 17 cluster created
by `supabase/tests/run-local-tests.ps1`. Remote application is pending owner action (see below).

## D. Web and mobile

- Web: locally verified (`npm run verify:web` exit 0, 48 tests, production build 506 kB JS /
  136 kB gzip, 58.65 kB CSS / 8.83 kB gzip).
- Android: locally verified (`./gradlew :app:testDebugUnitTest :app:assembleDebug` exit 0, 4 tests,
  debug APK built). Release signing/store publishing not configured.

## E. GitHub Actions

Three workflows authored. They use repository variables when present and safe public placeholder
values for fork PR builds. Not yet run on GitHub (no push occurred).

## F. Secrets and variables

No secrets were written or echoed. See `docs/ENVIRONMENT_VARIABLES.md` for exact names and
configuration steps in GitHub, Supabase, and local files. GitHub Secrets/Variables are currently
empty; CI builds with placeholders until the repository owner sets the public variables.

## G. Tests

- `npm run verify:web` → pass (lint, tsc, 48 tests, build, format check).
- Local SQL suite (PowerShell runner, PG17) → "All local SQL tests passed" covering migrations
  01–12, reconciliation, RPC/RLS feature tests, and 3 concurrency races.
- Android Gradle `:app:testDebugUnitTest :app:assembleDebug` → BUILD SUCCESSFUL, 4 tests, 0 failures.

## H. Android parity update (2026-12-25, second pass)

- Android now links against the existing `chatty` schema for the full feature surface: feed,
  post composer with image/video upload, likes/bookmarks/reposts/polls, comments and replies,
  post detail, profiles with editing and avatar/cover upload, follow/unfollow and follow
  requests, block/mute, reporting, stories, search/explore, direct and group messaging with
  attachments, reactions, edit/delete, communities with roles/requests/invitations/bans,
  notifications with preferences, settings (privacy audiences, preferences, data export,
  deactivate/reactivate/delete account), and the moderation queue. No mock backend is used.
- Media uploads use Ktor against the Supabase Storage REST endpoint with explicit MIME types
  (`posts`, `post-videos`, `stories`, `avatars`, `covers`, private `message-media` signed URLs).
- Android builds and unit tests pass; `:app:assembleDebug` produces `app-debug.apk`.
- Web: mobile message layout hides the conversation list while a chat is open and adds a back
  button; the feed error state has a retry action; the mobile navigation bar scrolls instead of
  overflowing; the unused home page placeholder was replaced with current product status.

## I. Remaining owner tasks and unimplemented scope

1. Apply migrations `01`–`12` to the remote Supabase project and expose the `chatty` schema in
   Data API settings; configure Auth Site URL / redirect URLs to match the real web origin
   (currently documented mismatch: `http://localhost:3000` vs Vite `5173`). This session had no
   Supabase access token or database credentials, so the remote change was not attempted;
   verified again that Auth health returns 200, `public.profiles` returns 404 and
   `chatty` schema requests return 406 because the schema is not exposed.
2. Configure third-party/platform services if desired: custom SMTP/email delivery, OAuth
   (Google/Apple), push notification provider, video transcoding, external moderation, E2E
   external services, payments/ads. None are connected.
3. Apply the Android theme preference to the UI: the preference is persisted in
   `user_preferences`, and the app currently follows the system dark theme.
4. Release signing, store listings, public hosting, custom domain, Cloudflare configuration,
   analytics/monitoring — intentionally not configured.
5. Push this repository to GitHub and let CI run against real repository variables. GitHub CLI is
   not signed in on this machine and no GitHub token was available, so push/CI execution could
   not be validated here.

## J. Completion assessment

- Web client: feature surface implemented and locally verified; runtime against live remote data
  is unverified because migrations/schema exposure are pending.
- Database: authored and locally validated; not applied remotely from this session.
- Android: feature surface implemented against the existing schema and compiles; runtime against
  live remote data is unverified because migrations/schema exposure are pending.
- CI/docs: authored; CI not yet executed on GitHub.
- Overall repository readiness for owner handoff: **~90%**, with the major blocker being remote
  Supabase migration/schema configuration and CI first run.
