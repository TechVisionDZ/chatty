# Web Setup

## Requirements

- Node.js 22.12+ (validated on v26.15.1), npm 10.9+ (validated on 11.21.3).
- Supabase project URL and publishable (client-safe) key.

## Configuration

```bash
cp apps/web/.env.example apps/web/.env.local
```

Set in `apps/web/.env.local`:

| Variable                        | Required | Notes                                       |
| ------------------------------- | -------- | ------------------------------------------- |
| `VITE_SUPABASE_URL`             | Yes      | e.g. `https://<project-ref>.supabase.co`    |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Yes      | Publishable key; never a secret/service key |
| `VITE_API_BASE_URL`             | No       | Optional self-hosted API base URL           |

`.env.local` is ignored by Git and must never be committed. Values are validated at startup by
`src/lib/env.ts`.

## Commands

```bash
npm ci
npm run dev:web        # http://localhost:5173
npm run lint:web
npm run typecheck:web
npm run test:web       # Vitest, 9 files / 48 tests
npm run build:web      # tsc -b && vite build → apps/web/dist
npm run format:check
npm run verify:web     # lint + typecheck + test + build + format check
```

## Routing

Routes are hash-based, so static hosting needs no SPA fallback rewrite:

`#/feed`, `#/explore`, `#/post/:id`, `#/u/:id` (query `tab=followers|following|saved`),
`#/messages`, `#/messages/:conversationId`, `#/communities`, `#/c/:communityId`,
`#/notifications`, `#/settings`, `#/admin`, `#/legal/terms|privacy|guidelines`.

Unknown routes show a not-found panel. The admin link in navigation appears only for users whose
roles include admin/moderator; the server RPCs/RLS enforce access regardless.

## Feature notes

- **Feed / Explore:** feed queries followed/community posts via the database; Explore supports
  text/hashtag/community search and shows trending hashtags computed from real posts.
- **Composer:** text, media upload (images/video to public buckets), poll options, visibility,
  community selection, quote repost, location, and link fields.
- **Post detail / comments:** nested replies, likes, bookmarks, poll voting, edit/delete own
  content, reporting.
- **Stories:** active stories bar; create image/video stories with privacy, view tracking and
  viewer list for own stories.
- **Messages:** conversation list, direct conversation creation, group creation, member management,
  text/attachment sending, reactions, read markers, realtime refresh.
- **Communities:** list/search, create, join/leave/pending approval for private communities,
  invitations, member role management, bans.
- **Notifications:** list, mark read/all, delete, per-group preference toggles, navigation to the
  related post/profile/community/conversation.
- **Settings:** theme (system/light/dark), privacy/messaging preferences, blocked and muted lists
  with unblock/unmute, JSON data export download, deactivate/reactivate, delete account (typed
  confirmation required).
- **Admin:** role-gated tabs for stats, reports/resolution, users/roles/suspension, moderation and
  audit logs, and platform settings. Unauthorized users see an informational panel.

## Known limitations

- Runtime behavior against the remote project requires the migrations to be applied and the
  `chatty` schema exposed in the Data API; until then data calls fail with a schema/config error.
- Analytics dashboards, ads, payments, push notifications, email delivery, OAuth, E2E encryption,
  and video transcoding are not implemented.
