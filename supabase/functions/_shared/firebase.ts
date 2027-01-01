/**
 * Server-side Firebase Cloud Messaging (HTTP v1) helpers.
 *
 * This module is only imported by Supabase Edge Functions. Credentials must
 * come from server-side function secrets and are never sent to clients.
 */

export interface FirebaseServiceAccount {
  readonly project_id: string;
  readonly client_email: string;
  readonly private_key: string;
  readonly token_uri?: string;
}

export interface FcmSendResult {
  readonly ok: boolean;
  readonly status: number;
  readonly errorCode?: string;
  readonly errorMessage?: string;
  readonly invalidToken?: boolean;
}

export interface PushCopy {
  readonly title: string;
  readonly body: string;
}

export interface DeliveryNotification {
  readonly id: string;
  readonly type: string;
  readonly group_type: string;
  readonly entity_type: string | null;
  readonly entity_id: string | null;
  readonly actor_id: string | null;
  readonly data: Record<string, unknown>;
}

const TOKEN_ENDPOINT = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

function decodePemPrivateKey(pem: string): ArrayBuffer {
  const normalized = pem.replace(/\\n/g, '\n');
  const body = normalized
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  if (!body) {
    throw new Error('Firebase private key is empty or malformed.');
  }
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : input;
  let binary = '';
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/**
 * Loads the Firebase service account from server-side secrets.
 * Returns null when no Firebase configuration is present. Throws when the
 * configuration is present but incomplete so misconfiguration is visible.
 */
export function loadServiceAccount(
  env: Record<string, string | undefined>,
): FirebaseServiceAccount | null {
  const rawJson = env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  let account: Partial<FirebaseServiceAccount> | null = null;

  if (rawJson) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawJson);
    } catch {
      throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON is not valid JSON.');
    }
    if (!parsed || typeof parsed !== 'object') {
      throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON must be a JSON object.');
    }
    account = parsed as Partial<FirebaseServiceAccount>;
  } else {
    const projectId = env.FIREBASE_PROJECT_ID?.trim();
    const clientEmail = env.FIREBASE_CLIENT_EMAIL?.trim();
    const privateKey = env.FIREBASE_PRIVATE_KEY?.trim();
    if (!projectId && !clientEmail && !privateKey) {
      return null;
    }
    if (!projectId || !clientEmail || !privateKey) {
      throw new Error(
        'Incomplete Firebase configuration. Set FIREBASE_SERVICE_ACCOUNT_JSON or all of FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL and FIREBASE_PRIVATE_KEY.',
      );
    }
    account = {
      project_id: projectId,
      client_email: clientEmail,
      private_key: privateKey,
      token_uri: env.FIREBASE_TOKEN_URI?.trim() || undefined,
    };
  }

  const projectId = account.project_id?.trim();
  const clientEmail = account.client_email?.trim();
  const privateKey = account.private_key?.trim();
  if (!projectId || !clientEmail || !privateKey) {
    throw new Error('Firebase service account is missing project_id, client_email or private_key.');
  }

  return {
    project_id: projectId,
    client_email: clientEmail,
    private_key: privateKey,
    token_uri: account.token_uri?.trim() || TOKEN_ENDPOINT,
  };
}

export async function createGoogleAuthJwt(
  account: FirebaseServiceAccount,
  nowSeconds = Math.floor(Date.now() / 1000),
): Promise<string> {
  const header = base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = base64UrlEncode(
    JSON.stringify({
      iss: account.client_email,
      scope: FCM_SCOPE,
      aud: account.token_uri || TOKEN_ENDPOINT,
      iat: nowSeconds,
      exp: nowSeconds + 3600,
    }),
  );
  const unsigned = `${header}.${claims}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    decodePemPrivateKey(account.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${base64UrlEncode(new Uint8Array(signature))}`;
}

let cachedAccessToken: { token: string; expiresAt: number; accountKey: string } | null = null;

export async function getGoogleAccessToken(
  account: FirebaseServiceAccount,
  fetchImpl: typeof fetch = fetch,
): Promise<string> {
  const accountKey = `${account.client_email}:${account.project_id}`;
  const now = Date.now();
  if (
    cachedAccessToken &&
    cachedAccessToken.accountKey === accountKey &&
    cachedAccessToken.expiresAt - 60_000 > now
  ) {
    return cachedAccessToken.token;
  }

  const assertion = await createGoogleAuthJwt(account);
  const response = await fetchImpl(account.token_uri || TOKEN_ENDPOINT, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  const payload = (await response.json().catch(() => ({}))) as {
    access_token?: string;
    expires_in?: number;
    error?: string;
    error_description?: string;
  };
  if (!response.ok || !payload.access_token) {
    throw new Error(
      `Google OAuth token request failed (${response.status}): ${payload.error ?? 'unknown_error'}`,
    );
  }

  const expiresIn = typeof payload.expires_in === 'number' ? payload.expires_in : 3600;
  cachedAccessToken = {
    token: payload.access_token,
    expiresAt: now + expiresIn * 1000,
    accountKey,
  };
  return payload.access_token;
}

export function buildRoute(notification: DeliveryNotification): string {
  const data = notification.data ?? {};
  const entityId = notification.entity_id ?? null;
  const dataString = (key: string): string | null => {
    const value = data[key];
    return typeof value === 'string' && value.length > 0 ? value : null;
  };

  if (notification.type === 'message') {
    const conversationId = dataString('conversation_id') ?? entityId;
    return conversationId ? `messages/${conversationId}` : 'notifications';
  }

  if (['like', 'comment', 'reply', 'mention', 'repost', 'quote'].includes(notification.type)) {
    const postId = dataString('post_id') ?? (notification.entity_type === 'post' ? entityId : null);
    return postId ? `post/${postId}` : 'notifications';
  }

  if (['follow', 'follow_request', 'follow_accepted'].includes(notification.type)) {
    const userId = dataString('user_id') ?? notification.actor_id;
    return userId ? `u/${userId}` : 'notifications';
  }

  if (notification.type.startsWith('community')) {
    const communityId =
      dataString('community_id') ??
      (notification.entity_type === 'community' ? entityId : null);
    return communityId ? `c/${communityId}` : 'notifications';
  }

  return 'notifications';
}

export function buildAndroidChannel(notification: DeliveryNotification): string {
  if (notification.group_type === 'messages') {
    return 'chatty_messages';
  }
  if (notification.type === 'system' || notification.type === 'moderation' || notification.group_type === 'system') {
    return 'chatty_security';
  }
  return 'chatty_social';
}

export function normalizeLocale(locale: string | null | undefined): 'ar' | 'fr' | 'ru' | 'en' {
  const code = (locale ?? '').trim().toLowerCase().split(/[-_]/)[0];
  if (code === 'ar' || code === 'fr' || code === 'ru') {
    return code;
  }
  return 'en';
}

type CopyTemplate = (actor: string, data: Record<string, unknown>) => PushCopy;

const COPY: Record<string, Record<'ar' | 'fr' | 'ru' | 'en', CopyTemplate>> = {
  message: {
    en: (actor, data) => ({
      title: actor || 'New message',
      body: typeof data.preview === 'string' && data.preview ? data.preview : 'You have a new message',
    }),
    fr: (actor, data) => ({
      title: actor || 'Nouveau message',
      body: typeof data.preview === 'string' && data.preview ? data.preview : 'Vous avez un nouveau message',
    }),
    ar: (actor, data) => ({
      title: actor || 'رسالة جديدة',
      body: typeof data.preview === 'string' && data.preview ? data.preview : 'لديك رسالة جديدة',
    }),
    ru: (actor, data) => ({
      title: actor || 'Новое сообщение',
      body: typeof data.preview === 'string' && data.preview ? data.preview : 'У вас новое сообщение',
    }),
  },
  follow: {
    en: (actor) => ({ title: 'New follower', body: `${actor || 'Someone'} started following you` }),
    fr: (actor) => ({ title: 'Nouvel abonné', body: `${actor || 'Quelqu’un'} a commencé à vous suivre` }),
    ar: (actor) => ({ title: 'متابع جديد', body: `${actor || 'شخص ما'} بدأ بمتابعتك` }),
    ru: (actor) => ({ title: 'Новый подписчик', body: `${actor || 'Кто-то'} подписался на вас` }),
  },
  follow_request: {
    en: (actor) => ({ title: 'Follow request', body: `${actor || 'Someone'} requested to follow you` }),
    fr: (actor) => ({ title: 'Demande de suivi', body: `${actor || 'Quelqu’un'} souhaite vous suivre` }),
    ar: (actor) => ({ title: 'طلب متابعة', body: `${actor || 'شخص ما'} طلب متابعتك` }),
    ru: (actor) => ({ title: 'Запрос на подписку', body: `${actor || 'Кто-то'} хочет подписаться на вас` }),
  },
  follow_accepted: {
    en: (actor) => ({ title: 'Request accepted', body: `${actor || 'Someone'} accepted your follow request` }),
    fr: (actor) => ({ title: 'Demande acceptée', body: `${actor || 'Quelqu’un'} a accepté votre demande` }),
    ar: (actor) => ({ title: 'تم قبول الطلب', body: `${actor || 'شخص ما'} قبل طلب المتابعة` }),
    ru: (actor) => ({ title: 'Запрос принят', body: `${actor || 'Кто-то'} принял ваш запрос` }),
  },
  like: {
    en: (actor) => ({ title: 'New like', body: `${actor || 'Someone'} liked your post` }),
    fr: (actor) => ({ title: 'Nouveau j’aime', body: `${actor || 'Quelqu’un'} a aimé votre publication` }),
    ar: (actor) => ({ title: 'إعجاب جديد', body: `${actor || 'شخص ما'} أعجب بمنشورك` }),
    ru: (actor) => ({ title: 'Новый лайк', body: `${actor || 'Кто-то'} поставил лайк вашему посту` }),
  },
  comment: {
    en: (actor) => ({ title: 'New comment', body: `${actor || 'Someone'} commented on your post` }),
    fr: (actor) => ({ title: 'Nouveau commentaire', body: `${actor || 'Quelqu’un'} a commenté votre publication` }),
    ar: (actor) => ({ title: 'تعليق جديد', body: `${actor || 'شخص ما'} علّق على منشورك` }),
    ru: (actor) => ({ title: 'Новый комментарий', body: `${actor || 'Кто-то'} прокомментировал ваш пост` }),
  },
  reply: {
    en: (actor) => ({ title: 'New reply', body: `${actor || 'Someone'} replied to your comment` }),
    fr: (actor) => ({ title: 'Nouvelle réponse', body: `${actor || 'Quelqu’un'} a répondu à votre commentaire` }),
    ar: (actor) => ({ title: 'رد جديد', body: `${actor || 'شخص ما'} رد على تعليقك` }),
    ru: (actor) => ({ title: 'Новый ответ', body: `${actor || 'Кто-то'} ответил на ваш комментарий` }),
  },
  mention: {
    en: (actor) => ({ title: 'You were mentioned', body: `${actor || 'Someone'} mentioned you` }),
    fr: (actor) => ({ title: 'Vous avez été mentionné', body: `${actor || 'Quelqu’un'} vous a mentionné` }),
    ar: (actor) => ({ title: 'تمت الإشارة إليك', body: `${actor || 'شخص ما'} أشار إليك` }),
    ru: (actor) => ({ title: 'Вас упомянули', body: `${actor || 'Кто-то'} упомянул вас` }),
  },
  repost: {
    en: (actor) => ({ title: 'New repost', body: `${actor || 'Someone'} reposted your post` }),
    fr: (actor) => ({ title: 'Nouveau repost', body: `${actor || 'Quelqu’un'} a reposté votre publication` }),
    ar: (actor) => ({ title: 'إعادة نشر جديدة', body: `${actor || 'شخص ما'} أعاد نشر منشورك` }),
    ru: (actor) => ({ title: 'Новый репост', body: `${actor || 'Кто-то'} сделал репост вашего поста` }),
  },
  quote: {
    en: (actor) => ({ title: 'New quote', body: `${actor || 'Someone'} quoted your post` }),
    fr: (actor) => ({ title: 'Nouvelle citation', body: `${actor || 'Quelqu’un'} a cité votre publication` }),
    ar: (actor) => ({ title: 'اقتباس جديد', body: `${actor || 'شخص ما'} اقتبس منشورك` }),
    ru: (actor) => ({ title: 'Новая цитата', body: `${actor || 'Кто-то'} процитировал ваш пост` }),
  },
  community_invitation: {
    en: (_actor, data) => ({ title: 'Group invitation', body: `You were invited to ${String(data.community_name ?? 'a group')}` }),
    fr: (_actor, data) => ({ title: 'Invitation de groupe', body: `Vous avez été invité à ${String(data.community_name ?? 'un groupe')}` }),
    ar: (_actor, data) => ({ title: 'دعوة إلى مجموعة', body: `تمت دعوتك إلى ${String(data.community_name ?? 'مجموعة')}` }),
    ru: (_actor, data) => ({ title: 'Приглашение в группу', body: `Вас пригласили в ${String(data.community_name ?? 'группу')}` }),
  },
  community_join_request: {
    en: (actor, data) => ({ title: 'Join request', body: `${actor || 'Someone'} requested to join ${String(data.community_name ?? 'your group')}` }),
    fr: (actor, data) => ({ title: 'Demande d’adhésion', body: `${actor || 'Quelqu’un'} souhaite rejoindre ${String(data.community_name ?? 'votre groupe')}` }),
    ar: (actor, data) => ({ title: 'طلب انضمام', body: `${actor || 'شخص ما'} طلب الانضمام إلى ${String(data.community_name ?? 'مجموعتك')}` }),
    ru: (actor, data) => ({ title: 'Запрос на вступление', body: `${actor || 'Кто-то'} хочет вступить в ${String(data.community_name ?? 'вашу группу')}` }),
  },
  community_approved: {
    en: (_actor, data) => ({ title: 'Request approved', body: `You joined ${String(data.community_name ?? 'the group')}` }),
    fr: (_actor, data) => ({ title: 'Demande approuvée', body: `Vous avez rejoint ${String(data.community_name ?? 'le groupe')}` }),
    ar: (_actor, data) => ({ title: 'تمت الموافقة', body: `انضممت إلى ${String(data.community_name ?? 'المجموعة')}` }),
    ru: (_actor, data) => ({ title: 'Запрос одобрен', body: `Вы вступили в ${String(data.community_name ?? 'группу')}` }),
  },
  community_role: {
    en: (_actor, data) => ({ title: 'Group role updated', body: `Your role changed in ${String(data.community_name ?? 'a group')}` }),
    fr: (_actor, data) => ({ title: 'Rôle de groupe mis à jour', body: `Votre rôle a changé dans ${String(data.community_name ?? 'un groupe')}` }),
    ar: (_actor, data) => ({ title: 'تم تحديث الدور', body: `تغيّر دورك في ${String(data.community_name ?? 'مجموعة')}` }),
    ru: (_actor, data) => ({ title: 'Роль обновлена', body: `Ваша роль изменена в ${String(data.community_name ?? 'группе')}` }),
  },
  system: {
    en: () => ({ title: 'Chatty', body: 'You have a new notification' }),
    fr: () => ({ title: 'Chatty', body: 'Vous avez une nouvelle notification' }),
    ar: () => ({ title: 'Chatty', body: 'لديك إشعار جديد' }),
    ru: () => ({ title: 'Chatty', body: 'У вас новое уведомление' }),
  },
  moderation: {
    en: () => ({ title: 'Chatty moderation', body: 'You have a moderation update' }),
    fr: () => ({ title: 'Modération Chatty', body: 'Vous avez une mise à jour de modération' }),
    ar: () => ({ title: 'إشراف Chatty', body: 'لديك تحديث من فريق الإشراف' }),
    ru: () => ({ title: 'Модерация Chatty', body: 'У вас обновление модерации' }),
  },
};

export function buildNotificationCopy(
  notification: DeliveryNotification,
  locale: string | null | undefined,
  actorName: string,
): PushCopy {
  const language = normalizeLocale(locale);
  const templates = COPY[notification.type] ?? COPY.system;
  return templates[language](actorName, notification.data ?? {});
}

export function serializeFcmData(
  notification: DeliveryNotification,
  route: string,
): Record<string, string> {
  const data: Record<string, string> = {
    notification_id: notification.id,
    type: notification.type,
    group_type: notification.group_type,
    route,
  };
  if (notification.entity_type) {
    data.entity_type = notification.entity_type;
  }
  if (notification.entity_id) {
    data.entity_id = notification.entity_id;
  }
  if (notification.actor_id) {
    data.actor_id = notification.actor_id;
  }
  for (const key of ['post_id', 'comment_id', 'conversation_id', 'community_id']) {
    const value = notification.data?.[key];
    if (typeof value === 'string' && value.length > 0) {
      data[key] = value;
    }
  }
  return data;
}

export async function sendFcmMessage(options: {
  readonly account: FirebaseServiceAccount;
  readonly accessToken: string;
  readonly token: string;
  readonly title: string;
  readonly body: string;
  readonly data: Record<string, string>;
  readonly channelId: string;
  readonly webAppUrl?: string;
  readonly fetchImpl?: typeof fetch;
}): Promise<FcmSendResult> {
  const fetchImpl = options.fetchImpl ?? fetch;
  const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(
    options.account.project_id,
  )}/messages:send`;

  const message: Record<string, unknown> = {
    token: options.token,
    notification: { title: options.title, body: options.body },
    data: options.data,
    android: {
      priority: 'HIGH',
      notification: {
        channel_id: options.channelId,
        sound: 'default',
        click_action: 'CHATTY_PUSH_CLICK',
      },
    },
    webpush: {
      headers: { Urgency: options.channelId === 'chatty_messages' ? 'high' : 'normal' },
      notification: {
        title: options.title,
        body: options.body,
        icon: '/brand/chatty-web-icon.png',
        badge: '/brand/chatty-web-icon.png',
        tag: options.data.notification_id,
        renotify: false,
      },
    },
  };

  if (options.webAppUrl) {
    const route = options.data.route.replace(/^\/+/, '');
    (message.webpush as { fcm_options?: { link?: string } }).fcm_options = {
      link: `${options.webAppUrl.replace(/\/+$/, '')}/#/${route}`,
    };
  }

  const response = await fetchImpl(endpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${options.accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ message }),
  });

  if (response.ok) {
    return { ok: true, status: response.status };
  }

  const payload = (await response.json().catch(() => ({}))) as {
    error?: {
      status?: string;
      message?: string;
      details?: Array<{ errorCode?: string; fieldViolations?: Array<{ description?: string }> }>;
    };
  };
  const errorCode =
    payload.error?.details?.find((detail) => detail.errorCode)?.errorCode ??
    payload.error?.status ??
    'UNKNOWN';
  const errorMessage = payload.error?.message ?? `FCM request failed with ${response.status}`;
  // Only treat responses that specifically identify a dead registration token as
  // invalid. A generic INVALID_ARGUMENT can indicate a payload bug and must not
  // delete healthy device tokens.
  const invalidToken =
    response.status === 404 ||
    errorCode === 'UNREGISTERED' ||
    /not a valid FCM registration token|registration token is not a valid|Requested entity was not found/i.test(
      errorMessage,
    );

  return {
    ok: false,
    status: response.status,
    errorCode,
    errorMessage,
    invalidToken,
  };
}
