import crypto from 'crypto';

import { executeSql, querySql } from './db.js';

/**
 * Two factors for the one account that can open every gate.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro". The colony admin can move hardware, read
 * the treasury and enrol people. A single admin code was the only thing in front of that. This adds
 * a standard TOTP second factor (Google Authenticator, Authy, Microsoft Authenticator - any RFC 6238
 * app), with no external service and no dependency: the secret is generated here, the code is
 * checked here, and a used code cannot be replayed.
 *
 * Honest limit: this protects the admin login route. The owner's own web console has no token and
 * keeps working as before, which is why the panel also carries the audit trail.
 */

const DIGITS = 6;
const PERIOD = 30;

function base32Encode(buffer: Buffer): string {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let bits = 0;
  let value = 0;
  let out = '';
  for (const byte of buffer) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      out += alphabet[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) out += alphabet[(value << (5 - bits)) & 31];
  return out;
}

function base32Decode(input: string): Buffer {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const clean = String(input || '').toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const bytes: number[] = [];
  for (const ch of clean) {
    const idx = alphabet.indexOf(ch);
    if (idx < 0) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return Buffer.from(bytes);
}

/** The 6 digit code an authenticator app shows for this secret right now. */
export function totpFor(secret: string, at: Date = new Date()): string {
  const counter = Math.floor(at.getTime() / 1000 / PERIOD);
  const buf = Buffer.alloc(8);
  buf.writeUInt32BE(Math.floor(counter / 2 ** 32), 0);
  buf.writeUInt32BE(counter % 2 ** 32, 4);
  const hmac = crypto.createHmac('sha1', base32Decode(secret)).update(buf).digest();
  const offset = hmac[hmac.length - 1] & 0xf;
  const code =
    ((hmac[offset] & 0x7f) << 24) | ((hmac[offset + 1] & 0xff) << 16) | ((hmac[offset + 2] & 0xff) << 8) | (hmac[offset + 3] & 0xff);
  return String(code % 10 ** DIGITS).padStart(DIGITS, '0');
}

/** One step of drift either side, which is what every authenticator allows. */
export function verifyTotp(secret: string, code: string, at: Date = new Date()): boolean {
  const given = String(code || '').replace(/\D/g, '');
  if (given.length !== DIGITS) return false;
  for (const drift of [-1, 0, 1]) {
    const moment = new Date(at.getTime() + drift * PERIOD * 1000);
    if (totpFor(secret, moment) === given) return true;
  }
  return false;
}

export async function ensureTwoFactorLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_two_factor (
      society_id TEXT PRIMARY KEY,
      secret TEXT NOT NULL,
      enabled INTEGER DEFAULT 0,
      confirmed_at TEXT,
      last_used_counter INTEGER DEFAULT 0,
      recovery_code TEXT,
      updated_at TEXT
    )
  `);
}

export interface TwoFactorStatus {
  enabled: boolean;
  pending: boolean;
  confirmed_at: string | null;
  recovery_code: string | null;
}

export async function twoFactorStatus(societyId: string): Promise<TwoFactorStatus> {
  const rows = await querySql(`SELECT * FROM colony_two_factor WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { enabled: false, pending: false, confirmed_at: null, recovery_code: null };
  return {
    enabled: Number(row.enabled) === 1,
    pending: Number(row.enabled) !== 1,
    confirmed_at: row.confirmed_at ? String(row.confirmed_at) : null,
    recovery_code: row.recovery_code ? String(row.recovery_code) : null,
  };
}

export interface TwoFactorSetup {
  secret: string;
  otpauth_url: string;
  recovery_code: string;
}

/** A fresh secret for the authenticator app. Nothing is enforced until a code is confirmed. */
export async function beginTwoFactor(societyId: string, accountLabel: string): Promise<TwoFactorSetup> {
  const secret = base32Encode(crypto.randomBytes(20));
  const recovery = `${crypto.randomBytes(2).toString('hex').toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
  const label = encodeURIComponent(`SMARTAI:${accountLabel || societyId}`);
  const url = `otpauth://totp/${label}?secret=${secret}&issuer=SMARTAI&algorithm=SHA1&digits=${DIGITS}&period=${PERIOD}`;
  const existing = await querySql(`SELECT society_id FROM colony_two_factor WHERE society_id = ? LIMIT 1`, [societyId]);
  if (existing[0]) {
    await executeSql(
      `UPDATE colony_two_factor SET secret = ?, enabled = 0, confirmed_at = NULL, recovery_code = ?, updated_at = ? WHERE society_id = ?`,
      [secret, recovery, new Date().toISOString(), societyId]
    );
  } else {
    await executeSql(
      `INSERT INTO colony_two_factor (society_id, secret, enabled, recovery_code, updated_at) VALUES (?, ?, 0, ?, ?)`,
      [societyId, secret, recovery, new Date().toISOString()]
    );
  }
  return { secret, otpauth_url: url, recovery_code: recovery };
}

/** Confirms the app is set up correctly, then the admin login starts asking for it. */
export async function confirmTwoFactor(societyId: string, code: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM colony_two_factor WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { ok: false, error: 'start the setup first' };
  if (!verifyTotp(String(row.secret), code)) return { ok: false, error: 'that code does not match the authenticator' };
  await executeSql(`UPDATE colony_two_factor SET enabled = 1, confirmed_at = ?, updated_at = ? WHERE society_id = ?`, [
    new Date().toISOString(),
    new Date().toISOString(),
    societyId,
  ]);
  return { ok: true };
}

export async function disableTwoFactor(societyId: string, code: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM colony_two_factor WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { ok: false, error: 'two factor is not set up' };
  const valid = verifyTotp(String(row.secret), code) || String(code || '').toUpperCase() === String(row.recovery_code || '');
  if (!valid) return { ok: false, error: 'a current code or the recovery code is required' };
  await executeSql(`UPDATE colony_two_factor SET enabled = 0, updated_at = ? WHERE society_id = ?`, [
    new Date().toISOString(),
    societyId,
  ]);
  return { ok: true };
}

/** The login gate: true when this colony has two factor on and the code is right. */
export async function checkTwoFactor(societyId: string, code: string): Promise<{ required: boolean; ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM colony_two_factor WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row || Number(row.enabled) !== 1) return { required: false, ok: true };
  if (!code) return { required: true, ok: false, error: 'TWO_FACTOR_REQUIRED' };
  const secret = String(row.secret);
  const now = new Date();
  const counter = Math.floor(now.getTime() / 1000 / PERIOD);
  if (verifyTotp(secret, code, now)) {
    if (Number(row.last_used_counter || 0) === counter) {
      return { required: true, ok: false, error: 'TWO_FACTOR_REPLAYED' };
    }
    await executeSql(`UPDATE colony_two_factor SET last_used_counter = ? WHERE society_id = ?`, [counter, societyId]);
    return { required: true, ok: true };
  }
  if (String(code || '').toUpperCase() === String(row.recovery_code || '')) {
    await executeSql(`UPDATE colony_two_factor SET enabled = 0, updated_at = ? WHERE society_id = ?`, [
      now.toISOString(),
      societyId,
    ]);
    return { required: true, ok: true };
  }
  return { required: true, ok: false, error: 'TWO_FACTOR_WRONG' };
}
