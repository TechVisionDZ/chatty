/**
 * Supabase Edge Function: fcm-dispatch
 *
 * Drains chatty.push_deliveries and sends pending notifications through
 * Firebase Cloud Messaging HTTP v1 using a server-side service account.
 *
 * Security:
 *  - Never callable by ordinary clients without the server secret/service key.
 *  - No Firebase credentials are stored in the database or returned in responses.
 *  - Respects user push preference, per-category preference, account status,
 *    token ownership and removes invalid/expired FCM tokens.
 *
 * Invocation:
 *  - Scheduled by Supabase Cron (pg_cron + pg_net) or any trusted server job.
 *  - POST with `Authorization: Bearer <service-role-key>` OR
 *    `x-dispatch-secret: <FCM_DISPATCH_SECRET>`.
 */

import { createClient } from 'jsr:@supabase/supabase-js@2';

import {
  buildAndroidChannel,
  buildNotificationCopy,
  buildRoute,
  getGoogleAccessToken,
  loadServiceAccount,
  sendFcmMessage,
  serializeFcmData,
  type DeliveryNotification,
  type FirebaseServiceAccount,
} from '../_shared/firebase.ts';

const JSON_HEADERS = { 'Content-Type': 'application/json' };

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: JSON_HEADERS });
}

function isAuthorized(req: Request, serviceRoleKey: string, dispatchSecret: string | undefined): boolean {
  const auth = req.headers.get('Authorization')?.trim() ?? '';
  if (serviceRoleKey && auth === `Bearer ${serviceRoleKey}`) {
    return true;
  }
  const suppliedSecret = req.headers.get('x-dispatch-secret')?.trim() ?? '';
  return Boolean(dispatchSecret && suppliedSecret && suppliedSecret === dispatchSecret);
}

interface ClaimedDelivery {
  readonly delivery_id: string;
  readonly notification_id: string;
  readonly user_id: string;
  readonly attempts: number;
  readonly max_attempts: number;
}

interface DeviceTokenRow {
  readonly id: string;
  readonly token: string;
  readonly locale: string | null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { status: 204 });
  }
  if (req.method !== 'POST') {
    return json({ error: 'Method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')?.trim() ?? '';
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')?.trim() ?? '';
  if (!supabaseUrl || !serviceRoleKey) {
    return json({ error: 'Supabase server environment is not configured.' }, 500);
  }

  const dispatchSecret = Deno.env.get('FCM_DISPATCH_SECRET')?.trim() || undefined;
  if (!isAuthorized(req, serviceRoleKey, dispatchSecret)) {
    return json({ error: 'Unauthorized' }, 401);
  }

  let serviceAccount: FirebaseServiceAccount | null;
  try {
    serviceAccount = loadServiceAccount({
      FIREBASE_SERVICE_ACCOUNT_JSON: Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON'),
      FIREBASE_PROJECT_ID: Deno.env.get('FIREBASE_PROJECT_ID'),
      FIREBASE_CLIENT_EMAIL: Deno.env.get('FIREBASE_CLIENT_EMAIL'),
      FIREBASE_PRIVATE_KEY: Deno.env.get('FIREBASE_PRIVATE_KEY'),
      FIREBASE_TOKEN_URI: Deno.env.get('FIREBASE_TOKEN_URI'),
    });
  } catch (cause) {
    console.error(
      'Firebase configuration error:',
      cause instanceof Error ? cause.message : 'unknown error',
    );
    return json({ configured: false, error: 'FIREBASE_CONFIGURATION_INVALID' }, 503);
  }

  if (!serviceAccount) {
    return json(
      {
        configured: false,
        error: 'FIREBASE_NOT_CONFIGURED',
        detail:
          'Set FIREBASE_SERVICE_ACCOUNT_JSON (or FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY) as Supabase Edge Function secrets.',
      },
      503,
    );
  }

  let requestedLimit = 25;
  try {
    const body = (await req.json().catch(() => ({}))) as { limit?: unknown };
    if (typeof body.limit === 'number' && Number.isFinite(body.limit)) {
      requestedLimit = Math.max(1, Math.min(50, Math.floor(body.limit)));
    }
  } catch {
    // Empty/invalid JSON body keeps the default batch size.
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const chatty = supabase.schema('chatty');

  const { data: claimed, error: claimError } = await chatty.rpc('claim_push_deliveries', {
    p_limit: requestedLimit,
  });
  if (claimError) {
    console.error('Failed to claim push deliveries:', claimError.message);
    return json({ error: 'CLAIM_FAILED' }, 500);
  }

  const deliveries = (claimed ?? []) as ClaimedDelivery[];
  if (deliveries.length === 0) {
    return json({ configured: true, processed: 0, sent: 0, skipped: 0, failed: 0, invalidTokensRemoved: 0 });
  }

  let accessToken: string;
  try {
    accessToken = await getGoogleAccessToken(serviceAccount);
  } catch (cause) {
    console.error(
      'Failed to obtain Google OAuth token:',
      cause instanceof Error ? cause.message : 'unknown error',
    );
    return json({ error: 'GOOGLE_AUTH_FAILED' }, 502);
  }

  const webAppUrl = Deno.env.get('CHATTY_WEB_APP_URL')?.trim() || undefined;
  let sent = 0;
  let skipped = 0;
  let failed = 0;
  let invalidTokensRemoved = 0;

  for (const delivery of deliveries) {
    const complete = async (status: 'sent' | 'failed' | 'skipped', error?: string) => {
      await chatty.rpc('complete_push_delivery', {
        p_delivery_id: delivery.delivery_id,
        p_status: status,
        p_error: error ?? null,
      });
    };

    try {
      const [{ data: notificationRow }, { data: profileRow }, { data: prefsRow }] =
        await Promise.all([
          chatty
            .from('notifications')
            .select('id, user_id, actor_id, type, group_type, entity_type, entity_id, data')
            .eq('id', delivery.notification_id)
            .maybeSingle(),
          chatty
            .from('profiles')
            .select('deactivated_at, is_suspended')
            .eq('id', delivery.user_id)
            .maybeSingle(),
          chatty
            .from('user_preferences')
            .select('push_notifications')
            .eq('user_id', delivery.user_id)
            .maybeSingle(),
        ]);

      if (!notificationRow) {
        skipped += 1;
        await complete('skipped', 'Notification no longer exists');
        continue;
      }
      if (!profileRow || profileRow.deactivated_at || profileRow.is_suspended) {
        skipped += 1;
        await complete('skipped', 'Recipient account is not active');
        continue;
      }
      if (!prefsRow?.push_notifications) {
        skipped += 1;
        await complete('skipped', 'Push notifications disabled by user');
        continue;
      }

      const notification = notificationRow as unknown as DeliveryNotification & { user_id: string };
      const { data: categoryPref } = await chatty
        .from('notification_preferences')
        .select('enabled')
        .eq('user_id', delivery.user_id)
        .eq('group_type', notification.group_type)
        .maybeSingle();
      if (categoryPref && categoryPref.enabled === false) {
        skipped += 1;
        await complete('skipped', 'Notification category disabled by user');
        continue;
      }

      const { data: tokenRows, error: tokenError } = await chatty
        .from('device_tokens')
        .select('id, token, locale')
        .eq('user_id', delivery.user_id);
      if (tokenError) {
        failed += 1;
        await complete('failed', `Token lookup failed: ${tokenError.message}`);
        continue;
      }
      const tokens = (tokenRows ?? []) as DeviceTokenRow[];
      if (tokens.length === 0) {
        skipped += 1;
        await complete('skipped', 'No registered devices');
        continue;
      }

      let actorName = '';
      if (notification.actor_id) {
        const { data: actorRow } = await chatty
          .from('profiles')
          .select('display_name, username')
          .eq('id', notification.actor_id)
          .maybeSingle();
        actorName =
          (actorRow?.display_name as string | undefined)?.trim() ||
          (actorRow?.username as string | undefined)?.trim() ||
          '';
      }

      const route = buildRoute(notification);
      const data = serializeFcmData(notification, route);
      const channelId = buildAndroidChannel(notification);

      const results = await Promise.all(
        tokens.map(async (deviceToken) => {
          const copy = buildNotificationCopy(notification, deviceToken.locale, actorName);
          try {
            const result = await sendFcmMessage({
              account: serviceAccount,
              accessToken,
              token: deviceToken.token,
              title: copy.title,
              body: copy.body,
              data,
              channelId,
              webAppUrl,
            });
            if (result.invalidToken) {
              await chatty
                .from('device_tokens')
                .delete()
                .eq('id', deviceToken.id)
                .eq('user_id', delivery.user_id);
              invalidTokensRemoved += 1;
            }
            return { result, transient: !result.ok && !result.invalidToken };
          } catch (cause) {
            return {
              result: {
                ok: false,
                status: 0,
                errorMessage: cause instanceof Error ? cause.message : 'network error',
              },
              transient: true,
            };
          }
        }),
      );

      const sentCount = results.filter((entry) => entry.result.ok).length;
      const transientFailures = results.filter((entry) => entry.transient);
      if (sentCount > 0) {
        sent += 1;
        await complete('sent');
      } else if (transientFailures.length > 0) {
        failed += 1;
        const message = transientFailures
          .map((entry) => entry.result.errorMessage ?? entry.result.errorCode ?? 'FCM error')
          .join('; ')
          .slice(0, 900);
        await complete('failed', message);
      } else {
        // Every token was permanently invalid and has been removed.
        skipped += 1;
        await complete('skipped', 'All device tokens were invalid and removed');
      }
    } catch (cause) {
      failed += 1;
      console.error(
        'Push delivery failed:',
        cause instanceof Error ? cause.message : 'unknown error',
      );
      await complete('failed', cause instanceof Error ? cause.message : 'unknown error').catch(
        () => undefined,
      );
    }
  }

  return json({
    configured: true,
    processed: deliveries.length,
    sent,
    skipped,
    failed,
    invalidTokensRemoved,
  });
});
