# Architecture

Chatty is a modular monolith: one repository containing two clients and one Supabase backend.

```
apps/web (React 19 + TS + Vite 8 + Tailwind 4)
  src/lib        router (hash), supabase client, env validation, theme, format helpers
  src/components layout shell, ErrorBoundary, CookieConsent, ui primitives
  src/features   auth, content (posts/comments/media), profile, stories, messages,
                 communities, notifications, settings, moderation — each owns its API module
  src/pages      route-level screens wired in src/app/App.tsx
apps/android (Kotlin + Jetpack Compose + Material 3)
  core/network   Supabase client (Auth + Postgrest), configurable at build time
  feature/auth   Supabase email/password auth, session restore, ViewModel
  feature/profile PostgREST profile read, profile screen
  feature/home   Legacy Phase 01 foundation shell (kept, not routed from MainActivity)
supabase/
  migrations/    ordered SQL migrations for schema `chatty` plus storage policies
  tests/         disposable PostgreSQL runner, SQL RLS/RPC tests, concurrency harness
.github/workflows CI for web, Android and database
contracts/       OpenAPI and JSON Schema contracts
```

## Web routing and state

- Routing uses `window.location.hash` (`#/feed`, `#/explore?q=...`, `#/post/:id`, `#/u/:id`,
  `#/messages`, `#/messages/:id`, `#/communities`, `#/c/:id`, `#/notifications`, `#/settings`,
  `#/admin`, `#/legal/:doc`). Computed query parameters are parsed on demand; unknown paths render a
  not-found panel inside the shell.
- `App.tsx` restores the Supabase session, switches between `AuthScreen` and `AuthenticatedApp`,
  applies the saved theme, records activity (`touch_activity`), and loads roles for navigation.
  `AppShell` shows responsive primary navigation, unread notification/message badges (polled every
  30 s), and legal footer links. Each routed view is wrapped in an `ErrorBoundary`.
- Pages own their data fetching via feature API modules. Async loading effects use
  `useAsyncEffect` (microtask-deferred) to satisfy the strict React hooks lint rules while avoiding
  state updates after unmount.

## Database access model

- Clients call Supabase Auth and PostgREST with the public publishable/anon key. Row Level Security
  and column grants decide what each role may read or write.
- Multi-step or privilege-sensitive operations are implemented as `SECURITY DEFINER` RPCs in the
  `chatty` schema with explicit `search_path`, caller checks (`auth.uid()`), and grants restricted
  to `authenticated` (and `service_role` where appropriate).
- The remote Supabase project must expose the `chatty` schema in Data API settings before browser
  or Android clients can reach any table.

## Error handling and privacy

- User-visible errors use readable messages from feature APIs; unexpected UI errors are caught by
  `ErrorBoundary` without exposing stack traces.
- No analytics, ads, tracking scripts, or fabricated data are included.
