import crypto from 'crypto';
import { Request } from 'express';

import { querySql } from './db.js';

/**
 * Who is holding the phone.
 *
 * OWNER 17 Dec 2026: a colony has three kinds of people and each must get only their own
 * features - the admin holds everything, the guard holds the gate, the resident holds
 * their own flat. Before this, everyone except hardware control shared one 'viewer'
 * token, so a resident could read the treasury and the site console.
 *
 * 'viewer' is still accepted on the wire for tokens minted by an older build; it now
 * resolves to 'resident', which is the narrowest role, never to admin.
 */
export type ColonyRole = 'admin' | 'guard' | 'resident';
export type WireRole = ColonyRole | 'viewer';


/** One spelling for a role, with the legacy viewer folded into the narrowest role. */
export function normalizeRole(input: unknown): ColonyRole {
  const raw = String(input || '').trim().toLowerCase();
  if (raw === 'viewer' || raw === 'user' || raw === 'tenant' || raw === 'owner') return 'resident';
  if (raw === 'guard' || raw === 'security') return 'guard';
  if (raw === 'admin' || raw === 'committee') return 'admin';
  return 'resident';
}

const TOKEN_SECRET = process.env.COLONY_TOKEN_SECRET || 'smartaisociety-colony-ledger-v1';

function digest(societyId: string, role: WireRole, accessCode: string, unit = ''): string {
  return crypto
    .createHash('sha256')
    .update(`${societyId}:${role}:${unit}:${accessCode}:${TOKEN_SECRET}`)
    .digest('hex')
    .slice(0, 32);
}

/** A resident is bound to ONE flat, and the token carries it, signed. */
function encodeUnit(unit: string): string {
  const clean = String(unit || '').trim().toUpperCase();
  return clean ? Buffer.from(clean, 'utf8').toString('base64url') : '';
}

function decodeUnit(encoded: string): string {
  try {
    return encoded ? Buffer.from(encoded, 'base64url').toString('utf8').trim().toUpperCase() : '';
  } catch {
    return '';
  }
}

export function issueColonyToken(societyId: string, role: WireRole, accessCode: string, unit = ''): string {
  const bound = role === 'admin' ? '' : unit;
  const unitPart = encodeUnit(bound);
  const sig = digest(societyId, role, accessCode, String(bound || '').trim().toUpperCase());
  // 4 parts when a flat is bound, 3 when it is not (an older build's token still parses).
  return unitPart
    ? `${societyId}.${role}.${unitPart}.${sig}`
    : `${societyId}.${role}.${sig}`;
}

export interface ColonyClaim {
  societyId: string;
  role: ColonyRole;
  /** The flat a resident is bound to; '' for an unbound resident, a guard or an admin. */
  unit: string;
}

/** Verifies the token against the colony's own access code, so a rotated code revokes it. */
export async function readColonyToken(token: string): Promise<ColonyClaim | null> {
  const parts = String(token || '').split('.');
  if (parts.length !== 3 && parts.length !== 4) return null;
  const [societyId, role, third, fourth] = parts;
  if (role !== 'admin' && role !== 'guard' && role !== 'resident' && role !== 'viewer') return null;
  const unitPart = parts.length === 4 ? third : '';
  const sig = parts.length === 4 ? fourth : third;
  const unit = parts.length === 4 ? decodeUnit(unitPart) : '';
  const rows = await querySql(`SELECT access_code FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const accessCode = String(rows[0]?.access_code || '');
  if (!accessCode) return null;
  if (digest(societyId, role as WireRole, accessCode, unit) !== sig) return null;
  // An old 'viewer' token is a resident, never anything wider.
  return { societyId, role: normalizeRole(role), unit };
}

function rawToken(req: Request): string {
  const header = req.headers['x-colony-token'];
  const query = (req.query || {}) as Record<string, unknown>;
  const body = (req.body && typeof req.body === 'object' ? req.body : {}) as Record<string, unknown>;
  return String(header || query.colony_token || body.colony_token || '').trim();
}

/**
 * Role of the caller. Requests without a token are the owner's web console,
 * which has always controlled hardware directly; the app always sends one.
 */
export async function roleOf(req: Request): Promise<ColonyRole> {
  const token = rawToken(req);
  if (!token) return 'admin';
  const claim = await readColonyToken(token);
  // A token we cannot verify is the narrowest role, never admin.
  return claim ? claim.role : 'resident';
}

/**
 * The full claim for this request. No token is the owner's own web console, which keeps
 * its existing access and is not bound to any flat.
 */
export async function claimOf(req: Request): Promise<ColonyClaim | null> {
  const token = rawToken(req);
  if (!token) return { societyId: '', role: 'admin', unit: '' };
  return readColonyToken(token);
}

export interface ControlDenial {
  status: number;
  body: Record<string, unknown>;
}

/** Returns null when the caller may move hardware, or the refusal to send back. */
export async function denyControl(req: Request): Promise<ControlDenial | null> {
  const role = await roleOf(req);
  if (role === 'admin') return null;
  return {
    status: 403,
    body: {
      error: 'ADMIN_ONLY',
      message: 'Only the society admin can operate this device. Residents and guards can watch the result live.',
      role,
    },
  };
}
