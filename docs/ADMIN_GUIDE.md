# Admin and Moderation Guide

The web Admin console (`#/admin`) is visible in navigation only when the signed-in user has the
`admin` or `moderator` role in `chatty.user_roles`. Access is enforced server-side: moderation RPCs
check `is_moderator` or `is_admin`, and admin RPCs check `is_admin`. Regular users see an
informational panel and no tabs.

## Roles

- **admin** — full console: overview stats, reports, users and roles, moderation log, audit log,
  platform settings.
- **moderator** — reports and moderation log; can resolve reports, hide/unhide content, and
  suspend/reinstate users.
- Roles can be granted/revoked in **Users & roles** only by an admin, subject to RPC checks (for
  example, self-protection rules in the migration). Role changes are recorded in the audit log.

## Tabs

1. **Overview (admin)** — calls `admin_dashboard_stats()` for counts of users, active users (7 d),
   suspended/deactivated users, posts, hidden posts, comments, communities, active stories, messages,
   and open/total reports, plus role counts.
2. **Reports** — filter by `open`, `resolved`, `dismissed`; shows target type/id, reason, reporter,
   preview/author when available. **Resolve…** opens a dialog with resolution options:
   `content_removed`, `user_suspended`, `resolved_no_action`, `dismissed` and an optional note.
   Choosing `content_removed` hides the target post/comment/story/message; `user_suspended`
   suspends the target author with the note as reason. Quick buttons hide posts/comments or suspend
   an author directly. Every call is an RPC.
3. **Users & roles (admin)** — search by username/name/email; shows joined date, follower count,
   last active, suspension status/reason, roles. Actions: grant/revoke admin, grant/revoke
   moderator, suspend/reinstate with a reason (self-suspension button is disabled in UI and backend
   enforces rules). Emails are returned only to admins by the server RPC.
4. **Moderation log** — `admin_list_moderation_actions(limit)`: action, target, moderator, reason,
   time.
5. **Audit log (admin)** — `admin_list_audit_logs(limit)`: actor, action, entity, time.
6. **Settings (admin)** — edits seeded `platform_settings` keys (`platform.name`,
   `platform.registration_open`, `platform.max_post_length`, `platform.max_media_per_post`,
   `moderation.auto_hide_reports`) via `admin_set_setting(key, value)`. Values are stored server-side;
   some are descriptive and server-side validation remains authoritative.

## Rules and limitations

- External moderation services are **not** connected; reports are queued and reviewed manually.
- Settings such as `moderation.auto_hide_reports` are informational unless a database function
  consumes them; do not assume automatic takedowns beyond what the migrations implement.
- If the remote `chatty` schema is not exposed or migrations are not applied, the console will show
  errors instead of data.
