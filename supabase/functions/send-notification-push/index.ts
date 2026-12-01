// Deno Edge Function: send-notification-push
// Dipicu oleh Supabase Database Webhook saat INSERT ke public.notifications.
// Deploy: supabase functions deploy send-notification-push --project-ref <PROJECT_REF>

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type, x-lapak8-webhook-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const PUSHABLE_ENTITIES = [
  'pengajuan_peminjaman',
  'pengajuan_pengembalian',
  'persetujuan_peminjaman',
  'penolakan_peminjaman',
  'pengambilan_peminjaman',
  'pengembalian_selesai',
  'keterlambatan_peminjaman',
  'pembatalan_pengajuan_admin',
  'pembatalan_pengajuan_user',
];

const CHANNEL_ID = 'lapak8_notifications';
const OAUTH_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
const OAUTH_AUDIENCE = 'https://oauth2.googleapis.com/token';

type JsonRecord = Record<string, unknown>;
type ServiceAccount = {
  client_email: string;
  private_key: string;
  project_id?: string;
};
type CachedAccessToken = { value: string; expiresAt: number };

let cachedAccessToken: CachedAccessToken | null = null;

function respond(body: JsonRecord, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function text(value: unknown): string | null {
  return typeof value === 'string' && value.trim() ? value.trim() : null;
}

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToBytes(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s/g, '');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function createServiceAccountJwt(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const encoder = new TextEncoder();
  const header = base64UrlEncode(
    encoder.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })),
  );
  const payload = base64UrlEncode(
    encoder.encode(
      JSON.stringify({
        iss: account.client_email,
        scope: OAUTH_SCOPE,
        aud: OAUTH_AUDIENCE,
        iat: now,
        exp: now + 3600,
      }),
    ),
  );

  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToBytes(account.private_key.replace(/\\n/g, '\n')),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    encoder.encode(`${header}.${payload}`),
  );
  return `${header}.${payload}.${base64UrlEncode(new Uint8Array(signature))}`;
}

async function getAccessToken(account: ServiceAccount): Promise<string> {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60_000) {
    return cachedAccessToken.value;
  }

  const assertion = await createServiceAccountJwt(account);
  const response = await fetch(OAUTH_AUDIENCE, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }).toString(),
  });

  if (!response.ok) {
    throw new Error(`OAuth token request failed: ${response.status}`);
  }

  const body = (await response.json()) as {
    access_token?: string;
    expires_in?: number;
  };
  if (!body.access_token) throw new Error('OAuth token response has no access_token');

  cachedAccessToken = {
    value: body.access_token,
    expiresAt: Date.now() + (body.expires_in ?? 3600) * 1000,
  };
  return body.access_token;
}

async function sendFcm(
  accessToken: string,
  projectId: string,
  token: string,
  record: JsonRecord,
): Promise<void> {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token,
          notification: {
            title: text(record.judul) ?? 'Notifikasi LAPAK8',
            body: text(record.isi) ?? '',
          },
          data: {
            notification_id: text(record.id) ?? '',
            related_entity: text(record.related_entity) ?? '',
            related_id: text(record.related_id) ?? '',
          },
          android: {
            notification: { channel_id: CHANNEL_ID },
          },
        },
      }),
    },
  );

  if (!response.ok) {
    throw new Error(`FCM send failed: ${response.status} ${await response.text()}`);
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return respond({}, 200);
  if (req.method !== 'POST') return respond({ error: 'Method not allowed' }, 405);

  const expectedSecret = Deno.env.get('PUSH_WEBHOOK_SECRET');
  if (!expectedSecret || req.headers.get('x-lapak8-webhook-secret') !== expectedSecret) {
    return respond({ error: 'Unauthorized' }, 401);
  }

  const serviceAccountJson = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  const projectId = Deno.env.get('FCM_PROJECT_ID');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (
    !serviceAccountJson ||
    !projectId ||
    !supabaseUrl ||
    !serviceRoleKey
  ) {
    console.error(
      'Missing FCM push configuration. Check FCM_SERVICE_ACCOUNT_JSON, FCM_PROJECT_ID, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.',
    );
    return respond({ error: 'Push is not configured' }, 500);
  }

  let payload: JsonRecord;
  try {
    payload = (await req.json()) as JsonRecord;
  } catch {
    return respond({ error: 'Invalid JSON body' }, 400);
  }

  if (
    payload.schema !== 'public' ||
    payload.table !== 'notifications' ||
    payload.type !== 'INSERT'
  ) {
    return respond({ skipped: 'unsupported webhook event' });
  }

  const record = payload.record as JsonRecord | null;
  if (!record || typeof record !== 'object') {
    return respond({ skipped: 'missing record' });
  }

  const relatedEntity = text(record.related_entity);
  const notificationId = text(record.id);
  if (!relatedEntity || !PUSHABLE_ENTITIES.includes(relatedEntity)) {
    console.info('Notification push skipped: entity is not pushable', {
      notification_id: notificationId,
      related_entity: relatedEntity,
    });
    return respond({ skipped: 'notification is not pushable' });
  }

  const userId = text(record.user_id);
  if (!notificationId || !userId) {
    console.info('Notification push skipped: missing recipient data', {
      notification_id: notificationId,
      related_entity: relatedEntity,
    });
    return respond({ skipped: 'missing notification id or user id' });
  }

  let serviceAccount: ServiceAccount;
  try {
    serviceAccount = JSON.parse(serviceAccountJson) as ServiceAccount;
    if (!serviceAccount.client_email || !serviceAccount.private_key) {
      throw new Error('Service account is missing client_email or private_key');
    }
  } catch (error) {
    console.error('Invalid FCM service account JSON:', error);
    return respond({ error: 'Invalid service account configuration' }, 500);
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: tokens, error: tokenError } = await supabase
    .from('fcm_tokens')
    .select('token')
    .eq('user_id', userId)
    .eq('platform', 'android');

  if (tokenError) {
    console.error('Failed to read FCM tokens:', tokenError);
    return respond({ error: 'Failed to read tokens' }, 500);
  }
  if ((tokens ?? []).length === 0) {
    console.info('Notification push skipped: no Android tokens', {
      notification_id: notificationId,
      related_entity: relatedEntity,
    });
    return respond({ sent: 0, skipped: 0, failed: 0 });
  }

  let accessToken: string;
  try {
    accessToken = await getAccessToken(serviceAccount);
  } catch (error) {
    console.error('Failed to get Google access token:', error);
    return respond({ error: 'Failed to authorize FCM' }, 500);
  }

  let sent = 0;
  let skipped = 0;
  let failed = 0;

  for (const row of tokens ?? []) {
    const token = text(row.token);
    if (!token) continue;

    const { error: logError } = await supabase.from('fcm_push_log').insert({
      notification_id: notificationId,
      token,
    });
    if (logError) {
      if (logError.code === '23505') {
        skipped += 1;
        continue;
      }
      console.error('Failed to record push log:', logError);
      failed += 1;
      continue;
    }

    try {
      await sendFcm(accessToken, projectId, token, record);
      sent += 1;
    } catch (error) {
      console.error('Failed to send FCM push:', error);
      const { error: cleanupError } = await supabase
        .from('fcm_push_log')
        .delete()
        .eq('notification_id', notificationId)
        .eq('token', token);
      if (cleanupError) {
        console.error('Failed to clear unsuccessful push log:', cleanupError);
      }
      failed += 1;
    }
  }

  console.info('Notification push processing complete', {
    notification_id: notificationId,
    related_entity: relatedEntity,
    sent,
    skipped,
    failed,
  });
  return respond({ sent, skipped, failed }, failed > 0 ? 503 : 200);
});
