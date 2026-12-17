import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { notifyColony } from './incidents.js';

/**
 * The daily work of a gated society: the people who come in, the cars that park, the parcels at the
 * gate, the papers a flat must keep, and the maintenance contracts that quietly lapse.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro" - this is the daily-ops half of that list.
 * Each piece carries the check that makes it worth having, not just a table:
 *
 *   - Domestic staff passes: a pass whose police verification has lapsed is refused at the gate, so
 *     the register cannot be gamed by an old sticker.
 *   - Vehicles: a parking slot cannot be handed to two flats at once.
 *   - Parcels: the gate releases a parcel only against the OTP the resident can see.
 *   - Document vault: tenant NOC and licences carry an expiry, and the committee is told before it
 *     lapses rather than after.
 *   - AMC: contracts are watched by end date so the lift does not stop on the day the contract ended.
 *   - Camera health: a camera that has not reported in is called out, because a camera that is off
 *     is the same as no camera.
 */

export async function ensureOpsLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS staff_passes (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      name TEXT NOT NULL,
      staff_role TEXT,
      phone TEXT,
      works_for TEXT,
      photo_ref TEXT,
      id_proof_type TEXT,
      id_proof_number TEXT,
      police_verification_ref TEXT,
      pv_expires_on TEXT,
      valid_to TEXT,
      status TEXT DEFAULT 'ACTIVE',
      token TEXT UNIQUE,
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS staff_entries (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      pass_id TEXT,
      staff_name TEXT,
      direction TEXT,
      allowed INTEGER,
      reason TEXT,
      gate TEXT,
      at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS vehicles (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT,
      kind TEXT,
      reg_no TEXT,
      make_model TEXT,
      colour TEXT,
      parking_slot TEXT,
      fastag_ref TEXT,
      status TEXT DEFAULT 'ACTIVE',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS parcels (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      courier TEXT,
      awb TEXT,
      received_at TEXT,
      otp TEXT,
      collected_at TEXT,
      collected_by TEXT,
      guard_name TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS document_vault (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT,
      kind TEXT,
      title TEXT,
      file_ref TEXT,
      sha256 TEXT,
      expires_on TEXT,
      uploaded_by TEXT,
      verified INTEGER DEFAULT 0,
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS amc_contracts (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      asset TEXT NOT NULL,
      vendor TEXT,
      contract_ref TEXT,
      amount_inr REAL,
      starts_on TEXT,
      ends_on TEXT,
      reminder_days INTEGER DEFAULT 30,
      status TEXT DEFAULT 'ACTIVE',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS camera_health (
      society_id TEXT NOT NULL,
      camera_id TEXT NOT NULL,
      label TEXT,
      last_seen_at TEXT,
      state TEXT DEFAULT 'ONLINE',
      PRIMARY KEY (society_id, camera_id)
    )
  `);
}

const id = (prefix: string) => `${prefix}_${crypto.randomBytes(5).toString('hex')}`;
const now = () => new Date().toISOString();
const day = 86400000;

/* ------------------------------------------------------------- domestic staff */

export interface StaffPass {
  id: string;
  name: string;
  staff_role: string;
  works_for: string;
  police_verification_ref: string;
  pv_expires_on: string;
  valid_to: string;
  status: string;
  token: string;
  effective_status: string;
  gate_allowed: boolean;
  reason: string;
  days_left: number | null;
}

/** A pass is only as good as its police verification. This is the check the gate runs. */
export function passState(pass: Record<string, unknown>, today = new Date()): { status: string; allowed: boolean; reason: string; daysLeft: number | null } {
  const blocked = String(pass.status || 'ACTIVE').toUpperCase();
  if (blocked === 'BLOCKED') return { status: 'BLOCKED', allowed: false, reason: 'This pass was blocked by the committee.', daysLeft: null };
  const pv = pass.pv_expires_on ? new Date(String(pass.pv_expires_on)) : null;
  const validTo = pass.valid_to ? new Date(String(pass.valid_to)) : null;
  const daysLeft = pv ? Math.ceil((pv.getTime() - today.getTime()) / day) : null;
  if (!String(pass.police_verification_ref || '').trim()) {
    return { status: 'NO_POLICE_VERIFICATION', allowed: false, reason: 'No police verification on file. The pass cannot open the gate.', daysLeft };
  }
  if (pv && pv.getTime() < today.getTime()) {
    return { status: 'PV_EXPIRED', allowed: false, reason: `Police verification expired on ${String(pass.pv_expires_on).slice(0, 10)}.`, daysLeft };
  }
  if (validTo && validTo.getTime() < today.getTime()) {
    return { status: 'PASS_EXPIRED', allowed: false, reason: 'The pass itself has expired.', daysLeft };
  }
  return { status: 'ACTIVE', allowed: true, reason: 'Verification current.', daysLeft };
}

export async function createStaffPass(
  societyId: string,
  input: {
    name: string;
    staff_role?: string;
    phone?: string;
    works_for?: string;
    photo_ref?: string;
    id_proof_type?: string;
    id_proof_number?: string;
    police_verification_ref?: string;
    pv_expires_on?: string;
    valid_to?: string;
  }
): Promise<{ ok: boolean; error?: string; pass?: StaffPass }> {
  if (!String(input.name || '').trim()) return { ok: false, error: 'A name is required for a staff pass.' };
  const passId = id('stf');
  const token = crypto.randomBytes(6).toString('hex').toUpperCase();
  await executeSql(
    `INSERT INTO staff_passes (id, society_id, name, staff_role, phone, works_for, photo_ref, id_proof_type, id_proof_number,
       police_verification_ref, pv_expires_on, valid_to, status, token, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?, ?)`,
    [
      passId,
      societyId,
      String(input.name).trim(),
      String(input.staff_role || 'MAID').toUpperCase(),
      String(input.phone || ''),
      String(input.works_for || ''),
      String(input.photo_ref || ''),
      String(input.id_proof_type || 'AADHAAR'),
      String(input.id_proof_number || ''),
      String(input.police_verification_ref || ''),
      String(input.pv_expires_on || ''),
      String(input.valid_to || ''),
      token,
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM staff_passes WHERE id = ? LIMIT 1`, [passId]);
  return { ok: true, pass: decoratePass(rows[0]) };
}

function decoratePass(row: Record<string, unknown> | undefined): StaffPass {
  const state = passState(row || {});
  return {
    id: String(row?.id || ''),
    name: String(row?.name || ''),
    staff_role: String(row?.staff_role || ''),
    works_for: String(row?.works_for || ''),
    police_verification_ref: String(row?.police_verification_ref || ''),
    pv_expires_on: String(row?.pv_expires_on || ''),
    valid_to: String(row?.valid_to || ''),
    status: String(row?.status || 'ACTIVE'),
    token: String(row?.token || ''),
    effective_status: state.status,
    gate_allowed: state.allowed,
    reason: state.reason,
    days_left: state.daysLeft,
  };
}

export async function listStaffPasses(societyId: string): Promise<StaffPass[]> {
  const rows = await querySql(`SELECT * FROM staff_passes WHERE society_id = ? ORDER BY created_at DESC LIMIT 200`, [societyId]);
  return rows.map(decoratePass);
}

/**
 * What the guard's phone does at the gate: scan the pass, get allow or deny with a reason, and the
 * attempt is written down either way. A denied entry is exactly the record the committee needs.
 */
export async function scanStaffPass(
  societyId: string,
  tokenOrId: string,
  direction = 'IN',
  gate = 'Gate 01'
): Promise<{ ok: boolean; allowed: boolean; error?: string; name?: string; reason?: string; status?: string }> {
  const rows = await querySql(
    `SELECT * FROM staff_passes WHERE society_id = ? AND (token = ? OR id = ?) LIMIT 1`,
    [societyId, String(tokenOrId).toUpperCase(), String(tokenOrId)]
  );
  const pass = rows[0];
  if (!pass) return { ok: false, allowed: false, error: 'no such pass' };
  const state = passState(pass);
  await executeSql(
    `INSERT INTO staff_entries (id, society_id, pass_id, staff_name, direction, allowed, reason, gate, at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [id('sen'), societyId, String(pass.id), String(pass.name), direction, state.allowed ? 1 : 0, state.reason, gate, now()]
  );
  if (!state.allowed) {
    await notifyColony(societyId, {
      kind: 'STAFF_DENIED',
      severity: 'HIGH',
      title: `${String(pass.name)} refused at ${gate}`,
      body: state.reason,
      source: 'staff-pass',
      audience: 'committee',
    });
  }
  return { ok: true, allowed: state.allowed, name: String(pass.name), reason: state.reason, status: state.status };
}

export async function staffEntryLog(societyId: string, limit = 60): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM staff_entries WHERE society_id = ? ORDER BY at DESC LIMIT ?`, [societyId, limit]);
}

/* ------------------------------------------------------------------ vehicles */

/** Indian registration marks: state code, RTO digits, series, number. BH series allowed. */
export function registrationLooksValid(value: string): boolean {
  const clean = String(value || '').toUpperCase().replace(/[\s-]/g, '');
  return /^[A-Z]{2}\d{1,2}[A-Z]{0,3}\d{4}$/.test(clean) || /^\d{2}BH\d{4}[A-Z]{1,2}$/.test(clean);
}

export async function addVehicle(
  societyId: string,
  input: {
    unit: string;
    kind?: string;
    reg_no: string;
    make_model?: string;
    colour?: string;
    parking_slot?: string;
    fastag_ref?: string;
  }
): Promise<{ ok: boolean; error?: string; vehicle?: Record<string, unknown> }> {
  const regNo = String(input.reg_no || '').toUpperCase().replace(/[\s-]/g, '');
  if (!registrationLooksValid(regNo)) return { ok: false, error: 'That is not a valid Indian registration number (e.g. KA 01 AB 1234).' };
  const slot = String(input.parking_slot || '').trim().toUpperCase();
  if (slot) {
    const taken = await querySql(
      `SELECT unit, reg_no FROM vehicles WHERE society_id = ? AND UPPER(parking_slot) = ? AND status = 'ACTIVE' LIMIT 1`,
      [societyId, slot]
    );
    if (taken[0]) {
      return { ok: false, error: `Parking ${slot} already belongs to ${String(taken[0].unit)} (${String(taken[0].reg_no)}).` };
    }
  }
  const dup = await querySql(`SELECT unit FROM vehicles WHERE society_id = ? AND reg_no = ? AND status = 'ACTIVE' LIMIT 1`, [
    societyId,
    regNo,
  ]);
  if (dup[0]) return { ok: false, error: `${regNo} is already registered to ${String(dup[0].unit)}.` };
  const vehicleId = id('veh');
  await executeSql(
    `INSERT INTO vehicles (id, society_id, unit, kind, reg_no, make_model, colour, parking_slot, fastag_ref, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?)`,
    [
      vehicleId,
      societyId,
      String(input.unit || '').toUpperCase(),
      String(input.kind || 'CAR').toUpperCase(),
      regNo,
      String(input.make_model || ''),
      String(input.colour || ''),
      slot,
      String(input.fastag_ref || ''),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM vehicles WHERE id = ? LIMIT 1`, [vehicleId]);
  return { ok: true, vehicle: rows[0] };
}

export async function listVehicles(societyId: string): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM vehicles WHERE society_id = ? ORDER BY unit, reg_no LIMIT 300`, [societyId]);
}

/* ------------------------------------------------------------------- parcels */

/** A parcel is released only against the OTP the resident can see in the app. */
export async function receiveParcel(
  societyId: string,
  input: { unit: string; courier?: string; awb?: string; guard_name?: string }
): Promise<{ ok: boolean; error?: string; parcel?: Record<string, unknown> }> {
  const unit = String(input.unit || '').toUpperCase().trim();
  if (!unit) return { ok: false, error: 'Which flat is this parcel for?' };
  const otp = String(crypto.randomInt(1000, 9999));
  const parcelId = id('pcl');
  await executeSql(
    `INSERT INTO parcels (id, society_id, unit, courier, awb, received_at, otp, collected_at, collected_by, guard_name)
     VALUES (?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?)`,
    [parcelId, societyId, unit, String(input.courier || ''), String(input.awb || ''), now(), otp, String(input.guard_name || '')]
  );
  await notifyColony(societyId, {
    kind: 'PARCEL_AT_GATE',
    severity: 'INFO',
    title: `Parcel for ${unit} at the gate`,
    body: `${String(input.courier || 'Courier')} parcel is with the guard. Share the code to collect.`,
    source: 'parcel-desk',
    audience: 'all',
  });
  const rows = await querySql(`SELECT * FROM parcels WHERE id = ? LIMIT 1`, [parcelId]);
  return { ok: true, parcel: rows[0] };
}

export async function collectParcel(
  societyId: string,
  parcelId: string,
  otp: string,
  collectedBy?: string
): Promise<{ ok: boolean; error?: string; parcel?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM parcels WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, parcelId]);
  const parcel = rows[0];
  if (!parcel) return { ok: false, error: 'parcel not found' };
  if (parcel.collected_at) return { ok: false, error: 'this parcel was already collected' };
  if (String(parcel.otp) !== String(otp || '').trim()) return { ok: false, error: 'wrong code, the parcel stays with the guard' };
  await executeSql(`UPDATE parcels SET collected_at = ?, collected_by = ? WHERE id = ?`, [
    now(),
    String(collectedBy || String(parcel.unit)),
    parcelId,
  ]);
  const updated = await querySql(`SELECT * FROM parcels WHERE id = ? LIMIT 1`, [parcelId]);
  return { ok: true, parcel: updated[0] };
}

export async function listParcels(societyId: string, pendingOnly = true): Promise<Record<string, unknown>[]> {
  const where = pendingOnly ? 'AND collected_at IS NULL' : '';
  return await querySql(`SELECT * FROM parcels WHERE society_id = ? ${where} ORDER BY received_at DESC LIMIT 100`, [societyId]);
}

/* -------------------------------------------------------------- document vault */

export async function storeDocument(
  societyId: string,
  input: {
    unit?: string;
    kind?: string;
    title: string;
    file_ref?: string;
    content?: string;
    expires_on?: string;
    uploaded_by?: string;
  }
): Promise<{ ok: boolean; error?: string; document?: Record<string, unknown> }> {
  if (!String(input.title || '').trim()) return { ok: false, error: 'A title is required.' };
  const docId = id('doc');
  const digest = input.content
    ? crypto.createHash('sha256').update(String(input.content)).digest('hex')
    : '';
  await executeSql(
    `INSERT INTO document_vault (id, society_id, unit, kind, title, file_ref, sha256, expires_on, uploaded_by, verified, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`,
    [
      docId,
      societyId,
      String(input.unit || '').toUpperCase(),
      String(input.kind || 'TENANT_NOC').toUpperCase(),
      String(input.title).trim(),
      String(input.file_ref || ''),
      digest,
      String(input.expires_on || ''),
      String(input.uploaded_by || ''),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM document_vault WHERE id = ? LIMIT 1`, [docId]);
  return { ok: true, document: rows[0] };
}

export async function listDocuments(societyId: string, unit?: string): Promise<Record<string, unknown>[]> {
  if (unit) {
    return await querySql(`SELECT * FROM document_vault WHERE society_id = ? AND UPPER(unit) = UPPER(?) ORDER BY created_at DESC LIMIT 100`, [
      societyId,
      unit,
    ]);
  }
  return await querySql(`SELECT * FROM document_vault WHERE society_id = ? ORDER BY created_at DESC LIMIT 200`, [societyId]);
}

/** Papers that lapse quietly are the ones that cost a society a fine. */
export async function expiringDocuments(societyId: string, withinDays = 45): Promise<Record<string, unknown>[]> {
  const limit = new Date(Date.now() + withinDays * day).toISOString().slice(0, 10);
  return await querySql(
    `SELECT * FROM document_vault WHERE society_id = ? AND expires_on != '' AND expires_on <= ? ORDER BY expires_on`,
    [societyId, limit]
  );
}

/* ---------------------------------------------------------------------- AMC */

export async function addAmc(
  societyId: string,
  input: { asset: string; vendor?: string; contract_ref?: string; amount_inr?: number; starts_on?: string; ends_on: string; reminder_days?: number }
): Promise<{ ok: boolean; error?: string; contract?: Record<string, unknown> }> {
  if (!String(input.asset || '').trim()) return { ok: false, error: 'Which asset is this contract for?' };
  if (!String(input.ends_on || '').trim()) return { ok: false, error: 'An end date is needed to watch the contract.' };
  const amcId = id('amc');
  await executeSql(
    `INSERT INTO amc_contracts (id, society_id, asset, vendor, contract_ref, amount_inr, starts_on, ends_on, reminder_days, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?)`,
    [
      amcId,
      societyId,
      String(input.asset).trim().toUpperCase(),
      String(input.vendor || ''),
      String(input.contract_ref || ''),
      Number(input.amount_inr || 0),
      String(input.starts_on || ''),
      String(input.ends_on),
      Number(input.reminder_days ?? 30),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM amc_contracts WHERE id = ? LIMIT 1`, [amcId]);
  return { ok: true, contract: rows[0] };
}

export async function amcWatch(societyId: string, today = new Date()): Promise<{
  contracts: Record<string, unknown>[];
  due: { id: string; asset: string; vendor: string; ends_on: string; days_left: number; overdue: boolean }[];
}> {
  const rows = await querySql(`SELECT * FROM amc_contracts WHERE society_id = ? AND status = 'ACTIVE' ORDER BY ends_on`, [societyId]);
  const due = rows
    .filter((r) => r.ends_on)
    .map((r) => {
      const daysLeft = Math.ceil((new Date(String(r.ends_on)).getTime() - today.getTime()) / day);
      return {
        id: String(r.id),
        asset: String(r.asset || ''),
        vendor: String(r.vendor || ''),
        ends_on: String(r.ends_on),
        days_left: daysLeft,
        overdue: daysLeft < 0,
      };
    })
    .filter((r) => r.days_left <= Number(rows.find((x) => String(x.id) === r.id)?.reminder_days || 30));
  return { contracts: rows, due };
}

/* ------------------------------------------------------------ camera health */

export async function heartbeatCamera(societyId: string, cameraId: string, label?: string): Promise<void> {
  const existing = await querySql(`SELECT camera_id FROM camera_health WHERE society_id = ? AND camera_id = ? LIMIT 1`, [
    societyId,
    cameraId,
  ]);
  if (existing[0]) {
    await executeSql(`UPDATE camera_health SET last_seen_at = ?, state = 'ONLINE', label = COALESCE(?, label) WHERE society_id = ? AND camera_id = ?`, [
      now(),
      label || null,
      societyId,
      cameraId,
    ]);
  } else {
    await executeSql(`INSERT INTO camera_health (society_id, camera_id, label, last_seen_at, state) VALUES (?, ?, ?, ?, 'ONLINE')`, [
      societyId,
      cameraId,
      String(label || cameraId),
      now(),
    ]);
  }
}

/** A camera that stopped reporting is an alarm, not a dashboard colour. */
export async function camerasOffline(societyId: string, minutes = 5, nowMs = Date.now()): Promise<{ camera_id: string; label: string; minutes_silent: number }[]> {
  const rows = await querySql(`SELECT * FROM camera_health WHERE society_id = ?`, [societyId]);
  const out: { camera_id: string; label: string; minutes_silent: number }[] = [];
  for (const r of rows) {
    const last = r.last_seen_at ? new Date(String(r.last_seen_at)).getTime() : 0;
    const silent = Math.floor((nowMs - last) / 60000);
    if (silent >= minutes) {
      out.push({ camera_id: String(r.camera_id), label: String(r.label || r.camera_id), minutes_silent: silent });
      if (String(r.state) !== 'OFFLINE') {
        await executeSql(`UPDATE camera_health SET state = 'OFFLINE' WHERE society_id = ? AND camera_id = ?`, [societyId, String(r.camera_id)]);
        await notifyColony(societyId, {
          kind: 'CAMERA_OFFLINE',
          severity: 'HIGH',
          title: `${String(r.label || r.camera_id)} is not reporting`,
          body: `No heartbeat for ${silent} minutes. Send a guard to look at the camera, do not assume it is only the network.`,
          source: 'camera-health',
          audience: 'committee',
        });
      }
    }
  }
  return out;
}
