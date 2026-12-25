# Security

## Implemented controls

- **RLS everywhere:** every table in `chatty` has Row Level Security. Policies restrict profiles to
  permitted viewers, posts/stories by visibility and blocks, messages to conversation members,
  notifications/preferences to their owner, roles to own rows, platform settings to admins, and
  moderation tables to moderators/admins.
- **Column grants:** sensitive profile columns are protected from direct client updates by
  `protect_profile_columns()` triggers; clients receive only the DML privileges they need.
- **Server-side authorization in RPCs:** moderation functions require `is_moderator`/`is_admin`,
  admin functions require `is_admin`, and community actions check membership roles.
- **Account suspensions/deactivation:** blocked or suspended accounts are rejected in content and
  message insert paths; suspended/deactivated profiles are hidden from other users.
- **Storage:** public buckets are read-only for public media; upload paths are user-scoped; the
  `message-media` bucket is private and readable only by conversation members via signed URLs.
- **Client environment:** `apps/web/src/lib/env.ts` validates required values, rejects non-HTTP(S)
  URLs, credential-bearing URLs, `sb_secret_` keys, and service-role JWTs. Only `VITE_*` public
  values are bundled.
- **Android config:** Supabase URL/key are injected at build time; no service key is used or
  committed; placeholder values are used only so builds succeed without configuration and the app
  shows setup instructions when unconfigured.
- **Error handling/UI:** `ErrorBoundary` prevents app crashes from showing stack traces; external
  content links are rendered as links without `dangerouslySetInnerHTML`; forms are plain React.

## Verified locally

- SQL tests cover authorization boundaries for migrations 07–12 and social graph behavior,
  including block isolation and concurrency races.
- Web tests cover env validation, auth/social API error handling, formatting, routing, and page
  behaviors.
- Android tests cover profile payload parsing; the build compiles against the configured SDK.

## Not verified / residual risks

- Remote RLS behavior was not tested because migrations are not applied and the `chatty` schema is
  not exposed. Do not treat local validation as proof of the remote configuration.
- `chatty.is_blocked_between(UUID, UUID)` retains `anon` EXECUTE because anonymous profile reads
  evaluate it; it exposes only a boolean for caller-supplied UUID pairs (accepted residual,
  documented in `supabase/README.md`).
- Rate limiting, CAPTCHA/abuse prevention, CSP/security headers, and malware scanning for uploads
  are not configured at the CDN/hosting layer.
- No external moderation is connected; reports are handled by human moderators through the admin
  console.

## Secret handling

- Never commit `.env.local`, `local.properties`, service-role keys, database passwords, JWTs, or
  signing keystores; `.gitignore` excludes them.
- CI uses only public `vars.*` values or safe placeholders, and never prints secrets.
- If a credential is exposed, rotate it in Supabase immediately; revoking/deleting the key is not
  possible from this repository.
