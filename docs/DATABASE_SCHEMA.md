# Database Schema

Target schema: **`chatty`** inside PostgreSQL (Supabase project `eipzeawewoyxtkrxexps`). All tables
have RLS enabled; grants are explicit per role. The `public` schema is not used for application
tables.

## Identity and profiles

| Object                    | Purpose                                                                                                                                                                                                                                                                                                                                                                                  |
| ------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `chatty.profiles`         | One row per `auth.users` id. Username, display name, bio, avatar/cover URLs, website, location, `location_visible`, `is_private`, verified flag, follower/following counts, provider/theme flags, `is_suspended`, `suspended_reason`, `suspended_at`, `deactivated_at`, `last_active_at`, timestamps. Suspended/deactivated profiles are hidden from other users' SELECT via RLS policy. |
| `chatty.user_roles`       | `(user_id, role)` with role check `admin` or `moderator`; users can read their own rows only.                                                                                                                                                                                                                                                                                            |
| `chatty.user_preferences` | Per-user settings: theme, notification flags, messaging permission, private account flag, online status visibility, language.                                                                                                                                                                                                                                                            |
| `auth.users` trigger      | Migration `000002` + `000007` create/update the profile row from user metadata and protect internal columns with `protect_profile_columns()`.                                                                                                                                                                                                                                            |

Helpers: `has_any_role`, `is_admin`, `is_moderator`, `is_account_blocked`, `protect_profile_columns`,
`set_updated_at`.

## Social graph (migrations 03–06)

- `chatty.follows(follower_id, following_id, status)` with `accepted` / `pending`; follow counters
  maintained transactionally on profiles and reconciled in migration `000006`.
- `chatty.blocks(blocker_id, blocked_id)` and `chatty.mutes(muter_id, muted_id)`.
- RPCs: follow/unfollow/remove follower, accept/reject follow requests, block/unblock, mute/unmute,
  bounded `search_users` / suggested users; `get_follow_list`, `list_blocked_users`,
  `list_muted_users` added in migration 12. Blocking hides content and prevents follows and direct
  messages using `is_blocked_between`.

## Communities (migration 08)

- `chatty.communities`: slug, name, description, `is_private`, owner, member count, timestamps.
- `chatty.community_members`: role (`owner`, `admin`, `moderator`, `member`), status (`active`,
  `pending`, `banned`, `invited`).
- `chatty.community_invitations`: inviter/invitee/status.
- RPCs: `create_community`, `join_community`, `leave_community`, `approve_community_request`,
  `reject_community_request`, `invite_to_community`, `respond_community_invitation`,
  `set_community_member_role`, `remove_community_member`, `set_community_ban`.

## Content (migration 09)

- `chatty.posts`: author, content, visibility (`public`, `followers`, `private`, `community`),
  `community_id`, `repost_of`, `quoted_post_id`, link fields (`link_url`, `link_title`,
  `link_description`, `link_image`), location, edit timestamp, `is_hidden`, likes/comments/reposts
  counts, timestamps.
- `chatty.post_media`: `(post_id, position, type, storage_path, url, thumbnail_url, width, height,
duration_seconds, alt_text)`.
- `chatty.post_likes`, `chatty.comments` (nested via `parent_id`, likes count, `is_hidden`,
  `edited_at`), `chatty.comment_likes`.
- `chatty.bookmark_collections`, `chatty.bookmarks`.
- `chatty.hashtags`, `chatty.post_hashtags`, `chatty.post_mentions`.
- `chatty.poll_options`, `chatty.poll_votes` (one vote per user per poll enforced).
- RPCs: `create_post(...)`, `vote_poll(p_option_id)`, search RPCs in migration 12.

## Stories, messaging and storage (migration 10)

- `chatty.stories`: author, media type/path/url, caption, privacy (`public`, `followers`,
  `close_friends`, `private`), expires_at (24 h default), timestamps.
- `chatty.story_views`: viewer + viewed_at, unique per story/viewer; helpers `can_view_story`.
- `chatty.conversations`: `direct` or `group`, title, created_by, last_message_at.
- `chatty.conversation_members`: conversation, user, role (`owner`, `admin`, `member`), joined/left
  timestamps, last_read_at.
- `chatty.messages`: sender, content, attachment metadata (storage path, url, type, filename,
  size), reply/edit/delete fields; inserts validated by `validate_message_insert` (membership,
  blocks, messaging permissions).
- `chatty.message_reactions`: unique per message/user/emoji.
- RPCs: `get_or_create_direct_conversation`, `create_group_conversation`, `leave_conversation`,
  `add_conversation_members`, `mark_conversation_read`, `set_conversation_member_role`.

Storage buckets and policies are described in `STORAGE.md`.

## Notifications (migration 11)

- `chatty.notifications`: recipient, actor, type, group type, entity type/id, JSON `data`,
  `is_read`, timestamps.
- `chatty.notification_preferences`: per user and group (`follows`, `likes`, `comments`, `mentions`,
  `reposts`, `messages`, `communities`, `system`) with enabled toggle.
- Triggers create in-app notification rows for social and message events; `push_notification` is
  guarded by preferences. Delivery to external push/email providers is **not** configured.

## Moderation, admin, search and account lifecycle (migration 12)

- `chatty.reports`: reporter, target type/id, reason, details, status
  (`open`/`resolved`/`dismissed`), resolution, resolution note, resolving moderator.
- `chatty.moderation_actions`: moderator, action, target, reason, metadata.
- `chatty.audit_logs`: actor, action, entity, metadata.
- `chatty.platform_settings`: key/value JSONB. Seeded keys: `platform.name`,
  `platform.registration_open`, `platform.max_post_length`, `platform.max_media_per_post`,
  `moderation.auto_hide_reports`. Select is admin-only; some values are intentionally descriptive
  and must not be treated as the only enforcement layer.
- RPCs: `search_posts`, `search_communities`, `trending_hashtags` (counts computed from real posts
  in a time window — no synthetic data), `get_follow_list`, `list_blocked_users`,
  `list_muted_users`, `mute_user`, `unmute_user`, `report_content`,
  `moderate_set_user_suspension`, `moderate_set_content_hidden`, `moderate_resolve_report`,
  `list_moderation_reports`, `admin_set_role`, `admin_set_setting`, `admin_list_users`,
  `admin_dashboard_stats`, `admin_list_audit_logs`, `admin_list_moderation_actions`,
  `touch_activity`, `deactivate_my_account`, `reactivate_my_account`, `delete_my_account`,
  `export_my_data`.

`export_my_data()` returns the caller's own data as JSON for the Settings download. `delete_my_account()`
marks the account for deletion/deactivates it according to the migration's logic; it is invoked only
after explicit user confirmation in the UI.
