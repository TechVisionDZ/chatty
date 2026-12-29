# GitHub configuration

## Workflows (implemented, not yet executed on GitHub)

| Workflow                                   | Trigger                                           | Checks                                                                                                                                          |
| ------------------------------------------ | ------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `workflows/web.yml`                        | `pull_request`, push to `main`, manual            | `npm ci`, lint, typecheck, tests, build, format check (Node 22)                                                                                 |
| `workflows/android.yml`                    | `pull_request`, push to `main`, manual            | JDK 17, Gradle setup, SDK packages, `:app:testDebugUnitTest :app:assembleDebug`, test report artifact                                           |
| `workflows/database.yml`                   | PR/push on `supabase/**` or workflow edit, manual | PostgreSQL 17 service, bootstrap + migrations `01`–`12`, reconciliation, RLS/RPC tests, concurrency tests                                       |
| `workflows/sync-migration-history.yml`     | Manual only                                       | Marks migrations `01`–`12` as applied in remote migration history; does not execute SQL                                                         |
| `workflows/deploy-supabase-migrations.yml` | Manual only, `main` branch only                   | Executes selected pending migrations `13`–`15` through Supabase Management API, verifies objects, records history, and validates remote history |

All actions are pinned to full commit SHAs:

- `actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683` (v4.2.2)
- `actions/setup-node@49933ea5288caeca8642d1e84afbd3f7d6820020` (v4.4.0)
- `actions/setup-java@c5195efecf7bdfc987ee8bae7a71cb8b11521c00` (v4.7.1)
- `gradle/actions/setup-gradle@18f1c6724d5bcb313b5c5ef536430a31e5c5b455` (v4.4.0)
- `actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02` (v4.6.2)

## Rules

- Use the minimum `permissions` block (`contents: read`) and never echo secrets.
- Public web build values come from repository/environment variables
  (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`) with safe CI placeholders when unset.
- Never run untrusted fork code with repository secrets.
- Cache dependencies with lockfiles.
- CI reproduces the local commands documented in `docs/TESTING.md`.
