import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';

/**
 * Tenant lifecycle.
 *
 * A flat changes hands and the society is the one that has to keep the paper straight: the rent
 * agreement, the tenant's police verification, an NOC before the owner rents or sells, and a
 * move-in / move-out checklist with meter readings so the next occupant does not inherit a bill.
 *
 * This is the workflow Indian societies argue about most, and until now the app treated a tenant as
 * just another resident. Here it is a record with dates, so the gate and the panel can both answer
 * "is this flat's paperwork current" without a phone call to the secretary.
 *
 * Nothing here deletes a resident or a bill. It records status and flags, and the committee decides.
 */

export type AgreementStatus = 'active' | 'expired' | 'terminated' | 'pending';
export type VerificationStatus = 'valid' | 'expired' | 'pending' | 'rejected';
export type NocStatus = 'pending' | 'approved' | 'rejected';

export async function ensureTenancyLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS tenancy_agreements (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      tenant_name TEXT NOT NULL,
      tenant_phone TEXT DEFAULT '',
      tenant_email TEXT DEFAULT '',
      owner_name TEXT DEFAULT '',
      start_on TEXT NOT NULL,
      end_on TEXT NOT NULL,
      rent_inr REAL DEFAULT 0,
      deposit_inr REAL DEFAULT 0,
      doc_ref TEXT DEFAULT '',
      status TEXT DEFAULT 'active',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS tenant_verifications (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      tenant_name TEXT NOT NULL,
      police_station TEXT DEFAULT '',
      ref_no TEXT DEFAULT '',
      verified_on TEXT DEFAULT '',
      expires_on TEXT DEFAULT '',
      doc_ref TEXT DEFAULT '',
      status TEXT DEFAULT 'pending',
      note TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS tenancy_nocs (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      kind TEXT DEFAULT 'rent',
      requested_by TEXT DEFAULT '',
      reason TEXT DEFAULT '',
      fee_inr REAL DEFAULT 0,
      status TEXT DEFAULT 'pending',
      decided_by TEXT DEFAULT '',
      decided_at TEXT,
      note TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS tenancy_moves (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      kind TEXT DEFAULT 'in',
      on_date TEXT NOT NULL,
      person_name TEXT DEFAULT '',
      checklist_json TEXT DEFAULT '[]',
      meter_electric REAL DEFAULT 0,
      meter_water REAL DEFAULT 0,
      dues_clear INTEGER DEFAULT 0,
      note TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(
    `CREATE INDEX IF NOT EXISTS idx_tenancy_agreements_society ON tenancy_agreements(society_id, unit)`
  );
}

function addYear(dateIso: string, years: number): string {
  const d = new Date(dateIso);
  d.setFullYear(d.getFullYear() + years);
  return d.toISOString().slice(0, 10);
}

/** An agreement is expired the day after it ends, whether or not anyone marked it. */
function agreementState(row: Record<string, any>): AgreementStatus {
  const raw = String(row.status || 'active') as AgreementStatus;
  if (raw === 'terminated') return 'terminated';
  const end = String(row.end_on || '');
  if (end && end < new Date().toISOString().slice(0, 10)) return 'expired';
  return raw === 'pending' ? 'pending' : 'active';
}

function verificationState(row: Record<string, any>): VerificationStatus {
  const raw = String(row.status || 'pending') as VerificationStatus;
  if (raw === 'rejected') return 'rejected';
  const expires = String(row.expires_on || '');
  if (expires && expires < new Date().toISOString().slice(0, 10)) return 'expired';
  return raw;
}

export async function listAgreements(societyId: string): Promise<Record<string, unknown>[]> {
  const rows = (await querySql(
    `SELECT * FROM tenancy_agreements WHERE society_id = ? ORDER BY end_on DESC`,
    [societyId]
  )) as unknown as Record<string, any>[];
  return rows.map((row) => {
    const state = agreementState(row);
    if (state !== row.status && state !== 'pending') {
      // Keep the stored value honest so a later query does not have to re-derive it.
      executeSql(`UPDATE tenancy_agreements SET status = ? WHERE id = ?`, [state, row.id]).catch(() => undefined);
    }
    return { ...row, state };
  });
}

export async function addAgreement(
  societyId: string,
  input: {
    unit: string;
    tenantName: string;
    tenantPhone?: string;
    tenantEmail?: string;
    ownerName?: string;
    startOn?: string;
    endOn?: string;
    rent?: number;
    deposit?: number;
    docRef?: string;
  }
): Promise<{ ok: boolean; agreement?: Record<string, unknown>; error?: string }> {
  const unit = String(input.unit || '').trim().toUpperCase();
  const tenantName = String(input.tenantName || '').trim();
  if (!unit) return { ok: false, error: 'Flat number is required.' };
  if (!tenantName) return { ok: false, error: 'Tenant name is required.' };
  const startOn = String(input.startOn || new Date().toISOString().slice(0, 10));
  const endOn = String(input.endOn || addYear(startOn, 1));
  if (endOn <= startOn) return { ok: false, error: 'The agreement must end after it starts.' };

  const existing = await querySql(
    `SELECT id FROM tenancy_agreements WHERE society_id = ? AND UPPER(unit) = ? AND status = 'active' LIMIT 1`,
    [societyId, unit]
  );
  if (existing.length) {
    return { ok: false, error: `Flat ${unit} already has an active agreement. Terminate it first.` };
  }

  const id = `tag_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO tenancy_agreements (id, society_id, unit, tenant_name, tenant_phone, tenant_email, owner_name,
       start_on, end_on, rent_inr, deposit_inr, doc_ref, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?)`,
    [
      id,
      societyId,
      unit,
      tenantName,
      String(input.tenantPhone || ''),
      String(input.tenantEmail || ''),
      String(input.ownerName || ''),
      startOn,
      endOn,
      Number(input.rent || 0),
      Number(input.deposit || 0),
      String(input.docRef || ''),
      new Date().toISOString(),
    ]
  );
  const row = await querySql(`SELECT * FROM tenancy_agreements WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, agreement: { ...row[0], state: 'active' } };
}

export async function terminateAgreement(societyId: string, id: string, note?: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT id FROM tenancy_agreements WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, id]);
  if (!rows.length) return { ok: false, error: 'That agreement does not belong to this society.' };
  await executeSql(
    `UPDATE tenancy_agreements SET status = 'terminated', doc_ref = COALESCE(NULLIF(?, ''), doc_ref) WHERE id = ?`,
    [String(note || ''), id]
  );
  return { ok: true };
}

export async function listVerifications(societyId: string): Promise<Record<string, unknown>[]> {
  const rows = (await querySql(
    `SELECT * FROM tenant_verifications WHERE society_id = ? ORDER BY expires_on DESC`,
    [societyId]
  )) as unknown as Record<string, any>[];
  return rows.map((row) => ({ ...row, state: verificationState(row) }));
}

export async function addVerification(
  societyId: string,
  input: {
    unit: string;
    tenantName: string;
    policeStation?: string;
    refNo?: string;
    verifiedOn?: string;
    expiresOn?: string;
    docRef?: string;
    status?: VerificationStatus;
    note?: string;
  }
): Promise<{ ok: boolean; verification?: Record<string, unknown>; error?: string }> {
  const unit = String(input.unit || '').trim().toUpperCase();
  if (!unit) return { ok: false, error: 'Flat number is required.' };
  if (!String(input.tenantName || '').trim()) return { ok: false, error: 'Tenant name is required.' };
  const verifiedOn = String(input.verifiedOn || new Date().toISOString().slice(0, 10));
  const expiresOn = String(input.expiresOn || addYear(verifiedOn, 1));
  const status = (input.status || 'valid') as VerificationStatus;
  const id = `tvr_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO tenant_verifications (id, society_id, unit, tenant_name, police_station, ref_no, verified_on,
       expires_on, doc_ref, status, note, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      societyId,
      unit,
      String(input.tenantName || ''),
      String(input.policeStation || ''),
      String(input.refNo || ''),
      verifiedOn,
      expiresOn,
      String(input.docRef || ''),
      status,
      String(input.note || ''),
      new Date().toISOString(),
    ]
  );
  const row = await querySql(`SELECT * FROM tenant_verifications WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, verification: { ...row[0], state: verificationState(row[0]) } };
}

export async function listNocs(societyId: string): Promise<Record<string, unknown>[]> {
  return (await querySql(
    `SELECT * FROM tenancy_nocs WHERE society_id = ? ORDER BY created_at DESC LIMIT 100`,
    [societyId]
  )) as unknown as Record<string, unknown>[];
}

export async function requestNoc(
  societyId: string,
  input: { unit: string; kind?: string; requestedBy?: string; reason?: string; fee?: number }
): Promise<{ ok: boolean; noc?: Record<string, unknown>; error?: string }> {
  const unit = String(input.unit || '').trim().toUpperCase();
  if (!unit) return { ok: false, error: 'Flat number is required.' };
  const kind = String(input.kind || 'rent').toLowerCase();
  if (!['rent', 'sale', 'tenant', 'move'].includes(kind)) return { ok: false, error: 'Unknown NOC type.' };
  const open = await querySql(
    `SELECT id FROM tenancy_nocs WHERE society_id = ? AND UPPER(unit) = ? AND kind = ? AND status = 'pending' LIMIT 1`,
    [societyId, unit, kind]
  );
  if (open.length) return { ok: false, error: 'That NOC is already waiting for the committee.' };
  const id = `noc_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO tenancy_nocs (id, society_id, unit, kind, requested_by, reason, fee_inr, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, 'pending', ?)`,
    [
      id,
      societyId,
      unit,
      kind,
      String(input.requestedBy || ''),
      String(input.reason || ''),
      Number(input.fee || 0),
      new Date().toISOString(),
    ]
  );
  const row = await querySql(`SELECT * FROM tenancy_nocs WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, noc: row[0] };
}

export async function decideNoc(
  societyId: string,
  id: string,
  decision: 'approved' | 'rejected',
  input: { decidedBy?: string; note?: string }
): Promise<{ ok: boolean; error?: string; noc?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM tenancy_nocs WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, id]);
  if (!rows.length) return { ok: false, error: 'That NOC does not belong to this society.' };
  if (String(rows[0].status) !== 'pending') return { ok: false, error: 'This NOC has already been decided.' };
  if (!['approved', 'rejected'].includes(decision)) return { ok: false, error: 'Decision must be approved or rejected.' };
  await executeSql(
    `UPDATE tenancy_nocs SET status = ?, decided_by = ?, decided_at = ?, note = ? WHERE id = ?`,
    [decision, String(input.decidedBy || ''), new Date().toISOString(), String(input.note || ''), id]
  );
  const fresh = await querySql(`SELECT * FROM tenancy_nocs WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, noc: fresh[0] };
}

export async function listMoves(societyId: string): Promise<Record<string, unknown>[]> {
  const rows = (await querySql(
    `SELECT * FROM tenancy_moves WHERE society_id = ? ORDER BY on_date DESC LIMIT 100`,
    [societyId]
  )) as unknown as Record<string, any>[];
  return rows.map((row) => {
    let checklist: unknown[] = [];
    try {
      checklist = JSON.parse(String(row.checklist_json || '[]'));
    } catch {
      checklist = [];
    }
    return { ...row, checklist };
  });
}

/**
 * A move-in or move-out is only closed when the checklist is complete and the dues are clear, so a
 * flat cannot be handed over with an unpaid bill or a missing key.
 */
export async function recordMove(
  societyId: string,
  input: {
    unit: string;
    kind: 'in' | 'out';
    onDate?: string;
    personName?: string;
    checklist?: { item: string; done: boolean }[];
    meterElectric?: number;
    meterWater?: number;
    duesClear?: boolean;
    note?: string;
  }
): Promise<{ ok: boolean; move?: Record<string, unknown>; error?: string; warning?: string }> {
  const unit = String(input.unit || '').trim().toUpperCase();
  if (!unit) return { ok: false, error: 'Flat number is required.' };
  const kind = input.kind === 'out' ? 'out' : 'in';
  const onDate = String(input.onDate || new Date().toISOString().slice(0, 10));
  const defaultChecklist =
    kind === 'out'
      ? ['Keys handed over', 'Meter readings recorded', 'Dues cleared', 'Parking sticker returned', 'Gate pass closed']
      : ['Agreement copy filed', 'Police verification filed', 'Photo and ID captured', 'Gate pass issued'];
  const checklist = Array.isArray(input.checklist) && input.checklist.length
    ? input.checklist
    : defaultChecklist.map((item) => ({ item, done: false }));

  let duesClear = Boolean(input.duesClear);
  if (kind === 'out' && !duesClear) {
    const bills = (await querySql(
      `SELECT COUNT(*) AS n FROM utility_invoices WHERE society_id = ? AND UPPER(unit) = ? AND status != 'Paid'`,
      [societyId, unit]
    )) as unknown as Record<string, any>[];
    duesClear = Number(bills[0]?.n || 0) === 0;
  }

  const id = `tmv_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO tenancy_moves (id, society_id, unit, kind, on_date, person_name, checklist_json, meter_electric,
       meter_water, dues_clear, note, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      societyId,
      unit,
      kind,
      onDate,
      String(input.personName || ''),
      JSON.stringify(checklist),
      Number(input.meterElectric || 0),
      Number(input.meterWater || 0),
      duesClear ? 1 : 0,
      String(input.note || ''),
      new Date().toISOString(),
    ]
  );
  const pending = checklist.filter((item) => !item.done).length;
  const row = await querySql(`SELECT * FROM tenancy_moves WHERE id = ? LIMIT 1`, [id]);
  return {
    ok: true,
    move: { ...row[0], checklist },
    warning:
      kind === 'out' && !duesClear
        ? 'Dues are still open on this flat. The move-out is recorded but not cleared.'
        : pending
          ? `${pending} checklist item${pending === 1 ? '' : 's'} still open.`
          : '',
  };
}

/**
 * Per flat paperwork status. The guard terminal asks this for one flat, the panel asks for all of
 * them, and both get the same answer: is the agreement current, is the police verification valid.
 */
export async function unitCompliance(societyId: string, unit?: string): Promise<Record<string, unknown>[]> {
  const agreements = await listAgreements(societyId);
  const verifications = await listVerifications(societyId);
  const flats = (await querySql(
    `SELECT unit, resident_type, owner_name, phone FROM residents WHERE society_id = ?${unit ? ' AND UPPER(unit) = ?' : ''}`,
    unit ? [societyId, unit.toUpperCase()] : [societyId]
  )) as unknown as Record<string, any>[];

  // A flat can have an agreement without a residents row (an owner who rents out and is not enrolled),
  // so the union of both lists is what "the register" means.
  const known = new Set(flats.map((flat) => String(flat.unit || '').toUpperCase()));
  for (const agreement of agreements) {
    const key = String(agreement.unit || '').toUpperCase();
    if (!known.has(key) && (!unit || key === unit.toUpperCase())) {
      known.add(key);
      flats.push({ unit: key, resident_type: 'Tenant', owner_name: agreement.owner_name || '', phone: agreement.tenant_phone || '' });
    }
  }

  const out: Record<string, unknown>[] = [];
  for (const flat of flats) {
    const key = String(flat.unit || '').toUpperCase();
    const agreement = agreements.find((row) => String(row.unit || '').toUpperCase() === key);
    const verification = verifications.find((row) => String(row.unit || '').toUpperCase() === key);
    const isTenant = /tenant|rent/i.test(String(flat.resident_type || '')) || Boolean(agreement);
    const flags: string[] = [];
    if (isTenant && !agreement) flags.push('NO_AGREEMENT');
    if (agreement && String(agreement.state) === 'expired') flags.push('AGREEMENT_EXPIRED');
    if (isTenant && !verification) flags.push('NO_POLICE_VERIFICATION');
    if (verification && ['expired', 'rejected'].includes(String(verification.state))) flags.push('POLICE_VERIFICATION_INVALID');
    out.push({
      unit: flat.unit,
      resident_type: flat.resident_type,
      occupant: agreement?.tenant_name || flat.owner_name,
      is_tenant: isTenant,
      agreement: agreement
        ? {
            id: agreement.id,
            tenant: agreement.tenant_name,
            start_on: agreement.start_on,
            end_on: agreement.end_on,
            state: agreement.state,
            rent_inr: agreement.rent_inr,
          }
        : null,
      verification: verification
        ? { id: verification.id, expires_on: verification.expires_on, state: verification.state, ref_no: verification.ref_no }
        : null,
      flags,
      clear: flags.length === 0,
    });
  }
  return out;
}

/** A one line answer for the gate: may this flat's tenant be treated as current? */
export async function gateCheck(societyId: string, unit: string): Promise<{
  unit: string;
  allowed: boolean;
  reason: string;
  flags: string[];
}> {
  const rows = await unitCompliance(societyId, unit);
  const row = rows[0];
  if (!row) return { unit, allowed: true, reason: 'Flat not on the tenant register.', flags: [] };
  const flags = (row.flags as string[]) || [];
  const blocking = flags.filter((flag) => flag === 'AGREEMENT_EXPIRED' || flag === 'POLICE_VERIFICATION_INVALID');
  return {
    unit: String(row.unit || unit),
    allowed: blocking.length === 0,
    reason: blocking.length
      ? `Paperwork is not current: ${blocking.join(', ').replace(/_/g, ' ').toLowerCase()}.`
      : flags.length
        ? `Paperwork is pending: ${flags.join(', ').replace(/_/g, ' ').toLowerCase()}.`
        : 'Agreement and police verification are current.',
    flags,
  };
}

/** The panel's top strip: how much paperwork is out of date right now. */
export async function tenancySummary(societyId: string): Promise<{
  flats: number;
  tenants: number;
  active_agreements: number;
  expired_agreements: number;
  verifications_valid: number;
  verifications_expired: number;
  nocs_pending: number;
  moves_pending: number;
  expiring_30d: { unit: string; what: string; on: string }[];
}> {
  const rows = await unitCompliance(societyId);
  const agreements = await listAgreements(societyId);
  const verifications = await listVerifications(societyId);
  const nocs = await listNocs(societyId);
  const moves = await listMoves(societyId);
  const soon = new Date(Date.now() + 30 * 24 * 3600 * 1000).toISOString().slice(0, 10);
  const today = new Date().toISOString().slice(0, 10);
  const expiring: { unit: string; what: string; on: string }[] = [];
  for (const agreement of agreements) {
    const end = String(agreement.end_on || '');
    if (end >= today && end <= soon) expiring.push({ unit: String(agreement.unit), what: 'agreement ends', on: end });
  }
  for (const verification of verifications) {
    const end = String(verification.expires_on || '');
    if (end >= today && end <= soon) expiring.push({ unit: String(verification.unit), what: 'verification expires', on: end });
  }
  return {
    flats: rows.length,
    tenants: rows.filter((row) => row.is_tenant).length,
    active_agreements: agreements.filter((row) => row.state === 'active').length,
    expired_agreements: agreements.filter((row) => row.state === 'expired').length,
    verifications_valid: verifications.filter((row) => row.state === 'valid').length,
    verifications_expired: verifications.filter((row) => row.state === 'expired').length,
    nocs_pending: nocs.filter((row) => row.status === 'pending').length,
    moves_pending: moves.filter((row) => Number(row.dues_clear) === 0).length,
    expiring_30d: expiring.sort((a, b) => a.on.localeCompare(b.on)).slice(0, 12),
  };
}
