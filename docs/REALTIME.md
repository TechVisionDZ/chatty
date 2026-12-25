# Realtime

## Implemented

- **Messages page:** when a conversation is open, `apps/web/src/pages/MessagesPage.tsx` subscribes
  to Supabase Realtime `postgres_changes` for `chatty.messages` (filtered by
  `conversation_id=eq.<id>`) and `chatty.message_reactions`, reloading the thread on relevant
  changes. Subscription setup is wrapped so an unavailable publication or schema error does not
  break the page; the conversation still loads via normal queries.
- **Database publication:** migrations `000010` (messages/reactions) and `000011` (notifications)
  contain guarded `DO` blocks that add the tables to the `supabase_realtime` publication only if
  the publication exists. Applying the migrations to a Supabase project where the publication
  exists enables those tables.
- **Badges:** header notification and message counts are fetched via queries and refreshed on
  navigation and every 30 seconds; they are not required to be realtime.

## Not implemented / not verified

- Realtime delivery was not verified against the remote project because the migrations and schema
  exposure are pending.
- Presence/online status, typing indicators, live feed updates, and story view live updates are not
  implemented. The `user_preferences.online_status_visible` / privacy preference is stored but no
  presence service consumes it yet.
- Web push notifications and Android push (FCM/APNs) are not configured. In-app notifications are
  persisted by database triggers and displayed on the Notifications page/header badge.
