# Mobile Setup (Android)

## Current implementation

The Android client (`apps/android`) is Kotlin + Jetpack Compose + Material 3 in a single `:app`
module using MVVM/Clean Architecture folders. It provides:

- Backend configuration guard: if `CHATTY_SUPABASE_URL` / `CHATTY_SUPABASE_ANON_KEY` are blank, the
  app shows setup instructions instead of crashing.
- Authentication via Supabase Auth email/password: sign in, register (username + display name
  metadata), password recovery email, session restore, sign-out.
- Native auth deep links with the PKCE flow: `chatty://auth-callback/confirm` (email
  confirmation) and `chatty://auth-callback/recovery` (password recovery). `MainActivity`
  handles cold-start and warm links. Recovery links open the new-password screen. Confirmation
  links keep an existing signed-in session. Add both `chatty://` URLs to the Supabase Auth
  redirect allow-list. The Web redirect configuration is not changed.
- Custom screen stack with a bottom navigation bar (Home, Explore, Post, Chats, Groups, Me) and
  back handling. Notifications, settings, post detail, profiles, community detail, and chats are
  pushed as detail screens.
- Home feed with stories bar (image/video story upload, viewer, delete own story), post cards,
  follow requests, suggested people, pagination-by-refresh, likes, bookmarks, reposts, polls,
  quote button, delete, and reporting.
- Post composer: text, up to 4 images or one video uploaded to the `posts` / `post-videos` storage
  buckets, audience selector, community selector, poll options, location, link fields, quote mode.
- Post detail: nested comments and replies, comment likes, edit/delete post, poll voting, report
  post/comment, repost, bookmark.
- Profiles: posts, followers, following, saved posts for the owner; follow/unfollow,
  accept/reject follow requests, direct message, block/unblock, mute/unmute, report, edit profile
  (display name, bio, website, location visibility, private account), avatar and cover upload to
  `avatars` / `covers`.
- Explore: search posts, hashtags, users and communities via `search_posts`, `search_users` and
  `search_communities`; trending hashtags via `trending_hashtags`; suggested users; follow and
  community join requests.
- Direct and group messaging: conversation list with unread counts and mute state, user search,
  direct chat creation via `get_or_create_direct_conversation`, group creation via
  `create_group_conversation`, message sending, polling refresh every 4 seconds, attachments to
  the private `message-media` bucket resolved through signed URLs, reactions, edit/delete own
  messages, mute and leave, mark read via `mark_conversation_read`.
- Communities: search, create, join/leave, member list with role changes (promote/demote/remove/
  ban), pending join requests (approve/reject), invitations sent from search and invitations
  received through `community_invitations`, community feed, report community.
- Notifications: list, mark one/all read, delete, per-group notification preferences.
- Settings and account lifecycle: theme, notification preferences, mention/message audiences,
  activity status, data export via `export_my_data` (copy JSON), blocked and muted user lists with
  unblock/unmute, deactivate via `deactivate_my_account`, reactivate via `reactivate_my_account`,
  permanent deletion via `delete_my_account` followed by sign-out.
- Moderation queue for moderators/admins: list reports by status, dismiss/resolve/remove, hide and
  unhide content, suspend and unsuspend the reported author.
- `INTERNET` permission in the manifest. No mock or in-memory data: reads and writes use the
  existing `chatty` tables, RPCs, RLS and Storage buckets.

The legacy Phase 01 `HomeRoute` foundation shell remains in the codebase and its unit tests still
run, but `MainActivity` no longer routes to it.

## Not yet implemented on Android

Push notifications require a provider and are not connected. App Links for a future HTTPS domain,
background media transcoding, and store release signing are not configured. Auth deep links use
the custom `chatty://` scheme. Android applies the saved theme preference only as stored data;
the UI follows the system dark theme.

## Toolchain

| Item        | Value                     |
| ----------- | ------------------------- |
| Gradle      | 9.6.0 wrapper (committed) |
| AGP         | 9.5.3                     |
| Kotlin      | 2.4.21                    |
| Compose BOM | 2026.09.00                |
| compileSdk  | 37                        |
| targetSdk   | 36                        |
| minSdk      | 26                        |
| JVM target  | 17                        |

## Configuration

Provide the public Supabase values using any of (highest precedence first):

1. Gradle properties: `-PCHATTY_SUPABASE_URL=... -PCHATTY_SUPABASE_ANON_KEY=...`
2. Environment variables with the same names
3. Untracked `apps/android/local.properties`:

```properties
sdk.dir=C\:\\Users\\you\\AppData\\Local\\Android\\Sdk
CHATTY_SUPABASE_URL=https://your-project.supabase.co
CHATTY_SUPABASE_ANON_KEY=your-publishable-key
```

Only the publishable/anon key belongs in the client. Never add a service-role key. The file is
git-ignored. When values are absent the app still builds and displays setup instructions.

## Build and test

```bash
cd apps/android
export ANDROID_HOME="$HOME/AppData/Local/Android/Sdk"   # PowerShell: $env:ANDROID_HOME = ...
./gradlew :app:testDebugUnitTest :app:assembleDebug --console=plain
```

Windows PowerShell: `.\gradlew.bat :app:testDebugUnitTest :app:assembleDebug --console=plain`.
Validated locally: build successful with unit tests passing and a debug APK produced. Release
signing and store packaging are intentionally not configured.

## Backend prerequisite

Remote `chatty` schema exposure is required for every feature to succeed against the hosted
project. Until migrations are applied and the schema is exposed, Auth requests can succeed while
PostgREST calls return 406 and the app shows error states with retry.
