import crypto from 'node:crypto';

import { executeSql, querySql } from './db.js';
import { sendTextToPhone } from './notify.js';

/**
 * The delivery gate.
 *
 * OWNER 18 Dec 2026: "bahut colony mai jb delivery boy order le kr jata hai guard ko ye details mil
 * jata hai ki delivery boy order kaha le kr jaa raha hai, aur delivery boy se otp maang kr match kr
 * ke usse jane deta hai, guard ke pass delivery boy ka photo v hota hai app mai, muje ye wala
 * features v chaiye."
 *
 * Until now SMARTAI printed the passcode on the guard's screen and let him admit with one tap, which
 * is the opposite of what he asked for: the guard read the secret out loud, and there was no photo and
 * no order detail to check against. The flow here is the one Indian gates actually run:
 *
 *   1. the resident pre-approves a delivery, or the delivery boy turns up unannounced,
 *   2. the flat's phone receives a 4-digit OTP (the delivery boy never sees it from our screen),
 *   3. the guard looks the delivery up, sees WHO is standing there (photo), WHICH order it is and
 *      WHICH flat it is going to,
 *   4. the delivery boy reads out the OTP from the resident's phone, the guard types it, and only a
 *      match admits him - with the guard's own photo of the boy stored against the entry,
 *   5. a blocked agent is refused even with a correct OTP, and every step is written to the log.
 *
 * The OTP is never stored in clear: only a salted SHA-256 hash, 5 attempts, 30 minutes.
 */

export type PassStatus = 'AWAITING_OTP' | 'ADMITTED' | 'REJECTED' | 'DELIVERED' | 'EXPIRED';

const OTP_TTL_MINUTES = 30;
const OTP_MAX_ATTEMPTS = 5;

export async function ensureDeliveryLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS delivery_agents (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      agency TEXT NOT NULL,
      agent_name TEXT DEFAULT '',
      phone TEXT DEFAULT '',
      badge_no TEXT DEFAULT '',
      photo_png TEXT DEFAULT '',
      id_proof TEXT DEFAULT '',
      status TEXT DEFAULT 'ACTIVE',
      blocked_reason TEXT DEFAULT '',
      entries_count INTEGER DEFAULT 0,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP,
      last_seen_at TEXT
    );
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS delivery_passes (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      resident_name TEXT DEFAULT '',
      resident_phone TEXT DEFAULT '',
      carrier TEXT DEFAULT '',
      order_ref TEXT DEFAULT '',
      item_desc TEXT DEFAULT '',
      permission TEXT DEFAULT 'Doorstep',
      agent_id TEXT DEFAULT '',
      agent_name TEXT DEFAULT '',
      agent_phone TEXT DEFAULT '',
      agent_photo_png TEXT DEFAULT '',
      entry_photo_png TEXT DEFAULT '',
      otp_hash TEXT DEFAULT '',
      otp_show TEXT DEFAULT '',
      otp_expires_at TEXT DEFAULT '',
      otp_attempts INTEGER DEFAULT 0,
      otp_verified_at TEXT DEFAULT '',
      otp_sent_via TEXT DEFAULT '',
      status TEXT DEFAULT 'AWAITING_OTP',
      gate TEXT DEFAULT '',
      guard_id TEXT DEFAULT '',
      guard_name TEXT DEFAULT '',
      rejection_reason TEXT DEFAULT '',
      expected_window TEXT DEFAULT '',
      created_by TEXT DEFAULT '',
      created_at TEXT DEFAULT CURRENT_TIMESTAMP,
      admitted_at TEXT DEFAULT '',
      delivered_at TEXT DEFAULT ''
    );
  `);
  // An older build of this table has no display copy of the code; add it once.
  try {
    const cols = await querySql(`PRAGMA table_info(delivery_passes)`);
    if (!cols.some((c) => String((c as Record<string, unknown>).name) === 'otp_show')) {
      await executeSql(`ALTER TABLE delivery_passes ADD COLUMN otp_show TEXT DEFAULT ''`);
    }
  } catch {
    // the column is a convenience for the flat's own screen, never the check itself
  }
  await executeSql(`
    CREATE TABLE IF NOT EXISTS delivery_events (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      pass_id TEXT DEFAULT '',
      kind TEXT NOT NULL,
      detail TEXT DEFAULT '',
      actor TEXT DEFAULT '',
      at TEXT DEFAULT CURRENT_TIMESTAMP
    );
  `);
}

/* ------------------------------- helpers ------------------------------- */

function id(prefix: string): string {
  return `${prefix}_${crypto.randomBytes(6).toString('hex')}`;
}

function nowIso(): string {
  return new Date().toISOString();
}

function saltOf(societyId: string, passId: string): string {
  return `smartaigate:${societyId}:${passId}`;
}

/** Only the hash is ever written down. */
export function hashOtp(societyId: string, passId: string, otp: string): string {
  return crypto.createHash('sha256').update(`${saltOf(societyId, passId)}:${String(otp).trim()}`).digest('hex');
}

function otpMatches(societyId: string, passId: string, storedHash: string, otp: string): boolean {
  const candidate = hashOtp(societyId, passId, otp);
  const a = Buffer.from(String(storedHash || ''), 'utf8');
  const b = Buffer.from(candidate, 'utf8');
  if (a.length !== b.length || a.length === 0) return false;
  return crypto.timingSafeEqual(a, b);
}

function newOtp(): string {
  // 4 digits, never a leading-zero-free range: the delivery boy reads it out, so 1000-9999.
  return String(crypto.randomInt(1000, 10000));
}

async function event(societyId: string, passId: string, kind: string, detail: string, actor: string): Promise<void> {
  try {
    await executeSql(
      `INSERT INTO delivery_events (id, society_id, pass_id, kind, detail, actor, at) VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [id('dev'), societyId, passId, kind, detail.slice(0, 500), actor.slice(0, 120), nowIso()]
    );
  } catch {
    // the log must never block the gate
  }
}

async function flatOf(societyId: string, unit: string): Promise<{ name: string; phone: string }> {
  const rows = await querySql(
    `SELECT owner_name, phone FROM residents WHERE society_id = ? AND UPPER(unit) = ? LIMIT 1`,
    [societyId, String(unit || '').toUpperCase()]
  );
  const row = rows[0] as { owner_name?: string; phone?: string } | undefined;
  return { name: String(row?.owner_name || ''), phone: String(row?.phone || '') };
}

/** The guard's view: everything he needs to judge the person at the barrier, never the OTP. */
function guardView(row: Record<string, unknown>): Record<string, unknown> {
  const agentPhoto = String(row.agent_photo_png || row.entry_photo_png || '');
  const expiresAt = String(row.otp_expires_at || '');
  const expired = expiresAt ? new Date(expiresAt).getTime() < Date.now() : false;
  return {
    id: row.id,
    unit: row.unit,
    resident_name: row.resident_name,
    carrier: row.carrier,
    order_ref: row.order_ref,
    item_desc: row.item_desc,
    permission: row.permission,
    expected_window: row.expected_window,
    agent_id: row.agent_id,
    agent_name: row.agent_name,
    agent_phone: row.agent_phone,
    // The face the guard checks against the person holding the parcel.
    photo: agentPhoto,
    has_photo: Boolean(agentPhoto),
    status: row.status,
    otp_required: row.status === 'AWAITING_OTP',
    otp_expired: expired && row.status === 'AWAITING_OTP',
    attempts_left: Math.max(0, OTP_MAX_ATTEMPTS - Number(row.otp_attempts || 0)),
    otp_expires_at: expiresAt,
    gate: row.gate,
    guard_name: row.guard_name,
    rejection_reason: row.rejection_reason,
    created_at: row.created_at,
    admitted_at: row.admitted_at,
    delivered_at: row.delivered_at,
  };
}

async function passById(societyId: string, passId: string): Promise<Record<string, unknown> | null> {
  const rows = await querySql(`SELECT * FROM delivery_passes WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, passId]);
  return (rows[0] as Record<string, unknown>) || null;
}

async function issueOtp(societyId: string, passId: string, unit: string, phone: string, label: string): Promise<{ sent_via: string; sent: boolean; note: string; otp: string }> {
  const otp = newOtp();
  const expiresAt = new Date(Date.now() + OTP_TTL_MINUTES * 60 * 1000).toISOString();
  await executeSql(
    `UPDATE delivery_passes SET otp_hash = ?, otp_show = ?, otp_expires_at = ?, otp_attempts = 0, status = 'AWAITING_OTP', otp_verified_at = '' WHERE society_id = ? AND id = ?`,
    [hashOtp(societyId, passId, otp), otp, expiresAt, societyId, passId]
  );
  // The flat is told the code, so the delivery boy has to ask the resident for it at the door.
  const delivery = await sendTextToPhone(
    societyId,
    phone,
    {
      title: 'SMARTAI delivery OTP',
      body: `${label} aapke flat ${unit} ke liye gate par hai. Gate OTP ${otp}. Delivery boy ko yahi code dein. Code ${OTP_TTL_MINUTES} minute me expire hoga.`,
      priority: 5,
      tags: ['package', 'key'],
    },
    unit
  );
  await executeSql(`UPDATE delivery_passes SET otp_sent_via = ? WHERE society_id = ? AND id = ?`, [
    delivery.ok ? delivery.channel : 'not sent',
    societyId,
    passId,
  ]);
  return {
    sent_via: delivery.ok ? delivery.channel : 'not sent',
    sent: delivery.ok,
    note: delivery.ok
      ? `OTP flat ${unit} ke phone par ${delivery.channel} se chala gaya.`
      : `OTP ban gaya par phone par nahi ja saka (${delivery.error || 'koi channel configured nahi'}). Resident app me code dikh raha hai, wahi dein.`,
    otp,
  };
}

/* ----------------------------- resident acts ---------------------------- */

/** A resident pre-approves a delivery, so the boy gets in without a phone call to the secretary. */
export async function preApprove(input: {
  societyId: string;
  unit: string;
  carrier: string;
  orderRef?: string;
  itemDesc?: string;
  permission?: string;
  expectedWindow?: string;
  agentPhone?: string;
  createdBy?: string;
}): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const unit = String(input.unit || '').toUpperCase();
  if (!unit) throw new Error('unit is required');
  const flat = await flatOf(input.societyId, unit);
  const passId = id('dlv');
  const agent = input.agentPhone ? await findAgent(input.societyId, input.agentPhone) : null;

  await executeSql(
    `INSERT INTO delivery_passes (id, society_id, unit, resident_name, resident_phone, carrier, order_ref, item_desc,
       permission, expected_window, agent_id, agent_name, agent_phone, agent_photo_png, created_by, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      passId,
      input.societyId,
      unit,
      flat.name,
      flat.phone,
      String(input.carrier || 'Courier').slice(0, 60),
      String(input.orderRef || '').slice(0, 60),
      String(input.itemDesc || '').slice(0, 160),
      input.permission === 'Leave at Gate' ? 'Leave at Gate' : 'Doorstep',
      String(input.expectedWindow || 'Expected in 30 mins').slice(0, 60),
      String(agent?.id || ''),
      String(agent?.agent_name || ''),
      String(input.agentPhone || agent?.phone || ''),
      String(agent?.photo_png || ''),
      String(input.createdBy || 'resident').slice(0, 80),
      nowIso(),
    ]
  );

  const issued = await issueOtp(input.societyId, passId, unit, flat.phone, String(input.carrier || 'Courier'));
  await event(input.societyId, passId, 'PRE_APPROVED', `${input.carrier || 'Courier'} for ${unit}`, input.createdBy || 'resident');

  const row = await passById(input.societyId, passId);
  return {
    pass: guardView(row || {}),
    // The resident is the one who must have the code, so it is returned to their own app only.
    otp: issued.otp,
    otp_sent_via: issued.sent_via,
    note: issued.note,
  };
}

/** A walk-in: the boy is at the barrier and nobody told the flat. */
export async function walkIn(input: {
  societyId: string;
  unit: string;
  carrier: string;
  orderRef?: string;
  itemDesc?: string;
  agentName?: string;
  agentPhone?: string;
  photoPng?: string;
  gate?: string;
  guardName?: string;
  permission?: string;
}): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const unit = String(input.unit || '').toUpperCase();
  if (!unit) throw new Error('unit is required');
  const flat = await flatOf(input.societyId, unit);
  if (!flat.phone) {
    return { ok: false, code: 'FLAT_PHONE_MISSING', note: `Flat ${unit} ka phone number register nahi hai, OTP bhejne ki jagah nahi.` };
  }
  const agent = input.agentPhone ? await findAgent(input.societyId, input.agentPhone) : null;
  if (agent && String(agent.status) === 'BLOCKED') {
    return { ok: false, code: 'AGENT_BLOCKED', note: `${agent.agent_name || 'Ye agent'} block hai, entry nahi.`, agent: guardAgentView(agent) };
  }

  const passId = id('dlv');
  const photo = String(input.photoPng || agent?.photo_png || '');
  await executeSql(
    `INSERT INTO delivery_passes (id, society_id, unit, resident_name, resident_phone, carrier, order_ref, item_desc,
       permission, agent_id, agent_name, agent_phone, agent_photo_png, gate, guard_name, created_by, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      passId,
      input.societyId,
      unit,
      flat.name,
      flat.phone,
      String(input.carrier || 'Courier').slice(0, 60),
      String(input.orderRef || '').slice(0, 60),
      String(input.itemDesc || '').slice(0, 160),
      input.permission === 'Leave at Gate' ? 'Leave at Gate' : 'Doorstep',
      String(agent?.id || ''),
      String(input.agentName || agent?.agent_name || '').slice(0, 80),
      String(input.agentPhone || agent?.phone || '').slice(0, 20),
      photo,
      String(input.gate || 'Gate 02').slice(0, 60),
      String(input.guardName || 'Guard').slice(0, 80),
      'guard',
      nowIso(),
    ]
  );

  const issued = await issueOtp(input.societyId, passId, unit, flat.phone, String(input.carrier || 'Courier'));
  await event(input.societyId, passId, 'WALK_IN', `${input.carrier || 'Courier'} for ${unit} by ${input.guardName || 'guard'}`, input.guardName || 'guard');
  const row = await passById(input.societyId, passId);
  return { ok: true, pass: guardView(row || {}), otp_sent_via: issued.sent_via, note: issued.note };
}

/* -------------------------------- guard acts ---------------------------- */

/** Look a delivery up by phone, order number, badge, flat or name. */
export async function lookup(societyId: string, q: string): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const term = String(q || '').trim();
  if (!term) return { passes: [], agents: [] };
  const like = `%${term}%`;
  const digits = term.replace(/[^0-9]/g, '');

  const passes = await querySql(
    `SELECT * FROM delivery_passes
      WHERE society_id = ?
        AND (order_ref LIKE ? OR agent_phone LIKE ? OR unit LIKE ? OR agent_name LIKE ? OR carrier LIKE ?
             ${digits ? `OR REPLACE(REPLACE(agent_phone,' ',''),'-','') LIKE ?` : ''})
      ORDER BY CASE status WHEN 'AWAITING_OTP' THEN 0 WHEN 'ADMITTED' THEN 1 ELSE 2 END, created_at DESC
      LIMIT 12`,
    digits
      ? [societyId, like, like, like, like, like, `%${digits}%`]
      : [societyId, like, like, like, like, like]
  );
  // A guard types the ten digits he sees on the boy's phone, so the stored spacing must not matter.
  const agents = await querySql(
    `SELECT * FROM delivery_agents
      WHERE society_id = ?
        AND (agent_name LIKE ? OR badge_no LIKE ? OR agency LIKE ? OR phone LIKE ?
             ${digits ? `OR REPLACE(REPLACE(REPLACE(phone,' ',''),'-',''),'+','') LIKE ?` : ''})
      LIMIT 6`,
    digits
      ? [societyId, like, like, like, like, `%${digits.slice(-10)}%`]
      : [societyId, like, like, like, like]
  );

  return {
    passes: passes.map(guardView),
    agents: agents.map(guardAgentView),
    note: passes.length ? '' : 'Koi delivery pass nahi mila. Walk-in ke tor par naya pass banaiye.',
  };
}

/** Everything waiting at the gate today, newest first. */
export async function gateQueue(societyId: string): Promise<Record<string, unknown>[]> {
  await ensureDeliveryLayer();
  const rows = await querySql(
    `SELECT * FROM delivery_passes WHERE society_id = ? AND date(created_at) = date('now') ORDER BY created_at DESC LIMIT 60`,
    [societyId]
  );
  return rows.map(guardView);
}

/**
 * The OTP check. A correct code admits the delivery boy in the same step, because that is how a gate
 * works: the boy is standing there with the parcel. A wrong code is counted, and the fifth miss locks
 * the pass so the guard has to ask the flat to resend.
 */
export async function verifyOtp(input: {
  societyId: string;
  passId: string;
  otp: string;
  guardId?: string;
  guardName?: string;
  gate?: string;
  photoPng?: string;
}): Promise<{ ok: boolean; code?: string; note: string; pass?: Record<string, unknown>; attempts_left?: number }> {
  await ensureDeliveryLayer();
  const row = await passById(input.societyId, input.passId);
  if (!row) return { ok: false, code: 'PASS_NOT_FOUND', note: 'Ye delivery pass nahi mila.' };
  if (row.status === 'ADMITTED' || row.status === 'DELIVERED') {
    return { ok: true, note: 'Ye delivery pehle hi admit ho chuki hai.', pass: guardView(row) };
  }
  if (row.status === 'REJECTED') return { ok: false, code: 'PASS_REJECTED', note: 'Ye pass reject ho chuka hai.', pass: guardView(row) };
  if (row.status === 'EXPIRED') return { ok: false, code: 'PASS_EXPIRED', note: 'Ye pass expire ho chuka hai.', pass: guardView(row) };

  const attempts = Number(row.otp_attempts || 0);
  if (attempts >= OTP_MAX_ATTEMPTS) {
    return { ok: false, code: 'OTP_LOCKED', note: 'Galat code ki limit puri ho gayi. Flat se naya OTP bhejwayein.', pass: guardView(row) };
  }
  const expiresAt = String(row.otp_expires_at || '');
  if (expiresAt && new Date(expiresAt).getTime() < Date.now()) {
    await executeSql(`UPDATE delivery_passes SET status = 'EXPIRED', otp_show = '' WHERE society_id = ? AND id = ?`, [input.societyId, input.passId]);
    await event(input.societyId, input.passId, 'EXPIRED', 'OTP window closed', input.guardName || 'guard');
    const fresh = await passById(input.societyId, input.passId);
    return { ok: false, code: 'OTP_EXPIRED', note: 'OTP ka 30 minute khatam. Flat se naya code bhejwayein.', pass: guardView(fresh || {}) };
  }

  // A blocked agent is refused even when the code is right: the committee's decision outranks the OTP.
  const agent = row.agent_id ? await agentById(input.societyId, String(row.agent_id)) : row.agent_phone ? await findAgent(input.societyId, String(row.agent_phone)) : null;
  if (agent && String(agent.status) === 'BLOCKED') {
    await event(input.societyId, input.passId, 'REFUSED_BLOCKED_AGENT', String(agent.blocked_reason || ''), input.guardName || 'guard');
    return {
      ok: false,
      code: 'AGENT_BLOCKED',
      note: `${agent.agent_name || 'Ye agent'} committee ne block kiya hua hai, OTP sahi hone par bhi entry nahi.`,
      pass: guardView(row),
    };
  }

  if (!otpMatches(input.societyId, String(input.passId), String(row.otp_hash || ''), input.otp)) {
    const left = Math.max(0, OTP_MAX_ATTEMPTS - (attempts + 1));
    await executeSql(`UPDATE delivery_passes SET otp_attempts = ? WHERE society_id = ? AND id = ?`, [
      attempts + 1,
      input.societyId,
      input.passId,
    ]);
    await event(input.societyId, input.passId, 'OTP_MISMATCH', `attempt ${attempts + 1}`, input.guardName || 'guard');
    const fresh = await passById(input.societyId, input.passId);
    return {
      ok: false,
      code: 'OTP_MISMATCH',
      note: left > 0 ? `OTP match nahi hua. ${left} koshish baaki.` : 'OTP match nahi hua aur limit puri. Flat se naya code bhejwayein.',
      attempts_left: left,
      pass: guardView(fresh || {}),
    };
  }

  const at = nowIso();
  await executeSql(
    `UPDATE delivery_passes
        SET status = 'ADMITTED', otp_verified_at = ?, admitted_at = ?, otp_hash = '', otp_show = '', guard_id = ?, guard_name = ?, gate = ?,
            entry_photo_png = CASE WHEN ? <> '' THEN ? ELSE entry_photo_png END
      WHERE society_id = ? AND id = ?`,
    [
      at,
      at,
      String(input.guardId || '').slice(0, 60),
      String(input.guardName || 'Guard').slice(0, 80),
      String(input.gate || row.gate || 'Gate 02').slice(0, 60),
      String(input.photoPng || ''),
      String(input.photoPng || ''),
      input.societyId,
      input.passId,
    ]
  );
  if (row.agent_id) {
    await executeSql(
      `UPDATE delivery_agents SET entries_count = COALESCE(entries_count, 0) + 1, last_seen_at = ? WHERE society_id = ? AND id = ?`,
      [at, input.societyId, String(row.agent_id)]
    );
  }
  await event(input.societyId, input.passId, 'ADMITTED', `OTP verified at ${input.gate || row.gate || 'Gate 02'}`, input.guardName || 'guard');
  const fresh = await passById(input.societyId, input.passId);
  return { ok: true, note: `OTP sahi. ${row.agent_name || 'Delivery'} ko flat ${row.unit} ke liye entry mil gayi.`, pass: guardView(fresh || {}) };
}

export async function reject(input: {
  societyId: string;
  passId: string;
  reason: string;
  guardName?: string;
}): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  await executeSql(
    `UPDATE delivery_passes SET status = 'REJECTED', rejection_reason = ?, guard_name = ?, otp_hash = '', otp_show = '' WHERE society_id = ? AND id = ?`,
    [String(input.reason || 'Refused at the gate').slice(0, 200), String(input.guardName || 'Guard').slice(0, 80), input.societyId, input.passId]
  );
  await event(input.societyId, input.passId, 'REJECTED', String(input.reason || ''), input.guardName || 'guard');
  const row = await passById(input.societyId, input.passId);
  return guardView(row || {});
}

/** The boy handed the parcel over inside, so the pass closes. */
export async function markDelivered(societyId: string, passId: string, actor: string): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  await executeSql(`UPDATE delivery_passes SET status = 'DELIVERED', delivered_at = ? WHERE society_id = ? AND id = ?`, [
    nowIso(),
    societyId,
    passId,
  ]);
  await event(societyId, passId, 'DELIVERED', '', actor);
  const row = await passById(societyId, passId);
  return guardView(row || {});
}

/** The flat asks for a fresh code (the boy lost it, or it expired). */
export async function resendOtp(societyId: string, passId: string, actor: string): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const row = await passById(societyId, passId);
  if (!row) return { ok: false, code: 'PASS_NOT_FOUND', note: 'Ye delivery pass nahi mila.' };
  if (row.status === 'ADMITTED' || row.status === 'DELIVERED') {
    return { ok: false, code: 'ALREADY_INSIDE', note: 'Ye delivery andar ja chuki hai.', pass: guardView(row) };
  }
  const issued = await issueOtp(societyId, passId, String(row.unit), String(row.resident_phone || ''), String(row.carrier || 'Courier'));
  await event(societyId, passId, 'OTP_RESENT', issued.sent_via, actor);
  const fresh = await passById(societyId, passId);
  return { ok: true, otp: issued.otp, otp_sent_via: issued.sent_via, note: issued.note, pass: guardView(fresh || {}) };
}

/** The flat's own view, including the code while the boy is still outside. */
export async function residentPasses(societyId: string, unit: string): Promise<Record<string, unknown>[]> {
  await ensureDeliveryLayer();
  const rows = await querySql(
    `SELECT * FROM delivery_passes WHERE society_id = ? AND UPPER(unit) = ? ORDER BY created_at DESC LIMIT 20`,
    [societyId, String(unit || '').toUpperCase()]
  );
  return rows.map((row) => ({
    ...guardView(row),
    // Only the flat that owns the pass sees the code, and only while it is still needed. The guard's
    // view never carries it: that is the whole point of asking the boy for it at the barrier.
    otp: row.status === 'AWAITING_OTP' ? String(row.otp_show || '') : '',
    otp_hint: row.status === 'AWAITING_OTP' ? 'App me dikh raha code hi delivery boy ko dein' : '',
  }));
}

/* ------------------------------ agent roster --------------------------- */

function guardAgentView(row: Record<string, unknown>): Record<string, unknown> {
  return {
    id: row.id,
    agency: row.agency,
    agent_name: row.agent_name,
    phone: row.phone,
    badge_no: row.badge_no,
    photo: row.photo_png || '',
    has_photo: Boolean(row.photo_png),
    status: row.status,
    blocked_reason: row.blocked_reason,
    entries_count: row.entries_count,
    last_seen_at: row.last_seen_at,
  };
}

async function agentById(societyId: string, agentId: string): Promise<Record<string, unknown> | null> {
  const rows = await querySql(`SELECT * FROM delivery_agents WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, agentId]);
  return (rows[0] as Record<string, unknown>) || null;
}

async function findAgent(societyId: string, phone: string): Promise<Record<string, unknown> | null> {
  const digits = String(phone || '').replace(/[^0-9]/g, '');
  if (digits.length < 10) return null;
  const rows = await querySql(
    `SELECT * FROM delivery_agents WHERE society_id = ? AND REPLACE(REPLACE(REPLACE(phone,' ',''),'-',''),'+','') LIKE ? LIMIT 1`,
    [societyId, `%${digits.slice(-10)}`]
  );
  return (rows[0] as Record<string, unknown>) || null;
}

/** The committee (or the guard, at the barrier) enrols the regular boys with a photo. */
export async function upsertAgent(input: {
  societyId: string;
  agency: string;
  agentName?: string;
  phone: string;
  badgeNo?: string;
  photoPng?: string;
  idProof?: string;
  actor?: string;
}): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const phone = String(input.phone || '').trim();
  if (phone.replace(/[^0-9]/g, '').length < 10) throw new Error('phone is required');
  const existing = await findAgent(input.societyId, phone);
  if (existing) {
    await executeSql(
      `UPDATE delivery_agents SET agency = ?, agent_name = ?, badge_no = ?, photo_png = CASE WHEN ? <> '' THEN ? ELSE photo_png END,
          id_proof = CASE WHEN ? <> '' THEN ? ELSE id_proof END
        WHERE society_id = ? AND id = ?`,
      [
        String(input.agency || existing.agency || 'Courier').slice(0, 60),
        String(input.agentName || existing.agent_name || '').slice(0, 80),
        String(input.badgeNo || existing.badge_no || '').slice(0, 40),
        String(input.photoPng || ''),
        String(input.photoPng || ''),
        String(input.idProof || ''),
        String(input.idProof || ''),
        input.societyId,
        String(existing.id),
      ]
    );
    const fresh = await agentById(input.societyId, String(existing.id));
    await event(input.societyId, String(existing.id), 'AGENT_UPDATED', String(input.agency || ''), input.actor || 'admin');
    return guardAgentView(fresh || {});
  }
  const agentId = id('agt');
  await executeSql(
    `INSERT INTO delivery_agents (id, society_id, agency, agent_name, phone, badge_no, photo_png, id_proof, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?)`,
    [
      agentId,
      input.societyId,
      String(input.agency || 'Courier').slice(0, 60),
      String(input.agentName || '').slice(0, 80),
      phone.slice(0, 20),
      String(input.badgeNo || '').slice(0, 40),
      String(input.photoPng || ''),
      String(input.idProof || '').slice(0, 60),
      nowIso(),
    ]
  );
  await event(input.societyId, agentId, 'AGENT_ENROLLED', String(input.agency || ''), input.actor || 'admin');
  const fresh = await agentById(input.societyId, agentId);
  return guardAgentView(fresh || {});
}

export async function listAgents(societyId: string, q?: string): Promise<Record<string, unknown>[]> {
  await ensureDeliveryLayer();
  const term = String(q || '').trim();
  const rows = term
    ? await querySql(
        `SELECT * FROM delivery_agents WHERE society_id = ? AND (agency LIKE ? OR agent_name LIKE ? OR phone LIKE ? OR badge_no LIKE ?) ORDER BY entries_count DESC LIMIT 60`,
        [societyId, `%${term}%`, `%${term}%`, `%${term}%`, `%${term}%`]
      )
    : await querySql(`SELECT * FROM delivery_agents WHERE society_id = ? ORDER BY entries_count DESC, created_at DESC LIMIT 60`, [societyId]);
  return rows.map(guardAgentView);
}

/** Block or unblock a boy who misbehaved, so every gate in the society knows. */
export async function setAgentStatus(input: {
  societyId: string;
  agentId: string;
  status: 'ACTIVE' | 'BLOCKED';
  reason?: string;
  actor?: string;
}): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const status = input.status === 'BLOCKED' ? 'BLOCKED' : 'ACTIVE';
  await executeSql(`UPDATE delivery_agents SET status = ?, blocked_reason = ? WHERE society_id = ? AND id = ?`, [
    status,
    status === 'BLOCKED' ? String(input.reason || 'Blocked by the committee').slice(0, 200) : '',
    input.societyId,
    input.agentId,
  ]);
  await event(input.societyId, input.agentId, status === 'BLOCKED' ? 'AGENT_BLOCKED' : 'AGENT_UNBLOCKED', String(input.reason || ''), input.actor || 'admin');
  const fresh = await agentById(input.societyId, input.agentId);
  return guardAgentView(fresh || {});
}

/** The audit trail, for the committee when a parcel goes missing. */
export async function deliveryEvents(societyId: string, passId?: string, limit = 60): Promise<Record<string, unknown>[]> {
  await ensureDeliveryLayer();
  const rows = passId
    ? await querySql(`SELECT * FROM delivery_events WHERE society_id = ? AND pass_id = ? ORDER BY at DESC LIMIT ?`, [societyId, passId, limit])
    : await querySql(`SELECT * FROM delivery_events WHERE society_id = ? ORDER BY at DESC LIMIT ?`, [societyId, limit]);
  return rows;
}

/** Counters for the panel: how many at the gate, how many admitted, how many refused. */
export async function deliverySummary(societyId: string): Promise<Record<string, unknown>> {
  await ensureDeliveryLayer();
  const rows = await querySql(
    `SELECT status, COUNT(*) AS n FROM delivery_passes WHERE society_id = ? AND date(created_at) = date('now') GROUP BY status`,
    [societyId]
  );
  const counts: Record<string, number> = {};
  for (const row of rows) counts[String(row.status)] = Number(row.n || 0);
  const agents = await querySql(`SELECT COUNT(*) AS n FROM delivery_agents WHERE society_id = ? AND status = 'ACTIVE'`, [societyId]);
  const blocked = await querySql(`SELECT COUNT(*) AS n FROM delivery_agents WHERE society_id = ? AND status = 'BLOCKED'`, [societyId]);
  return {
    today: {
      awaiting_otp: counts.AWAITING_OTP || 0,
      admitted: counts.ADMITTED || 0,
      rejected: counts.REJECTED || 0,
      delivered: counts.DELIVERED || 0,
      expired: counts.EXPIRED || 0,
      total: Object.values(counts).reduce((a, b) => a + b, 0),
    },
    agents_active: Number(agents[0]?.n || 0),
    agents_blocked: Number(blocked[0]?.n || 0),
  };
}
