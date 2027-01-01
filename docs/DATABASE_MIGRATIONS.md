# Database Migrations

Migrations live in `supabase/migrations/` and are append-only. Files `01`–`06` were authored in the
earlier Phase 3 work and were not modified here; files `07`–`12` were added in this change set.

| File                                                            | Summary                                                                                                                                                       | Status locally      | Status remotely |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------- | --------------- |
| `20260301000001_initial_schema.sql`                             | Creates `chatty` schema, profiles/posts, base RLS and grants.                                                                                                 | Passes local runner | Not applied     |
| `20260301000002_profile_trigger.sql`                            | Auth user trigger creating profile rows from metadata.                                                                                                        | Passes              | Not applied     |
| `20260301000003_social_graph.sql`                               | `follows`, `blocks`, `mutes` tables and policies.                                                                                                             | Passes              | Not applied     |
| `20260301000004_storage_policies.sql`                           | `avatars`, `covers` buckets and initial storage policies.                                                                                                     | Passes              | Not applied     |
| `20260301000005_security_hardening.sql`                         | Column protection, recursion-free policies, follow status trigger.                                                                                            | Passes              | Not applied     |
| `20260301000006_social_graph_functions_and_block_isolation.sql` | Follow/block RPCs, profile locking, atomic counters + reconciliation fixture assertions, block-aware RLS, bounded search.                                     | Passes (reconciled) | Not applied     |
| `20260301000007_profiles_preferences_roles.sql`                 | Profile extensions and protected columns, `user_roles`, role helpers, `user_preferences`, deactivated/suspended visibility policy.                            | Passes              | Not applied     |
| `20260301000008_communities.sql`                                | Communities, members, invitations, helper functions and all community RPCs.                                                                                   | Passes              | Not applied     |
| `20260301000009_posts_social_content.sql`                       | Post extensions, media, likes, comments, comment likes, bookmarks, hashtags, mentions, polls, `create_post`, `vote_poll`.                                     | Passes              | Not applied     |
| `20260301000010_stories_messaging_storage.sql`                  | Stories/views, conversations/members/messages/reactions, message validation, storage buckets including private `message-media`, guarded realtime publication. | Passes              | Not applied     |
| `20260301000011_notifications.sql`                              | Notifications, preferences, triggers, `push_notification`, guarded realtime publication.                                                                      | Passes              | Not applied     |
| `20260301000012_moderation_admin_search_accounts.sql`           | Reports/moderation/audit/settings tables and RPCs for search, trending, mutes, reports, moderation, admin, account lifecycle/export.                          | Passes              | Not applied     |

## Applying locally (disposable cluster)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File supabase\tests\run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```

The runner creates a temporary trusted PostgreSQL cluster on a free loopback port, applies
`supabase/tests/local_bootstrap.sql` (stand-ins for `auth`, `storage`, and roles), seeds a stale
counter fixture and runs reconciliation assertions around migration `000006`, applies every
migration in filename order, then runs `social_graph_rpc_test.sql`, `features_rls_test.sql`,
`session_security_test.sql`, the read-only deployment verification scripts (`verify_13`–`15`,
`verify_22`–`30`), and `run-concurrency-tests.mjs`. The cluster is removed on exit.

## Migrations 13–30

Migrations `13`–`28` deliver push tokens, social/privacy features, profile privacy, verification,
shorts, marketplace (free, no fees), jobs, presence, admin account/content controls and hashtags.
Migration `29` adds registration profile fields, updates the signup trigger, restores the
`profiles_public` masking view, and adds session tracking/revocation RPCs. Migration `30` hardens
session management: the current session id is read from the JWT `session_id` claim instead of
client parameters; `revoke_my_session` verifies ownership in `auth.sessions`, deletes refresh
tokens and the session row, never swallets errors, and refuses to revoke the current session. It
also revokes migration 19's stale anonymous column grants on `chatty.profiles`.

Supabase Auth access tokens stay valid until their normal expiry after revocation; refresh tokens
are deleted immediately so the revoked device cannot renew its access token.

Remote deployment uses `.github/workflows/deploy-supabase-migrations.yml` only. The planner
supports versions `13`–`30` with dependency checks; deploy pending migrations in order (for example
`23-30` once `22` is recorded, or `29-30` once `28` is recorded). Each migration is followed by a
read-only `verify_<suffix>.sql` check before history is recorded. Never apply SQL manually to
production and never modify an already applied migration.

## Remote status and deployment

Remote history verified by the deployment workflow on 2027-01-01 before this deployment:

- Applied: `01`–`12`, `14`–`22`.
- Pending: optional `13`, and `23`–`30`.
- Deployment run on `main`: `.github/workflows/deploy-supabase-migrations.yml` with
  `migration_range = 23-30` and confirmation `DEPLOY eipzeawewoyxtkrxexps`.
- The workflow reads remote history first, refuses already-applied versions, executes each
  migration in a transaction, runs the matching read-only `verify_<suffix>.sql`, then records
  history. It fails before history recording if SQL or verification fails.
- After deployment, confirm the run summary and read-only validation, then reload the PostgREST
  schema cache if the API does not show new objects immediately.

Additional owner configuration outside SQL migrations:

1. Keep `chatty` in **Project Settings → API → Exposed schemas**.
2. Add the Web origin(s) plus `chatty://auth-callback/confirm` and `chatty://auth-callback/recovery`
   to the Supabase Auth redirect allow-list.
3. Configure SMTP so confirmation and recovery emails are delivered.

Never modify an applied migration; create a new numbered migration for follow-up changes.
