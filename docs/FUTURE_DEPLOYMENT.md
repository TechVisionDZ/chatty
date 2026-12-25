# Future Deployment (Not Configured)

Nothing in this document has been executed. No Cloudflare project, custom domain, hosting, store
listing, or deployment workflow is configured, and no credentials were requested.

## Owner steps before any public deployment

1. **Apply database migrations** `01`–`12` to the Supabase project and expose the `chatty` schema in
   Data API settings. Verify RLS with a real authenticated user and an anonymous client.
2. **Configure Supabase Auth URLs** (Site URL and redirect allow-list) for the eventual HTTPS web
   origin and any local development origins used. Configure SMTP if verification/recovery emails
   are needed.
3. **Build the web client** with public `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`
   values in the hosting build environment, then upload `apps/web/dist`. Hash routing avoids
   rewrite configuration.
4. **Security headers / CDN:** add HTTPS-only hosting, HSTS, CSP, frame restrictions, and rate
   limiting at the hosting/proxy layer; review storage size/MIME limits.
5. **Android release:** create a signing keystore outside the repo, configure release signing via
   local/CI secrets, build an AAB, complete store listing/privacy requirements, and test against the
   real backend. This session explicitly did not build/publish a release.
6. **CI:** push the repository, set GitHub public variables (`VITE_SUPABASE_URL`,
   `VITE_SUPABASE_PUBLISHABLE_KEY`), let `web.yml`, `android.yml`, and `database.yml` run, and
   protect `main` with required checks.
7. **Optional future integrations:** push notifications, OAuth, video transcoding, external
   moderation, analytics (privacy-respecting) — each requires an explicit decision and secret
   management plan.

## Rollback / safety

- Database changes are append-only migrations; plan a compensating migration for rollback rather
  than destructive resets.
- Never run `supabase/tests/local_bootstrap.sql` or concurrency fixtures against a shared database.
- Keep service-role keys server-side only; rotate any credential that is ever exposed.
