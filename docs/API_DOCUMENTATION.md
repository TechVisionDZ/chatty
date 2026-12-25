# API Documentation

Chatty does not use a separate custom REST server. Clients talk directly to Supabase:

- **Auth API** — email/password sign-in, sign-up, password recovery email, session refresh/sign-out
  via the Supabase client library.
- **PostgREST (Data API)** — table reads/writes under the `chatty` schema, governed by RLS and
  column grants. The schema must be exposed in the remote project's API settings.
- **RPCs** — `POST /rest/v1/rpc/<function>` (Supabase client `supabase.rpc(name, params)`), defined
  in migrations. Multi-step and privilege-sensitive mutations use these functions.

`contracts/openapi/chatty-api.yaml` and `contracts/schemas/*.json` are high-level contracts; where
they differ from the SQL migrations, the migrations are the source of truth. The OpenAPI document's
server URL is illustrative/placeholder and is not a deployed API address.

## Web client modules

| Module                              | Responsibility                                                                                                                      |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `src/lib/supabase.ts`               | Single Supabase client (`db.schema = 'chatty'`, auth persistence).                                                                  |
| `src/lib/env.ts`                    | Public env validation.                                                                                                              |
| `src/features/auth/AuthScreen.tsx`  | Auth UI.                                                                                                                            |
| `src/features/social/api.ts`        | Follow/block/mute, profile update, user search, suggested users, follow requests (migration 06).                                    |
| `src/features/content/api.ts`       | Feed, post fetch/search/trending, `create_post`, edits/deletes, likes, bookmarks, `vote_poll`, comments, media upload/follow lists. |
| `src/features/profile/api.ts`       | Own/other profiles, roles, profile updates and image uploads, block/mute lists and actions.                                         |
| `src/features/stories/api.ts`       | Active stories, `create_story`, delete, view recording, viewers.                                                                    |
| `src/features/messages/api.ts`      | Conversations, messages, attachments + signed URLs, reactions, read markers, group/member RPCs.                                     |
| `src/features/communities/api.ts`   | Search/list/detail, create/join/leave, requests, invitations, member role/removal/ban.                                              |
| `src/features/notifications/api.ts` | List/mark/delete notifications, preferences.                                                                                        |
| `src/features/settings/api.ts`      | User preferences, activity touch, export, deactivate/reactivate/delete account.                                                     |
| `src/features/moderation/api.ts`    | Reports, moderation RPCs, admin stats/users/roles/settings/logs.                                                                    |

## RPC catalog (actual names)

- **Social graph (migration 06):** follow/unfollow/request/accept/reject/remove, block/unblock,
  mute helpers, bounded user search and suggestions. See the migration source for exact signatures
  and parameter names (`get_follow_list`, `list_blocked_users`, `list_muted_users`, `mute_user`,
  `unmute_user` added in 12).
- **Auth/roles/profile:** `has_any_role`, `is_admin`, `is_moderator`, `is_account_blocked`.
- **Communities:** `create_community`, `join_community`, `leave_community`,
  `approve_community_request`, `reject_community_request`, `invite_to_community`,
  `respond_community_invitation`, `set_community_member_role`, `remove_community_member`,
  `set_community_ban`.
- **Content:** `create_post`, `vote_poll`.
- **Stories/messaging:** `create_story`, `get_or_create_direct_conversation`,
  `create_group_conversation`, `leave_conversation`, `add_conversation_members`,
  `mark_conversation_read`, `set_conversation_member_role`.
- **Notifications:** `mark_all_notifications_read` (individual read/delete are table updates under
  RLS; `push_notification` is an internal trigger helper).
- **Search/trending:** `search_posts`, `search_communities`, `trending_hashtags` (real aggregate
  counts; returns empty when there is no data), `get_follow_list`.
- **Moderation/admin:** `report_content`, `moderate_set_user_suspension`,
  `moderate_set_content_hidden`, `moderate_resolve_report`, `list_moderation_reports`,
  `admin_set_role`, `admin_set_setting`, `admin_list_users`, `admin_dashboard_stats`,
  `admin_list_audit_logs`, `admin_list_moderation_actions`.
- **Account lifecycle:** `touch_activity`, `deactivate_my_account`, `reactivate_my_account`,
  `delete_my_account`, `export_my_data`.

Parameter names are defined in the migrations and matched by the feature API modules. Do not rely on
this summary as a substitute for the SQL signatures when writing new clients.

## External integrations

Webhooks, push notification gateways, email APIs, payment APIs, and video transcoding APIs are not
wired. See `EXTERNAL_SERVICES.md`.
