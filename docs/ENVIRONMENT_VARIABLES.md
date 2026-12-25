# Environment Variables and CI Configuration

No secret values are stored in the repository. Files such as `apps/web/.env.local` and
`apps/android/local.properties` are ignored by Git.

## Web (public, build-time)

| Name                            | Required | Where used                     | Purpose                       |
| ------------------------------- | -------- | ------------------------------ | ----------------------------- |
| `VITE_SUPABASE_URL`             | Yes      | `apps/web/.env.local`, CI vars | Supabase project URL          |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Yes      | `apps/web/.env.local`, CI vars | Publishable (client-safe) key |
| `VITE_API_BASE_URL`             | No       | optional                       | Custom API base URL           |

`VITE_*` values are embedded in the browser bundle and must be treated as public. `env.ts` rejects
missing values, invalid URLs, embedded credentials, `sb_secret_` keys, and service-role JWTs.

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

No Cloudflare configuration, deployment secrets, payment/ads keys, push credentials, SMTP
credentials, OAuth client secrets, or signing keystores exist in this repository.
