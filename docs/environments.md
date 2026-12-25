# Environment Configuration

This document defines how Chatty handles public web configuration. Workflows now exist under
`.github/workflows`; no Cloudflare project, custom domain, or Supabase remote migration is
configured by this repository. See `docs/ENVIRONMENT_VARIABLES.md` for the current CI variable
names and steps.

## Principles

- Only `VITE_`-prefixed variables reach the browser bundle. Treat every `VITE_*` value as public.
- Never place a Supabase service-role key, secret key, database password, JWT secret, or other
  credential in a `VITE_*` variable or in `apps/web/.env.local`.
- `apps/web/.env.example` is the tracked template. It contains names and comments only; every value
  is empty.
- Real local values live in `apps/web/.env.local`, which is ignored by Git.
- Required values are validated once at startup. Missing or invalid configuration fails fast with
  an actionable error.

## Variable reference

| Variable                        | Required | Exposure | Purpose                                    |
| ------------------------------- | -------- | -------- | ------------------------------------------ |
| `VITE_SUPABASE_URL`             | Yes      | Public   | Supabase project URL                       |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Yes      | Public   | Supabase publishable (client-safe) key     |
| `VITE_API_BASE_URL`             | No       | Public   | Optional local or self-hosted API base URL |

The publishable key is intentionally public. It is not a service-role key and does not bypass Row
Level Security.

## Local development

1. Create the ignored local file:

   ```bash
   cp apps/web/.env.example apps/web/.env.local
   ```

2. Set the two required public values in `apps/web/.env.local`.
3. Confirm that Git ignores the file:

   ```bash
   git check-ignore -v apps/web/.env.local
   ```

4. Start the client:

   ```bash
   npm run dev:web
   ```

Use only development values from the Supabase CLI local stack or an approved development project.
Do not paste production service-role keys into the web application.

## GitHub Actions

- Store public build values as repository or environment variables (or as secrets if the owner
  prefers centralized protection). Do not echo them.
- Expose them only to the web build job:

  ```yaml
  env:
    VITE_SUPABASE_URL: ${{ vars.VITE_SUPABASE_URL }}
    VITE_SUPABASE_PUBLISHABLE_KEY: ${{ vars.VITE_SUPABASE_PUBLISHABLE_KEY }}
  ```

- Never provide service-role or secret keys to a web build job.
- Pin actions to full commit SHAs and use least-privilege permissions.
- Run `npm ci`, lint, typecheck, tests, build, and format check.

## Cloudflare (future)

Not configured in this step. When deployment is authorized:

- Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` as build-time environment variables in
  the Cloudflare Pages project settings.
- These values will be embedded in the static bundle and are public by design.
- A future Cloudflare Worker that needs privileged Supabase access must use a Cloudflare secret
  binding. Never expose that secret to the browser, a `VITE_*` variable, or a client bundle.
- Do not create DNS, hosting, or deployment resources until the owner approves.

## Verification

- `npm run test:web` covers missing, malformed, non-HTTP(S), credential-bearing, and secret-key
  values.
- `npm run build:web` must succeed, and the generated `apps/web/dist` must not contain service-role
  or secret keys.
- `.env.local` and other real environment files must remain untracked.

## Related documents

- [Security baseline](standards/security.md)
- [Engineering standards](standards/engineering-standards.md)
- [Architecture overview](architecture/overview.md)
