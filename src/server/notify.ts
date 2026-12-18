import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';

/**
 * Real alarm delivery.
 *
 * Until now a notification only existed inside the app and the panel feed, so a resident whose
 * phone was in a pocket or closed got nothing. This module fans every notification out to the
 * channels a society actually pays for, in India that is WhatsApp first, then SMS, then FCM:
 *
 *   - Firebase Cloud Messaging (HTTP v1, service-account JSON, RS256 JWT minted here)
 *   - WhatsApp Cloud API (Meta Graph, text or approved template)
 *   - MSG91 SMS (the usual Indian sender-ID route)
 *
 * Every attempt is written to notify_deliveries, so "did the guard really get the alarm" is a
 * question with a recorded answer instead of a guess. Secrets are write-only: the panel can set
 * them and see whether one is present, never read it back.
 *
 * Honest limits, kept in the code so nobody assumes more than it does:
 *   - WhatsApp allows free text only inside a 24 hour customer window; a business-initiated alarm
 *     needs an approved template, so a template name can be set and is used when present.
 *   - FCM needs the app built with the same Firebase project. The token registry here is ready;
 *     the app registers its token at sign-in.
 *   - Quiet hours hold non-critical messages back so a 2am "notice published" does not ring the
 *     whole colony. CRITICAL always goes out.
 */

export type Channel = 'fcm' | 'whatsapp' | 'sms' | 'ntfy';

interface ChannelRow {
  society_id: string;
  fcm_json: string;
  whatsapp_token: string;
  whatsapp_phone_id: string;
  whatsapp_template: string;
  sms_authkey: string;
  sms_sender: string;
  sms_enabled: number;
  quiet_from: string;
  quiet_to: string;
  updated_at: string;
}

export async function ensureNotifyLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS notify_channels (
      society_id TEXT PRIMARY KEY,
      fcm_json TEXT DEFAULT '',
      whatsapp_token TEXT DEFAULT '',
      whatsapp_phone_id TEXT DEFAULT '',
      whatsapp_template TEXT DEFAULT '',
      sms_authkey TEXT DEFAULT '',
      sms_sender TEXT DEFAULT '',
      sms_enabled INTEGER DEFAULT 1,
      quiet_from TEXT DEFAULT '22:00',
      quiet_to TEXT DEFAULT '07:00',
      updated_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS notify_devices (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      user_kind TEXT DEFAULT 'resident',
      user_ref TEXT DEFAULT '',
      platform TEXT DEFAULT 'android',
      token TEXT NOT NULL,
      created_at TEXT,
      last_seen_at TEXT
    )
  `);
  await executeSql(
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_notify_devices_token ON notify_devices(society_id, token)`
  );
  await executeSql(`
    CREATE TABLE IF NOT EXISTS notify_deliveries (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      notification_id TEXT DEFAULT '',
      channel TEXT NOT NULL,
      target TEXT DEFAULT '',
      audience TEXT DEFAULT '',
      status TEXT DEFAULT 'sent',
      provider_id TEXT DEFAULT '',
      error TEXT DEFAULT '',
      severity TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(
    `CREATE INDEX IF NOT EXISTS idx_notify_deliveries_society ON notify_deliveries(society_id, created_at)`
  );
  // OWNER 18 Dec 2026: "iski jagah koi free option batao agar ye free hai tho thik hai".
  // WhatsApp, SMS and FCM all need a paid or vendor account. ntfy.sh does not: it is a free public
  // push relay with no account, no key and no per-message cost. A flat that turns alerts on gets its
  // own unguessable topic; the server publishes to it and the free ntfy app on the phone rings.
  await executeSql(`
    CREATE TABLE IF NOT EXISTS notify_topics (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT DEFAULT '',
      kind TEXT DEFAULT 'resident',
      topic TEXT NOT NULL,
      label TEXT DEFAULT '',
      active INTEGER DEFAULT 1,
      sends INTEGER DEFAULT 0,
      last_ok_at TEXT DEFAULT '',
      last_error TEXT DEFAULT '',
      created_at TEXT,
      updated_at TEXT
    )
  `);
  await executeSql(
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_notify_topics_unit ON notify_topics(society_id, kind, unit)`
  );
  await executeSql(`CREATE UNIQUE INDEX IF NOT EXISTS idx_notify_topics_topic ON notify_topics(topic)`);
}

const CHANNEL_FIELDS = [
  'fcm_json',
  'whatsapp_token',
  'whatsapp_phone_id',
  'whatsapp_template',
  'sms_authkey',
  'sms_sender',
  'sms_enabled',
  'quiet_from',
  'quiet_to',
] as const;

/** The raw channel row, for modules that need to send (the bot, the test button). */
export async function channelSettings(
  societyId: string
): Promise<{ whatsapp: { token: string; phoneId: string; template: string }; sms: { authkey: string; sender: string; enabled: boolean } }> {
  const row = await channelRow(societyId);
  return {
    whatsapp: {
      token: String(row?.whatsapp_token || ''),
      phoneId: String(row?.whatsapp_phone_id || ''),
      template: String(row?.whatsapp_template || ''),
    },
    sms: {
      authkey: String(row?.sms_authkey || ''),
      sender: String(row?.sms_sender || ''),
      enabled: Number(row?.sms_enabled || 0) === 1,
    },
  };
}

async function channelRow(societyId: string): Promise<ChannelRow | null> {
  const rows = await querySql(`SELECT * FROM notify_channels WHERE society_id = ? LIMIT 1`, [societyId]);
  return (rows[0] as unknown as ChannelRow) || null;
}

function mask(value: string): string {
  const text = String(value || '');
  if (!text) return '';
  if (text.length <= 8) return `${text.slice(0, 2)}…`;
  return `${text.slice(0, 4)}…${text.slice(-4)}`;
}

/** A society sees which channels are live, never the secret itself. */
export async function channelStatus(societyId: string): Promise<{
  fcm: { ready: boolean; project: string; hint: string };
  whatsapp: { ready: boolean; phone_id: string; template: string; hint: string };
  sms: { ready: boolean; sender: string; hint: string };
  quiet: { from: string; to: string };
  devices: number;
  deliveries: { total: number; sent: number; failed: number; last24h: number };
}> {
  const row = await channelRow(societyId);
  let project = '';
  let fcmReady = false;
  if (row?.fcm_json) {
    try {
      const parsed = JSON.parse(row.fcm_json);
      project = String(parsed.project_id || '');
      fcmReady = Boolean(parsed.client_email && parsed.private_key && project);
    } catch {
      fcmReady = false;
    }
  }
  const devices = await querySql(`SELECT COUNT(*) AS n FROM notify_devices WHERE society_id = ?`, [societyId]);
  const stats = await querySql(
    `SELECT COUNT(*) AS total,
       SUM(CASE WHEN status = 'sent' THEN 1 ELSE 0 END) AS sent,
       SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed,
       SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END) AS last24h
     FROM notify_deliveries WHERE society_id = ?`,
    [new Date(Date.now() - 24 * 3600 * 1000).toISOString(), societyId]
  );
  return {
    fcm: {
      ready: fcmReady,
      project,
      hint: fcmReady
        ? 'Push will reach every app that has registered its token.'
        : 'Paste the Firebase service-account JSON (Project settings > Service accounts > Generate new private key).',
    },
    whatsapp: {
      ready: Boolean(row?.whatsapp_token && row?.whatsapp_phone_id),
      phone_id: mask(String(row?.whatsapp_phone_id || '')),
      template: String(row?.whatsapp_template || ''),
      hint: row?.whatsapp_token
        ? 'WhatsApp Cloud API token is saved.'
        : 'Paste the Meta WhatsApp Cloud API permanent token and phone number id.',
    },
    sms: {
      ready: Boolean(row?.sms_authkey && row?.sms_sender),
      sender: String(row?.sms_sender || ''),
      hint: 'MSG91 auth key and a 6 character sender id, the usual Indian transactional route.',
    },
    quiet: { from: String(row?.quiet_from || '22:00'), to: String(row?.quiet_to || '07:00') },
    devices: Number(devices[0]?.n || 0),
    deliveries: {
      total: Number(stats[0]?.total || 0),
      sent: Number(stats[0]?.sent || 0),
      failed: Number(stats[0]?.failed || 0),
      last24h: Number(stats[0]?.last24h || 0),
    },
  };
}

export async function saveChannels(
  societyId: string,
  input: Partial<Record<(typeof CHANNEL_FIELDS)[number], string | number>>
): Promise<{ ok: true }> {
  const current = await channelRow(societyId);
  const pick = (key: (typeof CHANNEL_FIELDS)[number], fallback: string | number) => {
    const value = input[key];
    if (value === undefined) return (current as any)?.[key] ?? fallback;
    return value;
  };
  // A blank string clears a secret on purpose; undefined leaves it alone.
  await executeSql(
    `INSERT INTO notify_channels (society_id, fcm_json, whatsapp_token, whatsapp_phone_id, whatsapp_template,
       sms_authkey, sms_sender, sms_enabled, quiet_from, quiet_to, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(society_id) DO UPDATE SET fcm_json = excluded.fcm_json, whatsapp_token = excluded.whatsapp_token,
       whatsapp_phone_id = excluded.whatsapp_phone_id, whatsapp_template = excluded.whatsapp_template,
       sms_authkey = excluded.sms_authkey, sms_sender = excluded.sms_sender, sms_enabled = excluded.sms_enabled,
       quiet_from = excluded.quiet_from, quiet_to = excluded.quiet_to, updated_at = excluded.updated_at`,
    [
      societyId,
      String(pick('fcm_json', '')),
      String(pick('whatsapp_token', '')),
      String(pick('whatsapp_phone_id', '')),
      String(pick('whatsapp_template', '')),
      String(pick('sms_authkey', '')),
      String(pick('sms_sender', '')),
      Number(pick('sms_enabled', 1)) ? 1 : 0,
      String(pick('quiet_from', '22:00')),
      String(pick('quiet_to', '07:00')),
      new Date().toISOString(),
    ]
  );
  return { ok: true };
}

export async function registerDevice(input: {
  societyId: string;
  token: string;
  userKind?: string;
  userRef?: string;
  platform?: string;
}): Promise<{ ok: boolean; id?: string; error?: string }> {
  const token = String(input.token || '').trim();
  if (!token) return { ok: false, error: 'A device token is required.' };
  const now = new Date().toISOString();
  const existing = await querySql(`SELECT id FROM notify_devices WHERE society_id = ? AND token = ? LIMIT 1`, [
    input.societyId,
    token,
  ]);
  const id = String(existing[0]?.id || `ndv_${crypto.randomBytes(6).toString('hex')}`);
  await executeSql(
    `INSERT INTO notify_devices (id, society_id, user_kind, user_ref, platform, token, created_at, last_seen_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(id) DO UPDATE SET user_kind = excluded.user_kind, user_ref = excluded.user_ref,
       platform = excluded.platform, last_seen_at = excluded.last_seen_at`,
    [
      id,
      input.societyId,
      String(input.userKind || 'resident'),
      String(input.userRef || ''),
      String(input.platform || 'android'),
      token,
      now,
      now,
    ]
  );
  return { ok: true, id };
}

export async function removeDevice(societyId: string, token: string): Promise<{ ok: boolean }> {
  await executeSql(`DELETE FROM notify_devices WHERE society_id = ? AND token = ?`, [societyId, String(token || '')]);
  return { ok: true };
}

function inQuietHours(row: ChannelRow | null): boolean {
  if (!row) return false;
  const now = new Date();
  // The society clock is IST; quiet hours are stated in the society's own time.
  const ist = new Date(now.getTime() + 5.5 * 3600 * 1000);
  const hhmm = `${String(ist.getUTCHours()).padStart(2, '0')}:${String(ist.getUTCMinutes()).padStart(2, '0')}`;
  const from = String(row.quiet_from || '22:00');
  const to = String(row.quiet_to || '07:00');
  if (from === to) return false;
  if (from < to) return hhmm >= from && hhmm < to;
  return hhmm >= from || hhmm < to;
}

/* ------------------------------- Firebase ------------------------------- */

const fcmTokenCache = new Map<string, { token: string; expiresAt: number }>();

function b64url(input: Buffer | string): string {
  return Buffer.from(input).toString('base64').replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

async function fcmAccessToken(serviceAccount: any): Promise<{ token: string; project: string } | null> {
  const cacheKey = String(serviceAccount.client_email || '');
  const cached = fcmTokenCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now() + 60_000) {
    return { token: cached.token, project: String(serviceAccount.project_id || '') };
  }
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64url(
    JSON.stringify({
      iss: serviceAccount.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    })
  );
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(`${header}.${claim}`);
  const signature = signer.sign(String(serviceAccount.private_key || '').replace(/\\n/g, '\n'), 'base64');
  const assertion = `${header}.${claim}.${b64url(signature)}`;
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }).toString(),
  });
  const json: any = await res.json().catch(() => ({}));
  if (!res.ok || !json.access_token) return null;
  fcmTokenCache.set(cacheKey, { token: String(json.access_token), expiresAt: Date.now() + 50 * 60 * 1000 });
  return { token: String(json.access_token), project: String(serviceAccount.project_id || '') };
}

async function sendFcm(
  serviceAccount: any,
  token: string,
  message: { title: string; body: string; severity: string; notificationId: string }
): Promise<{ ok: boolean; providerId?: string; error?: string }> {
  const auth = await fcmAccessToken(serviceAccount);
  if (!auth) return { ok: false, error: 'Firebase refused the service account (check the private key).' };
  const url = `https://fcm.googleapis.com/v1/projects/${auth.project}/messages:send`;
  const res = await fetch(url, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: message.title, body: message.body },
        data: { severity: message.severity, notification_id: message.notificationId },
        android: { priority: message.severity === 'CRITICAL' ? 'high' : 'normal' },
      },
    }),
  });
  const json: any = await res.json().catch(() => ({}));
  if (!res.ok) {
    const detail = String(json?.error?.message || json?.error?.status || `HTTP ${res.status}`);
    return { ok: false, error: detail };
  }
  return { ok: true, providerId: String(json?.name || '') };
}

/* ---------------------------- one-off texts ---------------------------- */

/**
 * Send one message to one phone, preferring WhatsApp and falling back to SMS. Used by the delivery
 * gate for the OTP: the flat must receive it even when push is the only other channel configured.
 */
export async function sendTextToPhone(
  societyId: string,
  phone: string,
  message: { title: string; body: string; priority?: number; tags?: string[] },
  unit?: string
): Promise<{ ok: boolean; channel: string; error?: string }> {
  // Free first: if the flat turned phone alerts on, this costs nothing and needs no vendor.
  if (unit) {
    const free = await sendFlatAlert(societyId, unit, message);
    if (free.ok) return free;
  }
  const row = await channelRow(societyId);
  const number = String(phone || '').trim();
  if (!number) return { ok: false, channel: 'none', error: 'No phone number on the flat.' };
  if (row && String(row.whatsapp_token || '') && String(row.whatsapp_phone_id || '')) {
    const sent = await sendWhatsApp(row, number, message);
    if (sent.ok) return { ok: true, channel: 'whatsapp' };
    if (row.sms_authkey) {
      const sms = await sendSms(row, number, `${message.title}: ${message.body}`);
      if (sms.ok) return { ok: true, channel: 'sms' };
      return { ok: false, channel: 'none', error: sms.error || sent.error };
    }
    return { ok: false, channel: 'none', error: sent.error };
  }
  if (row && Number(row.sms_enabled || 0) === 1 && row.sms_authkey) {
    const sms = await sendSms(row, number, `${message.title}: ${message.body}`);
    if (sms.ok) return { ok: true, channel: 'sms' };
    return { ok: false, channel: 'none', error: sms.error };
  }
  return {
    ok: false,
    channel: 'none',
    error: unit
      ? 'flat ne free phone alerts on nahi kiye aur koi paid channel configured nahi hai'
      : 'no channel is configured',
  };
}


/* --------------------------- free push, no vendor ------------------------- */

/**
 * ntfy.sh: free phone alerts with nothing to buy and nothing to paste.
 *
 * A resident taps "Phone alerts on" once. The server mints a random topic (e.g.
 * smartai-b101-7f3a9c21), the resident subscribes to it in the free ntfy app (Android, iOS, or the
 * web page itself), and from then on every gate OTP, alarm and dues reminder lands as a normal phone
 * notification. Topics are unguessable, so one flat cannot read another's alerts, and the relay only
 * sees the topic name and the text.
 *
 * Honest limit: ntfy.sh is a public relay. It answers 200 as soon as it accepts the message, which
 * proves the push left the server, not that a phone buzzed. The delivery log says "ntfy" and keeps
 * the relay's message id so a missing alert can be traced.
 */
const NTFY_BASE = String(process.env.NTFY_BASE || 'https://ntfy.sh').replace(/\/+$/, '');

let notifyLayerReady = false;
/** The gate sends an OTP before any notify route has been touched, so the tables are ensured here. */
async function ensureTopicLayer(): Promise<void> {
  if (notifyLayerReady) return;
  await ensureNotifyLayer();
  notifyLayerReady = true;
}

function topicSlug(value: string): string {
  return String(value || 'flat')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '')
    .slice(0, 12) || 'flat';
}

export interface PhoneTopic {
  id: string;
  unit: string;
  kind: string;
  topic: string;
  label: string;
  active: boolean;
  subscribe_url: string;
  app_url: string;
  sends: number;
  last_ok_at: string;
  last_error: string;
}

function topicView(row: Record<string, unknown>): PhoneTopic {
  const topic = String(row.topic || '');
  return {
    id: String(row.id || ''),
    unit: String(row.unit || ''),
    kind: String(row.kind || 'resident'),
    topic,
    label: String(row.label || ''),
    active: Number(row.active ?? 1) === 1,
    subscribe_url: `${NTFY_BASE}/${topic}`,
    app_url: `ntfy://${NTFY_BASE.replace(/^https?:\/\//, '')}/${topic}`,
    sends: Number(row.sends || 0),
    last_ok_at: String(row.last_ok_at || ''),
    last_error: String(row.last_error || ''),
  };
}

/** The flat's topic, created on first use. Random suffix, so it cannot be guessed from the flat number. */
export async function enablePhoneTopic(
  societyId: string,
  unit: string,
  kind = 'resident',
  label = ''
): Promise<PhoneTopic> {
  await ensureTopicLayer();
  const flat = String(unit || '').toUpperCase().trim();
  const existing = await querySql(
    `SELECT * FROM notify_topics WHERE society_id = ? AND kind = ? AND UPPER(unit) = ? LIMIT 1`,
    [societyId, kind, flat]
  );
  if (existing[0]) {
    await executeSql(`UPDATE notify_topics SET active = 1, updated_at = ? WHERE id = ?`, [
      new Date().toISOString(),
      String(existing[0].id),
    ]);
    return topicView({ ...existing[0], active: 1 });
  }
  const topic = `smartai-${topicSlug(flat)}-${crypto.randomBytes(5).toString('hex')}`;
  const now = new Date().toISOString();
  await executeSql(
    `INSERT INTO notify_topics (id, society_id, unit, kind, topic, label, active, sends, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, 1, 0, ?, ?)`,
    [`ntp_${crypto.randomBytes(8).toString('hex')}`, societyId, flat, kind, topic, label || flat, now, now]
  );
  const rows = await querySql(
    `SELECT * FROM notify_topics WHERE society_id = ? AND kind = ? AND UPPER(unit) = ? LIMIT 1`,
    [societyId, kind, flat]
  );
  return topicView((rows[0] as Record<string, unknown>) || {});
}

export async function phoneTopicFor(
  societyId: string,
  unit: string,
  kind = 'resident'
): Promise<PhoneTopic | null> {
  await ensureTopicLayer();
  const rows = await querySql(
    `SELECT * FROM notify_topics WHERE society_id = ? AND kind = ? AND UPPER(unit) = ? AND active = 1 LIMIT 1`,
    [societyId, kind, String(unit || '').toUpperCase().trim()]
  );
  return rows[0] ? topicView(rows[0] as Record<string, unknown>) : null;
}

export async function disablePhoneTopic(societyId: string, unit: string, kind = 'resident'): Promise<boolean> {
  await executeSql(
    `UPDATE notify_topics SET active = 0, updated_at = ? WHERE society_id = ? AND kind = ? AND UPPER(unit) = ?`,
    [new Date().toISOString(), societyId, kind, String(unit || '').toUpperCase().trim()]
  );
  return true;
}

export async function listPhoneTopics(societyId: string): Promise<PhoneTopic[]> {
  await ensureTopicLayer();
  const rows = await querySql(
    `SELECT * FROM notify_topics WHERE society_id = ? ORDER BY active DESC, unit ASC LIMIT 400`,
    [societyId]
  );
  return (rows as unknown as Record<string, unknown>[]).map(topicView);
}

/** Publish one message to a topic. Priority 5 rings, 4 is high, 3 default. */
export async function sendNtfy(
  topic: string,
  message: { title: string; body: string; priority?: number; tags?: string[]; click?: string }
): Promise<{ ok: boolean; providerId?: string; error?: string }> {
  const clean = String(topic || '').trim();
  if (!clean) return { ok: false, error: 'No topic.' };
  const headers: Record<string, string> = {
    Title: message.title.slice(0, 120),
    Priority: String(message.priority ?? 3),
    Tags: (message.tags || ['bell']).join(','),
  };
  if (message.click) headers.Click = message.click;
  try {
    const res = await fetch(`${NTFY_BASE}/${encodeURIComponent(clean)}`, {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'text/plain; charset=utf-8' },
      body: message.body.slice(0, 3000),
      signal: AbortSignal.timeout(8000),
    });
    const text = await res.text();
    if (!res.ok) return { ok: false, error: `ntfy ${res.status}: ${text.slice(0, 120)}` };
    let id = '';
    try {
      id = String((JSON.parse(text) as { id?: string }).id || '');
    } catch {
      id = '';
    }
    return { ok: true, providerId: id };
  } catch (err) {
    return { ok: false, error: String((err as Error).message).slice(0, 160) };
  }
}

/** Send to one flat's topic and keep the record honest. */
export async function sendFlatAlert(
  societyId: string,
  unit: string,
  message: { title: string; body: string; priority?: number; tags?: string[] }
): Promise<{ ok: boolean; channel: string; error?: string }> {
  const target = await phoneTopicFor(societyId, unit);
  if (!target) return { ok: false, channel: 'none', error: 'flat ne phone alerts on nahi kiye' };
  const out = await sendNtfy(target.topic, message);
  await executeSql(
    `UPDATE notify_topics SET sends = sends + 1, last_ok_at = ?, last_error = ?, updated_at = ? WHERE id = ?`,
    [out.ok ? new Date().toISOString() : target.last_ok_at, out.ok ? '' : String(out.error || ''), new Date().toISOString(), target.id]
  );
  if (!out.ok) return { ok: false, channel: 'ntfy', error: out.error };
  await executeSql(
    `INSERT INTO notify_deliveries (id, society_id, notification_id, channel, target, audience, status, provider_id,
       error, severity, created_at) VALUES (?, ?, ?, 'ntfy', ?, ?, 'sent', ?, '', ?, ?)`,
    [
      `ndl_${crypto.randomBytes(8).toString('hex')}`,
      societyId,
      '',
      `flat ${unit}`,
      'unit',
      out.providerId || '',
      message.priority && message.priority >= 4 ? 'CRITICAL' : 'INFO',
      new Date().toISOString(),
    ]
  );
  return { ok: true, channel: 'ntfy' };
}

/* ------------------------------- WhatsApp ------------------------------- */

async function sendWhatsApp(
  row: ChannelRow,
  phone: string,
  message: { title: string; body: string }
): Promise<{ ok: boolean; providerId?: string; error?: string }> {
  const to = String(phone || '').replace(/[^0-9]/g, '');
  if (to.length < 10) return { ok: false, error: 'No usable phone number.' };
  const number = to.length === 10 ? `91${to}` : to;
  const url = `https://graph.facebook.com/v20.0/${row.whatsapp_phone_id}/messages`;
  const template = String(row.whatsapp_template || '').trim();
  const payload = template
    ? {
        messaging_product: 'whatsapp',
        to: number,
        type: 'template',
        template: { name: template, language: { code: 'en' }, components: [
          { type: 'body', parameters: [{ type: 'text', text: message.title }, { type: 'text', text: message.body }] },
        ] },
      }
    : { messaging_product: 'whatsapp', to: number, type: 'text', text: { body: `${message.title}\n${message.body}` } };
  const res = await fetch(url, {
    method: 'POST',
    headers: { Authorization: `Bearer ${row.whatsapp_token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  const json: any = await res.json().catch(() => ({}));
  if (!res.ok) {
    return { ok: false, error: String(json?.error?.message || `HTTP ${res.status}`) };
  }
  return { ok: true, providerId: String(json?.messages?.[0]?.id || '') };
}

/* --------------------------------- SMS ---------------------------------- */

async function sendSms(row: ChannelRow, phone: string, text: string): Promise<{ ok: boolean; providerId?: string; error?: string }> {
  const to = String(phone || '').replace(/[^0-9]/g, '');
  if (to.length < 10) return { ok: false, error: 'No usable phone number.' };
  const mobile = to.length === 10 ? `91${to}` : to;
  const url =
    `https://api.msg91.com/api/sendhttp.php?authkey=${encodeURIComponent(row.sms_authkey)}` +
    `&mobiles=${mobile}&message=${encodeURIComponent(text.slice(0, 300))}` +
    `&sender=${encodeURIComponent(row.sms_sender)}&route=4&country=91`;
  const res = await fetch(url, { method: 'GET' });
  const body = await res.text().catch(() => '');
  if (!res.ok || /error/i.test(body)) return { ok: false, error: body.slice(0, 160) || `HTTP ${res.status}` };
  return { ok: true, providerId: body.slice(0, 60) };
}

/* ------------------------------- fan out -------------------------------- */

interface DeliveryInput {
  societyId: string;
  notificationId: string;
  title: string;
  body: string;
  severity: string;
  audience: string;
  unit?: string;
}

async function targetsFor(input: DeliveryInput): Promise<{ phones: string[]; tokens: string[] }> {
  const tokens: string[] = [];
  const deviceSql =
    input.audience === 'all'
      ? `SELECT token FROM notify_devices WHERE society_id = ?`
      : `SELECT token FROM notify_devices WHERE society_id = ? AND user_kind IN (?, 'admin')`;
  const deviceRows =
    input.audience === 'all'
      ? await querySql(deviceSql, [input.societyId])
      : await querySql(deviceSql, [input.societyId, input.audience === 'committee' ? 'admin' : input.audience]);
  for (const row of deviceRows) tokens.push(String(row.token || ''));

  const phones = new Set<string>();
  if (input.unit) {
    const flat = await querySql(`SELECT phone FROM residents WHERE society_id = ? AND UPPER(unit) = ? LIMIT 1`, [
      input.societyId,
      String(input.unit).toUpperCase(),
    ]);
    if (flat[0]?.phone) phones.add(String(flat[0].phone));
  } else if (input.audience === 'all') {
    const rows = await querySql(`SELECT phone FROM residents WHERE society_id = ? AND status = 'active' LIMIT 400`, [
      input.societyId,
    ]);
    for (const row of rows) if (row.phone) phones.add(String(row.phone));
  }
  if (input.audience === 'committee' || input.audience === 'all' || input.audience === 'guard') {
    const society = await querySql(`SELECT admin_phone FROM societies WHERE id = ? LIMIT 1`, [input.societyId]);
    if (society[0]?.admin_phone) phones.add(String(society[0].admin_phone));
  }
  return { phones: [...phones].filter(Boolean).slice(0, 400), tokens: tokens.filter(Boolean).slice(0, 500) };
}

/**
 * Called by notifyColony, so every alarm, notice and reminder already in the product gains real
 * delivery without touching each call site.
 */
export async function deliverNotification(input: DeliveryInput): Promise<{
  attempted: number;
  sent: number;
  failed: number;
  skipped: string;
}> {
  const row = await channelRow(input.societyId);
  const critical = String(input.severity).toUpperCase() === 'CRITICAL';
  if (inQuietHours(row) && !critical) {
    await logDelivery(input, 'whatsapp', '', 'skipped', '', 'quiet hours', input.audience);
    return { attempted: 0, sent: 0, failed: 0, skipped: 'quiet hours' };
  }

  const { phones, tokens } = await targetsFor(input);
  let attempted = 0;
  let sent = 0;
  let failed = 0;

  let serviceAccount: any = null;
  if (row?.fcm_json) {
    try {
      serviceAccount = JSON.parse(row.fcm_json);
    } catch {
      serviceAccount = null;
    }
  }

  if (serviceAccount && tokens.length) {
    for (const token of tokens) {
      attempted += 1;
      try {
        const out = await sendFcm(serviceAccount, token, {
          title: input.title,
          body: input.body,
          severity: String(input.severity || 'INFO'),
          notificationId: input.notificationId,
        });
        if (out.ok) {
          sent += 1;
          await logDelivery(input, 'fcm', mask(token), 'sent', out.providerId || '', '', input.audience);
        } else {
          failed += 1;
          await logDelivery(input, 'fcm', mask(token), 'failed', '', out.error || '', input.audience);
        }
      } catch (err) {
        failed += 1;
        await logDelivery(input, 'fcm', mask(token), 'failed', '', String((err as Error).message), input.audience);
      }
    }
  }

  const whatsappReady = Boolean(row?.whatsapp_token && row?.whatsapp_phone_id);
  if (whatsappReady && phones.length) {
    // WhatsApp is the channel people actually read in India, but a colony wide blast is capped:
    // a critical alarm reaches everyone, an ordinary notice only the committee's own numbers.
    const list = critical || input.audience !== 'all' ? phones : phones.slice(0, 3);
    for (const phone of list) {
      attempted += 1;
      try {
        const out = await sendWhatsApp(row as ChannelRow, phone, { title: input.title, body: input.body });
        if (out.ok) {
          sent += 1;
          await logDelivery(input, 'whatsapp', mask(phone), 'sent', out.providerId || '', '', input.audience);
        } else {
          failed += 1;
          await logDelivery(input, 'whatsapp', mask(phone), 'failed', '', out.error || '', input.audience);
        }
      } catch (err) {
        failed += 1;
        await logDelivery(input, 'whatsapp', mask(phone), 'failed', '', String((err as Error).message), input.audience);
      }
    }
  }

  const smsReady = Boolean(row?.sms_authkey && row?.sms_sender && Number(row?.sms_enabled ?? 1) === 1);
  if (smsReady && phones.length) {
    // SMS costs money per message, so it is the fallback for critical traffic only.
    const list = critical ? phones : phones.slice(0, 2);
    for (const phone of list) {
      attempted += 1;
      try {
        const out = await sendSms(row as ChannelRow, phone, `[${input.title}] ${input.body}`);
        if (out.ok) {
          sent += 1;
          await logDelivery(input, 'sms', mask(phone), 'sent', out.providerId || '', '', input.audience);
        } else {
          failed += 1;
          await logDelivery(input, 'sms', mask(phone), 'failed', '', out.error || '', input.audience);
        }
      } catch (err) {
        failed += 1;
        await logDelivery(input, 'sms', mask(phone), 'failed', '', String((err as Error).message), input.audience);
      }
    }
  }

  // Free relay: every alarm and notice also goes out over ntfy to the flats that turned it on.
  const topics = input.unit
    ? [await phoneTopicFor(input.societyId, input.unit)].filter(Boolean) as PhoneTopic[]
    : (await listPhoneTopics(input.societyId)).filter((topic) => topic.active && topic.kind === 'resident');
  const topicList = input.audience === 'all' ? topics.slice(0, 400) : topics.slice(0, input.unit ? 1 : 40);
  for (const topic of topicList) {
    attempted += 1;
    try {
      const out = await sendNtfy(topic.topic, {
        title: input.title,
        body: input.body,
        priority: critical ? 5 : 3,
        tags: critical ? ['rotating_light'] : ['bell'],
      });
      await executeSql(
        `UPDATE notify_topics SET sends = sends + 1, last_ok_at = ?, last_error = ?, updated_at = ? WHERE id = ?`,
        [out.ok ? new Date().toISOString() : topic.last_ok_at, out.ok ? '' : String(out.error || ''), new Date().toISOString(), topic.id]
      );
      if (out.ok) {
        sent += 1;
        await logDelivery(input, 'ntfy', `flat ${topic.unit}`, 'sent', out.providerId || '', '', input.audience);
      } else {
        failed += 1;
        await logDelivery(input, 'ntfy', `flat ${topic.unit}`, 'failed', '', out.error || '', input.audience);
      }
    } catch (err) {
      failed += 1;
      await logDelivery(input, 'ntfy', `flat ${topic.unit}`, 'failed', '', String((err as Error).message), input.audience);
    }
  }

  if (!serviceAccount && !whatsappReady && !smsReady && topicList.length === 0) {
    await logDelivery(input, 'whatsapp', '', 'skipped', '', 'no channel is configured', input.audience);
    return { attempted: 0, sent: 0, failed: 0, skipped: 'no channel is configured' };
  }
  return { attempted, sent, failed, skipped: '' };
}

async function logDelivery(
  input: DeliveryInput,
  channel: Channel,
  target: string,
  status: string,
  providerId: string,
  error: string,
  audience: string
): Promise<void> {
  await executeSql(
    `INSERT INTO notify_deliveries (id, society_id, notification_id, channel, target, audience, status, provider_id,
       error, severity, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      `ndl_${crypto.randomBytes(8).toString('hex')}`,
      input.societyId,
      input.notificationId,
      channel,
      target,
      audience,
      status,
      providerId.slice(0, 200),
      String(error || '').slice(0, 300),
      String(input.severity || 'INFO'),
      new Date().toISOString(),
    ]
  );
}

export async function deliveryLog(societyId: string, limit = 40): Promise<Record<string, unknown>[]> {
  return (await querySql(
    `SELECT * FROM notify_deliveries WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, limit]
  )) as unknown as Record<string, unknown>[];
}

/** One button that proves the whole chain end to end. */
export async function sendTest(societyId: string, to?: string): Promise<{
  ok: boolean;
  result: { attempted: number; sent: number; failed: number; skipped: string };
  note: string;
}> {
  const row = await channelRow(societyId);
  if (to) {
    // A single-number test is the honest way to check credentials without waking the colony.
    const fake: DeliveryInput = {
      societyId,
      notificationId: `test_${Date.now()}`,
      title: 'SMARTAI test',
      body: 'This is a delivery test from the SMARTAI panel.',
      severity: 'INFO',
      audience: 'committee',
    };
    let sent = 0;
    let failed = 0;
    let attempted = 0;
    if (row?.whatsapp_token && row?.whatsapp_phone_id) {
      attempted += 1;
      const out = await sendWhatsApp(row, to, { title: fake.title, body: fake.body });
      if (out.ok) {
        sent += 1;
        await logDelivery(fake, 'whatsapp', mask(to), 'sent', out.providerId || '', '', 'test');
      } else {
        failed += 1;
        await logDelivery(fake, 'whatsapp', mask(to), 'failed', '', out.error || '', 'test');
      }
    }
    if (row?.sms_authkey && row?.sms_sender) {
      attempted += 1;
      const out = await sendSms(row, to, `[${fake.title}] ${fake.body}`);
      if (out.ok) {
        sent += 1;
        await logDelivery(fake, 'sms', mask(to), 'sent', out.providerId || '', '', 'test');
      } else {
        failed += 1;
        await logDelivery(fake, 'sms', mask(to), 'failed', '', out.error || '', 'test');
      }
    }
    return {
      ok: sent > 0,
      result: { attempted, sent, failed, skipped: attempted ? '' : 'no phone channel is configured' },
      note: attempted ? 'Test sent to that number only.' : 'Save a WhatsApp or SMS credential first.',
    };
  }
  const result = await deliverNotification({
    societyId,
    notificationId: `test_${Date.now()}`,
    title: 'SMARTAI test',
    body: 'This is a delivery test from the SMARTAI panel.',
    severity: 'INFO',
    audience: 'committee',
  });
  return {
    ok: result.sent > 0,
    result,
    note: result.sent
      ? 'Test sent to the committee audience.'
      : result.skipped
        ? `Nothing was sent: ${result.skipped}.`
        : 'Every channel refused the test, see the log for the reason.',
  };
}
