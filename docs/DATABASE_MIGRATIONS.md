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

The runner creates a temporary trusted PostgreSQL 17 cluster on a free loopback port, applies
`supabase/tests/local_bootstrap.sql` (stand-ins for `auth`, `storage`, and roles), seeds a stale
counter fixture and runs reconciliation assertions around migration `000006`, applies every
migration in filename order, then runs `social_graph_rpc_test.sql`, `features_rls_test.sql`, and
`run-concurrency-tests.mjs`. The cluster is removed on exit.

## Applying remotely (owner action, not performed)

Remote application requires Supabase project access, a database password/connection, and either the
Supabase CLI/Dashboard SQL editor or a migration runner. This session had no `supabase` CLI, no
database password, stopped Docker, and no authenticated `gh`. Recommended owner steps:

1. Review all migrations `01`–`12`.
2. Apply them in order to project `eipzeawewoyxtkrxexps` using the Supabase CLI link/push with the
   owner's database password stored in a secure local/CI secret, or paste them in order in the
   Dashboard SQL editor.
3. Expose the `chatty` schema in **Project Settings → API → Exposed schemas**.
4. Verify with queries using the publishable key and an authenticated test user.
5. Run the SQL suite against a disposable Supabase branch or local stack before promoting.

Do not modify an applied migration; create a new numbered migration for follow-up changes.
