# Supabase

This directory holds the Chatty backend: ordered SQL migrations for the `chatty` schema and SQL
authorization tests. The live project (`eipzeawewoyxtkrxexps`) has Auth reachable; migrations
`01`–`12` have **not** been applied remotely yet and the Data API must be configured to expose the
`chatty` schema before clients can query it. The full schema reference is in
[`docs/DATABASE_SCHEMA.md`](../docs/DATABASE_SCHEMA.md) and migration details in
[`docs/DATABASE_MIGRATIONS.md`](../docs/DATABASE_MIGRATIONS.md).

## Migrations

| Migration                                                       | Purpose                                                                                         |
| --------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `20260301000001_initial_schema.sql`                             | `chatty` schema, `profiles`, `posts`, base RLS and grants                                       |
| `20260301000002_profile_trigger.sql`                            | Creates a profile row when an `auth.users` row is created                                       |
| `20260301000003_social_graph.sql`                               | `follows`, `blocks`, `mutes` tables and policies                                                |
| `20260301000004_storage_policies.sql`                           | `avatars` and `covers` buckets and storage policies                                             |
| `20260301000005_security_hardening.sql`                         | Column protection, recursion-free policies, follow status trigger                               |
| `20260301000006_social_graph_functions_and_block_isolation.sql` | Follow/request/block RPCs, profile locking, atomic counters with reconciliation, bounded search |
| `20260301000007_profiles_preferences_roles.sql`                 | Profile extensions, roles/helpers, `user_preferences`, protected columns                        |
| `20260301000008_communities.sql`                                | Communities, members, invitations, helpers and RPCs                                             |
| `20260301000009_posts_social_content.sql`                       | Post extensions, media, likes, comments, bookmarks, hashtags, mentions, polls, RPCs             |
| `20260301000010_stories_messaging_storage.sql`                  | Stories/views, conversations/messages/reactions, storage buckets incl. private `message-media`  |
| `20260301000011_notifications.sql`                              | Notifications, preferences, triggers, guarded realtime publication                              |
| `20260301000012_moderation_admin_search_accounts.sql`           | Reports/moderation/audit/settings and search, admin, account lifecycle RPCs                     |
| `20260301000031_fcm_notification_delivery.sql`                  | FCM push outbox/retry queue, token metadata, auth-derived device token RPCs, enqueue trigger    |

Migrations `13`–`31` are deployed manually with `.github/workflows/deploy-supabase-migrations.yml`
using per-version verification SQL. Migration 31 requires migration 22 applied first.

## Integration requirements (owner action)

1. Review and apply migrations `01`–`12` in order to project `eipzeawewoyxtkrxexps` (never modify
   applied migrations; add a new one instead).
2. Add `chatty` to the project's exposed Data API schemas (`public, graphql_public, chatty`).
3. Confirm the Auth Site URL / redirect allow-list matches the deployed web origin and local dev
   origin (previously observed `http://localhost:3000` while Vite dev uses `http://localhost:5173`).
4. Run the SQL and concurrency suites against a disposable/local database only (see
   [`tests/README.md`](tests/README.md)). Never point `local_bootstrap.sql` at the live project.
5. Configure SMTP/email if verification and recovery emails are required.

## Tests

```powershell
./supabase/tests/run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```

Creates a temporary trusted PostgreSQL cluster, applies bootstrap + all migrations (with
reconciliation fixture/assertions around `000006`), runs `social_graph_rpc_test.sql`,
`features_rls_test.sql`, and three concurrency races, then removes the cluster. The same pipeline is
mirrored in `.github/workflows/database.yml` using a `postgres:17` service container.

## Rules

- Migrations are append-only; every migration includes explicit grants following
  [ADR-0001](../docs/adr/0001-database-roles-and-privileges.md).
- Row Level Security is enabled on every table exposed to a client role.
- Client roles (`anon`, `authenticated`) never receive ownership or schema-creation rights.
- The `service_role` key is server-side only; never place it in a client bundle, example file, or
  commit.
- Seeds and fixtures contain synthetic data only.

## Security notes

- `20260301000006` reconciles existing accepted `follows` rows into profile counters at migration
  time, so it does not require an empty target database for counter correctness.
- `chatty.is_blocked_between(UUID, UUID)` keeps `anon` EXECUTE because the profiles SELECT policy
  evaluates it for anonymous callers. It exposes only a boolean block check for caller-supplied UUID
  pairs and is accepted as a low-risk residual.
- Some seeded `platform_settings` values are descriptive; database RPC checks remain authoritative.
- Edge Function `fcm-dispatch` (with shared `_shared/firebase.ts`) sends queued notifications via
  FCM HTTP v1 using server-side secrets. It stays inert until Firebase secrets are set; see
  `docs/FIREBASE_SETUP.md`. All other backend logic is in SQL migrations.
- Legacy SQL test files in `tests/` not referenced by the runner are kept for history and are not
  part of the verified pipeline.
