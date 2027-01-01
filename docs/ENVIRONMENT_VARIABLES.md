# Environment Variables and CI Configuration

No secret values are stored in the repository. Files such as `apps/web/.env.local` and
`apps/android/local.properties` are ignored by Git.

## Web (public, build-time)

| Name                            | Required | Where used                     | Purpose                       |
| ------------------------------- | -------- | ------------------------------ | ----------------------------- |
| `VITE_SUPABASE_URL`             | Yes      | `apps/web/.env.local`, CI vars | Supabase project URL          |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Yes      | `apps/web/.env.local`, CI vars | Publishable (client-safe) key |
| `VITE_API_BASE_URL`             | No       | optional                       | Custom API base URL           |
| `VITE_FIREBASE_API_KEY`         | Optional | `apps/web/.env.local`, CI vars | Public Firebase Web config (push) |
| `VITE_FIREBASE_AUTH_DOMAIN`     | Optional | same                           | Public Firebase Web config (push) |
| `VITE_FIREBASE_PROJECT_ID`      | Optional | same                           | Public Firebase Web config (push) |
| `VITE_FIREBASE_STORAGE_BUCKET`  | Optional | same                           | Public Firebase Web config (push) |
| `VITE_FIREBASE_MESSAGING_SENDER_ID` | Optional | same                       | Public Firebase Web config (push) |
| `VITE_FIREBASE_APP_ID`          | Optional | same                           | Public Firebase Web config (push) |
| `VITE_FIREBASE_VAPID_KEY`       | Optional | same                           | Public Web Push certificate key |

`VITE_*` values are embedded in the browser bundle and must be treated as public. `env.ts` rejects
missing values, invalid URLs, embedded credentials, `sb_secret_` keys, and service-role JWTs. Leave
all seven `VITE_FIREBASE_*` values blank to keep Web Push disabled; if any are set, the required
subset must be complete or startup fails with the missing names. See `docs/FIREBASE_SETUP.md`.

## Supabase Edge Function secrets (server-only)

Set through `supabase secrets set --project-ref eipzeawewoyxtkrxexps` or the Supabase dashboard:

| Name | Required | Purpose |
| --- | --- | --- |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | One of the two forms | Complete Firebase service-account JSON for FCM HTTP v1 |
| `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY` | Alternative | Split service-account fields (all three together) |
| `CHATTY_WEB_APP_URL` | Optional | HTTPS Web origin used for clickable push links (Cloudflare Workers URL or localhost) |
| `FCM_DISPATCH_SECRET` | Optional | Shared secret accepted in `x-dispatch-secret` by the scheduler |

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are provided by the Edge Function runtime and must
never be exposed to browsers or Android. `supabase/functions/.env.example` is a template only.

## Android Firebase config (manual, git-ignored)

Place the real `google-services.json` at `apps/android/app/google-services.json`. It is ignored by
Git and must not be committed. Without it, Android builds with push disabled.

## Android (public, build-time)

| Name                       | Required | Where used                                                         | Purpose              |
| -------------------------- | -------- | ------------------------------------------------------------------ | -------------------- |
| `CHATTY_SUPABASE_URL`      | For live | Gradle `-P`, environment, `apps/android/local.properties`, CI vars | Supabase project URL |
| `CHATTY_SUPABASE_ANON_KEY` | For live | same as above                                                      | Publishable/anon key |

## GitHub repository variables (currently empty)

Configure under **Settings → Secrets and variables → Actions → Variables** (repository or
environment scope). These are public client values, so variables are appropriate:

| Name                            | Used by workflows        | Value                  |
| ------------------------------- | ------------------------ | ---------------------- |
| `VITE_SUPABASE_URL`             | `web.yml`, `android.yml` | Public project URL     |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | `web.yml`, `android.yml` | Public publishable key |

When unset, `web.yml` uses `https://ci-placeholder.supabase.co` and
`ci-placeholder-publishable-key` so lint/typecheck/test/build still pass on forks; `android.yml`
passes empty values and builds the configuration screen. These placeholders do not connect to any
backend. Real deployments must set the variables (or deployment-platform build env values).

## GitHub Secrets (currently empty)

No GitHub Secrets are required for the current workflows. If a future workflow applies migrations
or deploys, store privileged values (e.g. Supabase access token/database password, Cloudflare API
token) as **Secrets**, never as variables, never echo them, and restrict them to protected
environments. Do not ask for or paste credentials into chat.

## Local database tests

The local runner requires no credentials; it creates a temporary trusted cluster on loopback. If
running the concurrency script against a local Supabase stack, use standard libpq variables
(`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`, `PGDATABASE`, `PSQL`) in the shell only.

## Not present

No Cloudflare configuration, deployment secrets, payment/ads keys, Firebase credentials
(`google-services.json`, service-account JSON, VAPID private material), SMTP credentials, OAuth
client secrets, or signing keystores exist in this repository. The push code and templates are
present, but real Firebase values must be supplied manually as described in
`docs/FIREBASE_SETUP.md`.
