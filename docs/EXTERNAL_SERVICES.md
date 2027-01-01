# External Services

This project intentionally does not connect external services beyond Supabase Auth/PostgREST/Storage
configuration that the owner applies. The table below records the honest state.

| Capability                           | Status                                  | Notes                                                                                                       |
| ------------------------------------ | --------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| Supabase Auth (email/password)       | Code implemented; remote Auth reachable | `/auth/v1/health` returned 200; site URL/redirect mismatch noted. Migrations not applied.                   |
| Supabase PostgREST (`chatty` schema) | Code implemented; remote not ready      | `chatty` schema not exposed remotely (406/404 observed); local SQL validation only.                         |
| Supabase Storage                     | Policies authored in migrations         | Buckets exist only after migrations are applied; remote unverified.                                         |
| Custom SMTP / transactional email    | Not configured                          | Password recovery/verification email delivery depends on owner SMTP setup.                                  |
| OAuth (Google / Apple)               | Not configured                          | Only email/password UI is present.                                                                          |
| Push notifications (FCM/APNs)        | Code implemented; awaiting Firebase     | Web/Android FCM registration, delivery outbox, Edge Function and migration 31 are in the repo. No Firebase project/secret/config exists yet; push stays off until the manual steps in `docs/FIREBASE_SETUP.md` are completed and end-to-end delivery is tested. iOS/APNs is not implemented. |
| Video transcoding/thumbnails         | Not connected                           | Uploads are stored as-is and played natively.                                                               |
| External moderation / AI safety      | Not connected                           | Reports are handled manually by moderators; no external moderation provider.                                |
| Analytics / tracking                 | Not implemented                         | No analytics vendor; no fabricated analytics/trending data. Trending hashtags are computed from real posts. |
| Payments / ads / subscriptions       | Not implemented                         | None active; no payment provider keys.                                                                      |
| Search engine service                | Not connected                           | Search uses SQL queries/RPCs on the database.                                                               |
| Error monitoring / APM               | Not configured                          | Client logs to console/Logcat only; no Sentry/etc.                                                          |
| E2E encrypted messaging              | Not implemented                         | Messages are protected by RLS/HTTPS only; do not claim E2EE.                                                |
| External E2E test services           | Not configured                          | Tests are local unit/SQL tests; no device farm or hosted browser cloud.                                     |
| Cloudflare / custom domain           | Not configured (out of scope)           | No DNS, hosting, or deployment workflows.                                                                   |
| App store publishing                 | Not done (out of scope)                 | No release keystore or store listing.                                                                       |

## Adding an integration later

1. Document the requirement and update this table and `FUTURE_DEPLOYMENT.md`.
2. Store credentials in server-side secrets (Supabase secrets/Edge Function env or CI environment
   secrets) — never in `VITE_*` values or committed files.
3. Implement the server-side call in an Edge Function or RPC; keep client keys public only.
4. Add tests and a feature flag/default-off behavior.
