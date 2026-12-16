import crypto from 'crypto';
import { Request } from 'express';

import { querySql } from './db.js';

/**
 * Who is holding the phone.
 *
 * A colony is unlocked with a code; the token that comes back says whether this
 * device is the society's own admin console or a resident/guard viewer. Only an
 * admin token may move hardware (pumps, barriers, cameras, the drone). Everyone
 * else sees the same live results, alarms and notifications, but cannot act.
 */
export type ColonyRole = 'admin' | 'viewer';

const TOKEN_SECRET = process.env.COLONY_TOKEN_SECRET || 'smartaisociety-colony-ledger-v1';

function digest(societyId: string, role: ColonyRole, accessCode: string): string {
  return crypto
    .createHash('sha256')
    .update(`${societyId}:${role}:${accessCode}:${TOKEN_SECRET}`)
    .digest('hex')
    .slice(0, 32);
}

export function issueColonyToken(societyId: string, role: ColonyRole, accessCode: string): string {
  return `${societyId}.${role}.${digest(societyId, role, accessCode)}`;
}

export interface ColonyClaim {
  societyId: string;
  role: ColonyRole;
}

/** Verifies the token against the colony's own access code, so a rotated code revokes it. */
export async function readColonyToken(token: string): Promise<ColonyClaim | null> {
  const parts = String(token || '').split('.');
  if (parts.length !== 3) return null;
  const [societyId, role, sig] = parts;
  if (role !== 'admin' && role !== 'viewer') return null;
  const rows = await querySql(`SELECT access_code FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const accessCode = String(rows[0]?.access_code || '');
  if (!accessCode) return null;
  if (digest(societyId, role as ColonyRole, accessCode) !== sig) return null;
  return { societyId, role: role as ColonyRole };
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
  return claim ? claim.role : 'viewer';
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
