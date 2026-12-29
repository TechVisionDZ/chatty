# GitHub Actions migration deployment

Workflow: `.github/workflows/deploy-supabase-migrations.yml`

Project: `eipzeawewoyxtkrxexps`

Status: implemented, reviewed, and tested locally. No production migration has been executed by this
implementation task. The workflow has not been run on GitHub.

## Current production state

- Migrations `01`-`12` are already applied and synchronized in the remote migration history.
- Do not rerun the old migration repair package for `01`-`12`.
- Do not replace or modify the remote migration history for `01`-`12`.
- The recommended first production deployment is migrations `14`-`15`.
- Migration `13` is optional. Deploy it only if push-token registration is being deployed.
  Select `13-15` for that case.

## Purpose

Deploy pending migrations `13` (optional), `14`, and `15` without a database password and without
running `supabase db push`. The existing `sync-migration-history.yml` workflow stays dedicated to
history synchronization for the `01`-`12` baseline. It does not execute SQL. Do not change it.

## Deployment mechanism

The workflow is manual (`workflow_dispatch`) only. It uses the existing GitHub secret
`SUPABASE_ACCESS_TOKEN` and pinned Supabase CLI `3.8.0`.

1. Fail immediately if the workflow ref is not `refs/heads/main`. The workflow must be run
   manually from `main`.
2. Confirm the manual input text: `DEPLOY eipzeawewoyxtkrxexps`.
3. Read remote migration history with `supabase migration list --remote=<ref> --output-format json`.
4. Validate local files and remote history. Refuse missing baseline `01`-`12`, unexpected versions,
   duplicate versions, already-applied selected versions, migration `15` before `14`, and migration
   `14` selected without the pending migration `15`.
5. Print the exact selected versions and files in execution order.
6. For each selected version, run three steps before the next version:
   - Execute the migration SQL wrapped in `BEGIN; ... COMMIT;` with
     `supabase db query --file <file> --remote=eipzeawewoyxtkrxexps --yes`.
   - Verify the resulting objects with a read-only query (`verify_13.sql`, `verify_14.sql`, or
     `verify_15.sql`) using `db query --read-only`.
   - Record history with `supabase migration repair --status applied --yes --remote=... <version>`,
     then verify the exact history row with a read-only query.
7. Read remote migration history again and confirm the exact expected result. Fail on any mismatch.

The `migration repair` argument order is `migration repair [flags] [<version...>]`. The version is
the positional argument after the flags. This syntax is verified against CLI `3.8.0`.

`supabase db query --remote` uses the Supabase Management API endpoint
`/v1/projects/{ref}/database/query` (read-only checks use `/database/query/read-only`). It uses the
scoped access token, not a database password.

## Authentication requirements

The repository secret `SUPABASE_ACCESS_TOKEN` must be a scoped personal access token with:

- `database_read` (required by `db query --remote`)
- `database_write` (required by write queries, `migration list --remote`, and `migration repair`)
- `database_pooling_config_read` and `projects_read` (used by `migration list --remote` and
  `migration repair` with a temporary login role)

CLI `3.8.0` reads migration history with `migration list --remote` and records history with
`migration repair --remote` through the project connection using the access token and a temporary
login role. It does not ask for a database password. `db query --remote` uses the Management API and
the access token.

If the token lacks write permission, the workflow fails before recording history and stops. Do not
add a database password secret.

## SQL execution versus history synchronization

- `migration repair` changes only `supabase_migrations.schema_migrations`. It does not execute SQL.
- The old `sync-migration-history.yml` workflow marks the already-applied `01`-`12` versions as
  applied. It does not execute SQL. It stays separate and must not be changed.
- The new workflow executes migration SQL first, verifies the database objects, and only then
  records the version. A failed SQL run or failed verification is never marked applied.
- The new workflow never runs migration files `01`-`12` again.

## Safety and concurrency

- Manual trigger only; no push, pull request, or schedule trigger.
- Production branch guard: the workflow fails at the first step unless the ref is
  `refs/heads/main`.
- Checkout does not persist the GitHub token (`persist-credentials: false`).
- `permissions: contents: read`; no secrets are printed.
- Concurrency group `supabase-production-migration-deployment` with `cancel-in-progress: false`
  prevents simultaneous production deployments.
- The project ref is fixed in the workflow. Inputs cannot change the target.
- Migration selection is explicit: `14-15` (default), `13-15`, `13`, or `15`.
- `14-15` applies `14` before `15`. `15` alone is allowed only when `14` is already recorded
  remotely.
- Range `14` alone is refused. Migration `14` cannot bypass pending migration `15`.
- Migration `13` stays optional. `15` cannot run before `14`.
- Each migration SQL file is executed in one explicit transaction. If a statement fails, the SQL
  transaction rolls back and the workflow stops before history recording and before the next
  migration.

## Recovery procedure

`db query` SQL execution and `migration repair` are separate Management API actions. They cannot be
one transaction through the available CLI. If a step fails after SQL execution:

1. **SQL failed (transaction rolled back):** fix the cause, then rerun the workflow with the same
   pending range. No history row was written.
2. **SQL committed, database verification failed:** do not run later migrations. Inspect the
   database and the cause. If the migration objects are incomplete, fix or roll back manually.
   Record history only after verification passes.
3. **SQL committed and verified, history recording failed:** do not run the SQL again. Confirm the
   expected objects are present, then record history for that exact version only:
   `npx supabase@3.8.0 migration repair --status applied --yes --remote=eipzeawewoyxtkrxexps <version>`
   Then verify the row in `supabase_migrations.schema_migrations` and rerun the workflow for only the
   remaining pending versions. Never automatically rerun SQL when the database may already contain
   the committed migration.
4. Never use `migration repair` without one explicit version. Never insert history rows by hand.

Migration `14` and `15` are rerunnable by design with `BEGIN; ... COMMIT;`, but the workflow still
stops on any failure to prevent automatic continuation.

## Owner action before first production run

1. Confirm `SUPABASE_ACCESS_TOKEN` has the required scopes and project access.
2. Confirm migrations `01`-`12` are recorded remotely. Do not rerun the old repair package.
3. Review the migration files and this workflow.
4. Run the workflow manually from `main` with `migration_range = 14-15` (recommended), or `13-15`
   if push-token registration is also being deployed, and the exact confirmation text.
5. After success, run the read-only validation in
   `docs/supabase/sql-editor-deployment/pending-migrations/04_validate_pending_migrations_READONLY.sql`
   and reload the API schema cache if needed.
