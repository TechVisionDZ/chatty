# GitHub Actions migration deployment

Workflows:

- `.github/workflows/deploy-supabase-migrations.yml` (normal manual deployment)
- `.github/workflows/recover-migration-14-history.yml` (isolated manual history recovery)

Project: `eipzeawewoyxtkrxexps`

Status: updated after the first production deployment attempt failed at migration 14 verification.
No production SQL was executed by this repair task.

## Current production state

- Migrations `01`-`12` are applied and synchronized in the remote migration history.
- Do not rerun the old migration repair package for `01`-`12`.
- Do not replace or modify the remote migration history for `01`-`12`.
- The first production deployment attempt executed migration `14` SQL successfully through
  `supabase db query --remote`.
- That run then failed at the read-only verification step because the old `verify_14.sql` used a
  `DO` block, which Supabase CLI rejects under `db query --read-only`.
- Migration `14` history was **not** recorded. Migration `15` SQL was **not** executed.
- **Do not execute migration `14` SQL again.** The migration `14` SQL is already committed in
  production.
- Migration `13` remains optional and pending unless the owner selected it separately earlier.
- Use the recovery workflow to verify migration `14` objects and record its history row only.
- After recovery succeeds, migration `14` is recorded, migration `15` stays pending, and the normal
  deployment workflow can run with `migration_range = 15`.

## Purpose

Deploy pending migrations `13` (optional), `14`, and `15` without a database password and without
running `supabase db push`. The existing `sync-migration-history.yml` workflow stays dedicated to
history synchronization for the `01`-`12` baseline. It does not execute SQL. Do not change it.

## Deployment mechanism

The deployment workflow is manual (`workflow_dispatch`) only. It uses the existing GitHub secret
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

### Verification query compatibility

All verification queries (`verify_13.sql`, `verify_14.sql`, `verify_15.sql`, `verify_history.sql`,
and `verify_15_not_applied.sql`) use only SELECT-compatible statements. They contain no `DO` blocks,
no anonymous blocks, and no writes or schema changes. Each query returns one row:

- The exact success marker (for example `CHATTY_DEPLOY_VERIFY_14_OK`) only when every required check
  passes.
- A clear `..._FAILED: ...` result that lists the failed checks otherwise.

The workflow checks for the exact success marker. It never records history after a failed
verification.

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
- The new deployment workflow executes migration SQL first, verifies the database objects, and only
  then records the version. A failed SQL run or failed verification is never marked applied.
- The deployment workflow never runs migration files `01`-`12` again.
- The recovery workflow never executes migration `14` or `15` SQL. It only reads history, runs
  read-only verification queries, records migration `14` history, verifies the exact history row,
  and re-reads history.

## Safety and concurrency

- Manual trigger only; no push, pull request, or schedule trigger.
- Production branch guard: the workflows fail at the first step unless the ref is
  `refs/heads/main`.
- Checkout does not persist the GitHub token (`persist-credentials: false`).
- `permissions: contents: read`; no secrets are printed.
- Concurrency group `supabase-production-migration-deployment` with `cancel-in-progress: false`
  prevents simultaneous production deployments and recovery runs.
- The project ref is fixed in the workflows. Inputs cannot change the target.
- Migration selection is explicit: `14-15` (default), `13-15`, `13`, or `15`.
- `14-15` applies `14` before `15`. `15` alone is allowed only when `14` is already recorded
  remotely.
- Range `14` alone is refused. Migration `14` cannot bypass pending migration `15`.
- Migration `13` stays optional. `15` cannot run before `14`.
- Each migration SQL file is executed in one explicit transaction. If a statement fails, the SQL
  transaction rolls back and the workflow stops before history recording and before the next
  migration.

## Recovery for migration 14 history

Use `.github/workflows/recover-migration-14-history.yml` manually from `main`.

Confirmation text:

`RECOVER HISTORY 20260301000014 eipzeawewoyxtkrxexps`

The recovery workflow runs only from `refs/heads/main`, targets only `eipzeawewoyxtkrxexps`, and
performs these steps in order:

1. Verify the confirmation text and that `SUPABASE_ACCESS_TOKEN` is present.
2. Verify the pinned Supabase CLI version `3.8.0`.
3. Read remote migration history with `migration list --remote --output-format json`.
4. Run `recovery-plan.mjs precheck`. It confirms:
   - Local migration files `01`-`15` are present.
   - Migrations `01`-`12` are recorded remotely.
   - Migration `14` is not recorded remotely.
   - Migration `15` is not recorded remotely.
   - No unexpected remote migration versions exist.
   - Optional migration `13` may be recorded or pending; recovery does not change it.
5. Run `verify_14.sql` with `db query --read-only`. Require `CHATTY_DEPLOY_VERIFY_14_OK`.
6. Run `verify_15_not_applied.sql` with `db query --read-only`. Require
   `CHATTY_RECOVERY_15_ABSENT_OK`.
7. Record only version `20260301000014` with
   `migration repair --status applied --yes --remote=eipzeawewoyxtkrxexps 20260301000014`.
8. Run `verify_history.sql` with `db query --read-only`. Require
   `CHATTY_DEPLOY_HISTORY_OK_20260301000014`.
9. Read remote migration history again and run `recovery-plan.mjs postcheck`. It confirms migration
   `14` is recorded, migration `15` is still pending, and no other history changed.

The recovery workflow contains no migration SQL execution command. It never runs migration `14` or
`15` SQL, never changes migrations `01`-`13`, and never inserts history rows with direct SQL.

After recovery succeeds:

1. Run the normal deployment workflow from `main` with `migration_range = 15` and confirmation
   `DEPLOY eipzeawewoyxtkrxexps`.
2. Do not select `14-15` or `13-15` for that run; migration `14` is already recorded and the planner
   refuses to reapply it.
3. Run the read-only validation in
   `docs/supabase/sql-editor-deployment/pending-migrations/04_validate_pending_migrations_READONLY.sql`
   and reload the API schema cache if needed.

## General failure recovery

`db query` SQL execution and `migration repair` are separate Management API actions. They cannot be
one transaction through the available CLI. If a step fails after SQL execution:

1. **SQL failed (transaction rolled back):** fix the cause, then rerun the workflow with the same
   pending range. No history row was written.
2. **SQL committed, database verification failed:** do not run later migrations. Inspect the
   database and the cause. If the migration objects are incomplete, fix or roll back manually.
   Record history only after verification passes.
3. **SQL committed and verified, history recording failed:** do not run the SQL again. Confirm the
   expected objects are present, then record history for that exact version only with the dedicated
   recovery workflow or one `migration repair` command for that version.
4. Never use `migration repair` without one explicit version. Never insert history rows by hand.
5. If recovery refuses because history is already recorded or unexpected versions exist, stop and
   inspect the migration history before any further action.

Migration `14` and `15` are rerunnable by design with `BEGIN; ... COMMIT;`, but the workflows still
stop on any failure to prevent automatic continuation. Do not rely on rerunability for migration
`14` after the first commit; use the recovery path instead.

## Owner action next

1. Confirm `SUPABASE_ACCESS_TOKEN` has the required scopes and project access.
2. Run the recovery workflow manually from `main` with confirmation
   `RECOVER HISTORY 20260301000014 eipzeawewoyxtkrxexps`.
3. Confirm the recovery run passes all steps.
4. Run the normal deployment workflow manually from `main` with `migration_range = 15` and
   confirmation `DEPLOY eipzeawewoyxtkrxexps`.
5. After success, run the read-only validation SQL and reload the API schema cache if needed.
