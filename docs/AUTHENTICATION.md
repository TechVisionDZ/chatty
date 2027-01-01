# Authentication

## Implemented

- **Provider:** Supabase Auth email/password. The remote project's `/auth/v1/health` returned 200
  during the audit; no other auth provider is enabled/configured by this repository.
- **Web (`apps/web`):** `AuthScreen` supports sign-in, registration (email, password, username,
  display name → user metadata), and password recovery email request. `App.tsx` restores the
  session with `supabase.auth.getSession()`, subscribes to `onAuthStateChange`, and renders the
  authenticated app shell once a session exists. Sign-out is available in the header. Auth errors
  are shown as readable messages.
- **Android:** `SupabaseAuthRepository` implements sign-in, sign-up (username/display_name
  metadata), password recovery, session restore, sign-out, and observes `sessionStatus`.
  `MainActivity` shows the auth flow when no user is present, then the signed-in app shell.
- **Android deep links:** Auth uses the PKCE flow with the custom scheme `chatty://auth-callback`.
  Sign-up emails redirect to `chatty://auth-callback/confirm`; recovery emails redirect to
  `chatty://auth-callback/recovery`. `MainActivity` handles both cold-start and warm intents
  (`singleTop`) and passes the URI to `AuthViewModel.completeAuthLink`. The parser accepts PKCE
  `code` links and implicit `#access_token` links, and shows an error for expired or missing codes.
  A recovery link opens the "Choose a new password" screen. A confirmation link keeps an existing
  signed-in session and only shows a message. The Web client still uses
  `window.location.origin` as its redirect URL; both Web origins and the two `chatty://` URLs
  must be in the Supabase Auth redirect allow-list.
- **Server-side authorization:** permissions are enforced in PostgreSQL RLS and RPCs using
  `auth.uid()` and role helpers. Hiding admin links in the UI is UX only.

## Account profile creation

A trigger on `auth.users` creates the `chatty.profiles` row from sign-up metadata. If an existing
Auth user has no profile, client/profile fetch shows an error rather than inventing data.

## Session and routing notes

- Web uses hash routing (`#/...`), so email links should target the deployed app origin. For local
  development the Vite server is `http://localhost:5173`; the remote Auth Site URL was observed as
  `http://localhost:3000` during the audit and must be aligned by the project owner.
- Password recovery / verification emails require an email provider. The remote project's built-in
  SMTP settings were not configured or verified in this session; production email delivery is an
  owner task.

## Not configured / not implemented

- OAuth providers (Google, Apple), magic links, passkeys, MFA, and phone auth are not configured.
- Push notifications are not implemented.
- Android App Links for a future HTTPS production domain are not configured. Android auth links
  use the `chatty://auth-callback` custom scheme.
- Account deletion: the web Settings page requires typed confirmation before calling
  `delete_my_account()` and signing out; backend behavior is defined in migration `000012`.
- Never place a service-role key or database password in client code or `VITE_*` variables.
