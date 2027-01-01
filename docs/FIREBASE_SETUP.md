# Firebase Cloud Messaging (FCM) Setup

Chatty's push-notification code is implemented for **Web**, **Android** and the **Supabase
backend**, but no Firebase project, credentials or configuration files exist in this repository.
Push delivery stays disabled until the owner performs the manual steps below and supplies real
Firebase configuration. Do not treat push as working until an end-to-end test on a real Web
browser and a real Android device succeeds.

## What is already in the code

| Area | Implementation |
| --- | --- |
| Database | Migration `20260301000031_fcm_notification_delivery.sql` extends `chatty.device_tokens`, adds auth-derived RPCs `register_device_token`, `unregister_device_token`, `list_my_device_tokens`, adds `chatty.push_deliveries` outbox with dedupe/retry, and enqueues a delivery for every in-app notification when the user enabled push, did not mute that category, and the account is active. |
| Server | `supabase/functions/fcm-dispatch` claims pending deliveries with the service role, checks preferences/account status again, builds localized notification copy and deep links, sends FCM HTTP v1 messages to every device token for the user, and deletes tokens that FCM reports as invalid/unregistered. `supabase/functions/_shared/firebase.ts` handles the Google service-account JWT and FCM HTTP v1 payload. |
| Web | `apps/web/src/lib/firebase.ts` lazily loads the Firebase Web SDK, requests browser permission from the Settings page, registers the service worker, obtains/refreshes the FCM token and stores it through the `register_device_token` RPC. `apps/web/src/features/notifications/push.ts` wires registration to the `push_notifications` preference, sign-out cleanup, foreground messages and `list_my_device_tokens`. `apps/web/firebase-messaging-sw.template.js` is emitted by Vite as `/firebase-messaging-sw.js` with only public Firebase Web config injected at build/dev time. |
| Android | Gradle adds Firebase BOM + `firebase-messaging` (and the Google Services plugin only when `apps/android/app/google-services.json` exists). `ChattyMessagingService` syncs token refreshes and displays foreground/data notifications; `ChattyPushManager` creates notification channels (`chatty_messages`, `chatty_social`, `chatty_security`), checks `POST_NOTIFICATIONS`, registers/unregisters tokens and builds deep-link intents. `PushRoutes.kt` maps routes to screens. Without `google-services.json`, `BuildConfig.FIREBASE_CONFIGURED` is false and the app builds/runs with push disabled. |

Nothing here contains a real API key, service account private key, VAPID key pair or
`google-services.json`. Never commit those values.

---

## 1. Manual Firebase Console steps (owner)

1. Sign in at <https://console.firebase.google.com> and **Add project** (for example `chatty-prod`).
   Google Analytics is optional.
2. **Project settings → General → Your apps**:
   - Add a **Web app** (nickname `Chatty Web`, register the production HTTPS origin such as the
     Cloudflare Workers URL and `http://localhost:5173` for local development if needed). Copy the
     `firebaseConfig` values: `apiKey`, `authDomain`, `projectId`, `storageBucket`,
     `messagingSenderId`, `appId`. These are public and go into `apps/web/.env.local` /
     deployment build variables as `VITE_FIREBASE_*`.
   - Add an **Android app** with package name `chatty.techvisiondz.com` (use the debug package
     `chatty.techvisiondz.com.debug` only if you also want debug-build push; the standard release
     application ID is `chatty.techvisiondz.com`). Download `google-services.json` and save it
     manually as `apps/android/app/google-services.json`. This path is git-ignored. Do not paste it
     into chat or commit it.
3. **Project settings → Cloud Messaging → Web Push certificates**: generate a key pair (or import
   one) and copy the public key into `VITE_FIREBASE_VAPID_KEY`. Register the service worker origin
   in the browser via the app; no server-side VAPID private key is needed.
4. **Project settings → Service accounts**: generate a new private key for the Firebase Admin SDK
   (JSON). Keep the JSON out of Git. It becomes the Supabase Edge Function secret
   `FIREBASE_SERVICE_ACCOUNT_JSON` (or split into `FIREBASE_PROJECT_ID`,
   `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`).
5. **Cloud Messaging API (V1)**: confirm it is enabled under **Project settings → Cloud
   Messaging** (Google Cloud console → APIs & Services → Firebase Cloud Messaging API). Legacy
   server keys are not used.
6. **Android Web Push requirements**: for Web, serve the site over HTTPS (Cloudflare Workers URL is
   fine; `localhost` is allowed for development). No custom domain is assumed by the code.
7. If Android release builds need push, add your release SHA-1/SHA-256 fingerprints to the Android
   app in Firebase Console and download a fresh `google-services.json`, or configure the build to
   use the same Firebase project with the debug fingerprints during testing.

## 2. Web configuration (public values only)

Copy `apps/web/.env.example` to an untracked `apps/web/.env.local` and set:

```dotenv
VITE_FIREBASE_API_KEY=
VITE_FIREBASE_AUTH_DOMAIN=
VITE_FIREBASE_PROJECT_ID=
VITE_FIREBASE_STORAGE_BUCKET=
VITE_FIREBASE_MESSAGING_SENDER_ID=
VITE_FIREBASE_APP_ID=
VITE_FIREBASE_VAPID_KEY=
```

For a hosted build (Cloudflare Workers or CI), add the same names as build-time environment
variables. Leave all seven blank to omit Firebase entirely (validated by `readPublicEnvironment`).
The Vite config emits `/firebase-messaging-sw.js` from
`apps/web/firebase-messaging-sw.template.js`, injecting only the public Web config; the same file is
served by the dev server at `/firebase-messaging-sw.js`.

After deploying, sign in on Web, open **Settings → Notifications**, enable **Push notifications**
and allow browser notifications. The browser token is registered through
`chatty.register_device_token` and can be inspected with `chatty.list_my_device_tokens`.

## 3. Android configuration

1. Place the downloaded file at `apps/android/app/google-services.json` (ignored by Git).
2. Rebuild: `./gradlew :app:assembleDebug` (or the release build with existing signing variables).
   When the file is present the Google Services plugin applies automatically and
   `BuildConfig.FIREBASE_CONFIGURED` becomes `true`.
3. Without the file, builds still succeed; the Settings screen explains that Firebase is not
   configured and no token is registered.
4. On Android 13+ the app asks for `POST_NOTIFICATIONS` only from **Settings → Permissions → Allow
   notifications**. After permission and the `push_notifications` preference are enabled, the app
   registers the FCM token and refreshes it on `onNewToken` and app start. Signing out unregisters the
   current token.

## 4. Supabase backend configuration

### 4.1 Apply migration 31

The migration `supabase/migrations/20260301000031_fcm_notification_delivery.sql` is appended and
requires migration 22 (and therefore 13) first. Deploy it with the existing workflow:

- `.github/workflows/deploy-supabase-migrations.yml` — choose range `31` (or `30-31` / `23-31`)
  and confirm with `DEPLOY eipzeawewoyxtkrxexps`.
- Verification SQL: `.github/scripts/supabase-migrations/verify_31.sql`.
- Never edit previously applied migrations.

Migration 31 stores **no Firebase credentials**. It only adds token metadata, RPCs, the delivery
queue and triggers. Rows in `chatty.push_deliveries` are only readable/writable with the
`service_role`; clients have no table privileges.

### 4.2 Set Edge Function secrets

Set secrets with the Supabase CLI (replace placeholders locally; never commit them):

```bash
supabase secrets set --project-ref eipzeawewoyxtkrxexps \
  FIREBASE_SERVICE_ACCOUNT_JSON='<entire service-account JSON on one line>'
# or:
# FIREBASE_PROJECT_ID=... FIREBASE_CLIENT_EMAIL=... FIREBASE_PRIVATE_KEY='-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n'
# Optional web origin for clickable notification links (Cloudflare Workers URL or localhost:5173):
# CHATTY_WEB_APP_URL=https://<your-worker>.workers.dev
# Optional shared secret accepted as x-dispatch-secret:
# FCM_DISPATCH_SECRET=<random-long-secret>
```

`supabase/functions/.env.example` documents the same names for local use. `FIREBASE_PRIVATE_KEY`
may contain literal `\n` sequences; the function normalizes them.

### 4.3 Deploy the Edge Function

`supabase/config.toml` sets `verify_jwt = false` for `fcm-dispatch` because the function performs
its own authorization check (service-role bearer token or `FCM_DISPATCH_SECRET`). Deploy:

```bash
supabase functions deploy fcm-dispatch --project-ref eipzeawewoyxtkrxexps
```

Do not deploy the service-role key to clients. `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are
provided by the Supabase Edge Function runtime; do not pass them into web or Android builds.

### 4.4 Schedule dispatch

The function processes a batch of pending deliveries per invocation. Schedule it server-side, for
example with Supabase Cron (`pg_cron` + `pg_net`) or an external authenticated scheduler:

```sql
-- Example only: replace the project URL and secret, and store the secret in Vault.
select cron.schedule(
  'chatty-fcm-dispatch',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://eipzeawewoyxtkrxexps.supabase.co/functions/v1/fcm-dispatch',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-dispatch-secret', '<FCM_DISPATCH_SECRET>'
    ),
    body := '{"limit": 50}'::jsonb
  );
  $$
);
```

If you use the service-role bearer token instead of `FCM_DISPATCH_SECRET`, keep the key in Supabase
Vault rather than embedding it in SQL history. An external cron/Cloudflare Worker calling the
function with the same header also works. A shorter interval (every minute) is typical; higher
volume can use `limit` up to 50 per invocation.

The function returns `503` with `configured: false` / `FIREBASE_NOT_CONFIGURED` until the service
account secret is set, and `401` without valid authorization. Responses contain counts only, never
tokens or message content.

## 5. Notification behavior and privacy

- Push is enqueued only when `chatty.user_preferences.push_notifications = true`, the category in
  `chatty.notification_preferences` is not disabled, and the recipient profile is active
  (`deactivated_at IS NULL` and not suspended). The dispatch function re-checks these before sending.
- One `push_deliveries` row exists per notification (`UNIQUE(notification_id)`); retries use
  exponential backoff up to 5 attempts with a 2-minute claim lock. A notification is delivered to
  every registered device token for the recipient (Web + Android multi-device).
- A token can belong to only one account at a time: `register_device_token` derives the user from
  `auth.uid()` and transfers ownership on `(platform, token)` conflict when another account signs in
  on the same browser/device. Tokens are removed on sign-out, when push is disabled, when the
  account is deleted, and when FCM reports a token as invalid/unregistered.
- Categories map to Android channels: messages → `chatty_messages` (high), system/moderation →
  `chatty_security`, everything else → `chatty_social`. Deep links use `#/` hash routes on Web
  (`#/notifications`, `#/post/<id>`, `#/messages/<id>`, `#/u/<id>`, `#/c/<id>`), and
  `ChattyPushManager`/`PushRoutes` map `messages/<id>`, `post/<id>`, `u/<id>`, `c/<id>`, `p/<id>`,
  `notifications` to Android screens.
- Notification copy is localized (English, French, Arabic, Russian) using each device token's saved
  `locale`; message previews come from the notification payload already generated by the database.

## 6. Manual end-to-end verification checklist (required before claiming push works)

1. Apply migration 31 and confirm `verify_31.sql` passes; deploy `fcm-dispatch` and set secrets.
2. Configure Web env vars, deploy over HTTPS (Cloudflare Workers URL is fine), sign in on an HTTPS
   browser, enable Push notifications and allow browser notifications. Confirm a row appears in
   `chatty.device_tokens` (`platform = 'web'`).
3. Install the Android debug build with `google-services.json`, sign in on a real device (emulator
   push requires Google Play services), grant notification permission and enable Push notifications.
   Confirm a row appears (`platform = 'android'`).
4. Create a second account and trigger a real notification (message, follow, like, comment, mention,
   community activity, security/moderation notice). Confirm both Web and Android receive it in
   background and foreground, tapping opens the correct screen/hash route, and toggling a category
   or `push_notifications` off prevents delivery.
5. Trigger dispatch (wait for cron or invoke the function with the configured secret) and inspect
   `chatty.push_deliveries` status/attempts. Confirm invalid-token cleanup by clearing app data or
   revoking permission and sending again.
6. If any step fails, report it as awaiting configuration/fix — do not describe push as operational
   based on unit tests alone.

## 7. What is NOT done until the manual steps are completed

- No real Firebase project values, `google-services.json`, service account JSON or VAPID key exist
  in the repo.
- No Edge Function has been deployed and no cron job has been created.
- End-to-end Web + Android delivery, token rotation against the live project, and notification
  preferences against the live database have **not** been tested yet.
- iOS native APNs delivery is not implemented (only `platform` accepts `ios` for future use).
