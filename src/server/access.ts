import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { ColonyRole, issueColonyToken } from './authority.js';
import { signatureOfDataUrl } from './face.js';

/**
 * Colony credentials and unit bills.
 *
 * OWNER 17 Dec 2026, the flow he described:
 *   splash -> language -> society code (given at purchase) -> "are you admin?" -> yes: admin code
 *   -> no: the ID the ADMIN issued at enrolment. "ye admin ab guard enrollment, resident enrolment
 *   krega unka room number, photo, id proof le kr uske baad unko id dega ussi id se wo resident or
 *   guard login kr paayega. hr resident ka apna unique id hoga aur guard ka v."
 *
 * So a resident and a guard no longer join with the colony code alone: the admin enrols them with
 * their room number, photo and ID proof, and the society issues a unique login ID plus a PIN. That
 * is what makes "resident ka apna" real - before this, anyone with the colony code could open a
 * resident session.
 */

const PIN_ROUNDS = 1; // a 4-digit PIN is a door key, not a password: the token is what protects the session

function hashCode(societyId: string, loginId: string, pin: string): string {
  return crypto
    .createHash('sha256')
    .update(`${societyId}:${loginId}:${pin}:${process.env.COLONY_TOKEN_SECRET || 'smartaisociety-colony-ledger-v1'}`)
    .digest('hex')
    .slice(0, 40);
}

export interface CredentialRow {
  id: string;
  society_id: string;
  role: string;
  subject_id: string;
  unit: string;
  name: string;
  phone: string;
  login_id: string;
  pin_hash: string;
  photo_url: string;
  id_proof_url: string;
  status: string;
  issued_at: string;
}

/** Tables this module owns. Called once at boot next to the other ensure* functions. */
export async function ensureAccessLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_credentials (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      role TEXT NOT NULL,
      subject_id TEXT NOT NULL,
      unit TEXT DEFAULT '',
      name TEXT NOT NULL,
      phone TEXT DEFAULT '',
      login_id TEXT NOT NULL,
      pin_hash TEXT NOT NULL,
      photo_url TEXT,
      id_proof_url TEXT,
      status TEXT DEFAULT 'active',
      issued_at TEXT DEFAULT CURRENT_TIMESTAMP,
      issued_by TEXT
    )
  `);
  await executeSql(`CREATE UNIQUE INDEX IF NOT EXISTS idx_colony_credentials_login ON colony_credentials (society_id, login_id)`);

  /**
   * One row per bill a flat has to pay, whatever its kind. utility_invoices keeps the maintenance /
   * electricity / water trio it has always had; this table carries the rest the owner listed
   * (housing tax, gas, fastag, challan) and any future one, so the resident sees a single list.
   */
  await executeSql(`
    CREATE TABLE IF NOT EXISTS unit_bills (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      resident_name TEXT,
      bill_type TEXT NOT NULL,
      provider TEXT,
      reference TEXT,
      amount REAL NOT NULL,
      due_date TEXT,
      status TEXT DEFAULT 'Pending',
      paid_at TEXT,
      payment_method TEXT,
      transaction_id TEXT,
      receipt_hash TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
}

/** BILLS the owner named, with the label the app shows. */
export const BILL_TYPES: Record<string, string> = {
  maintenance: 'Maintenance',
  electricity: 'Electricity',
  water: 'Water',
  gas: 'Gas',
  housing_tax: 'Housing tax',
  fastag: 'FASTag',
  challan: 'Traffic challan',
};

function randomDigits(n: number): string {
  let out = '';
  while (out.length < n) out += String(crypto.randomInt(0, 10));
  return out;
}

/** A resident's ID is their flat (B-101 -> NYC-B101) and a guard's is GRD; both get a 4-digit tail. */
export function makeLoginId(role: ColonyRole, colonyCode: string, unit: string): string {
  const code = String(colonyCode || 'COL')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 4) || 'COL';
  const tag = role === 'guard'
    ? 'GRD'
    : String(unit || 'RES').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6) || 'RES';
  return `${code}-${tag}-${randomDigits(4)}`;
}

export interface IssuedCredential {
  id: string;
  login_id: string;
  pin: string;
  role: ColonyRole;
  unit: string;
  name: string;
}

/**
 * Issues (or re-issues) the ID a resident or a guard signs in with. The PIN is returned once,
 * in this response only; the row keeps a hash.
 */
/** Signature of the enrolment photo, so the guard's live capture can be compared with it. */
function faceSignatureJson(dataUrl: string): string | null {
  const signature = signatureOfDataUrl(dataUrl);
  return signature ? JSON.stringify(signature) : null;
}

export async function issueCredential(input: {
  societyId: string;
  colonyCode: string;
  role: ColonyRole;
  subjectId: string;
  unit?: string;
  name: string;
  phone?: string;
  photoUrl?: string;
  idProofUrl?: string;
  /** PNG thumbnail of the face, used for the guard's vigilance match. */
  photoPng?: string;
  issuedBy?: string;
  existingId?: string;
}): Promise<IssuedCredential> {
  const pin = randomDigits(4);
  const loginId = input.existingId || makeLoginId(input.role, input.colonyCode, input.unit || '');
  const id = `cred_${crypto.randomBytes(8).toString('hex')}`;
  await executeSql(
    `INSERT INTO colony_credentials (id, society_id, role, subject_id, unit, name, phone, login_id, pin_hash, photo_url, id_proof_url, face_png, status, issued_by)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?)`,
    [
      id,
      input.societyId,
      input.role,
      input.subjectId,
      input.unit || '',
      input.name,
      input.phone || '',
      loginId,
      hashCode(input.societyId, loginId, pin),
      input.photoUrl || null,
      input.idProofUrl || null,
      input.photoPng ? faceSignatureJson(input.photoPng) : null,
      input.issuedBy || 'admin',
    ]
  );
  return { id, login_id: loginId, pin, role: input.role, unit: input.unit || '', name: input.name };
}

/** New PIN for an existing ID (the admin's "I forgot / reissue" button). */
export async function reissuePin(societyId: string, credentialId: string): Promise<{ login_id: string; pin: string } | null> {
  const rows = await querySql(`SELECT * FROM colony_credentials WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, credentialId]);
  const row = rows[0] as unknown as CredentialRow | undefined;
  if (!row) return null;
  const pin = randomDigits(4);
  await executeSql(`UPDATE colony_credentials SET pin_hash = ?, status = 'active' WHERE id = ?`, [
    hashCode(societyId, row.login_id, pin),
    credentialId,
  ]);
  return { login_id: row.login_id, pin };
}

export interface LoginResult {
  ok: boolean;
  error?: string;
  role?: ColonyRole;
  unit?: string;
  name?: string;
  subjectId?: string;
  credential?: CredentialRow;
}

/**
 * Sign-in with an issued ID + PIN. The colony code is still required, so an ID from one society
 * cannot open another.
 */
export async function loginWithIssuedId(colonyId: string, loginId: string, pin: string): Promise<LoginResult> {
  const wanted = String(loginId || '').trim().toUpperCase();
  const given = String(pin || '').trim();
  if (!wanted || given.length < 4) return { ok: false, error: 'ID_AND_PIN_REQUIRED' };
  const rows = await querySql(
    `SELECT * FROM colony_credentials WHERE society_id = ? AND UPPER(login_id) = ? LIMIT 1`,
    [colonyId, wanted]
  );
  const row = rows[0] as unknown as CredentialRow | undefined;
  if (!row) return { ok: false, error: 'ID_NOT_FOUND' };
  if (String(row.status || '') !== 'active') return { ok: false, error: 'ID_SUSPENDED' };
  if (hashCode(colonyId, row.login_id, given) !== row.pin_hash) return { ok: false, error: 'PIN_WRONG' };
  const role = (row.role === 'guard' ? 'guard' : 'resident') as ColonyRole;
  return { ok: true, role, unit: row.unit || '', name: row.name, subjectId: row.subject_id, credential: row };
}

/** The token a guard or a resident gets once their issued ID checks out. */
export function tokenForLogin(societyId: string, accessCode: string, role: ColonyRole, unit: string): string {
  return issueColonyToken(societyId, role, accessCode, role === 'resident' ? unit : '');
}

export interface BillRow {
  id: string;
  bill_type: string;
  label: string;
  amount: number;
  due_date: string;
  status: string;
  source: 'utility' | 'unit';
  reference?: string;
  provider?: string;
  paid_at?: string;
  resident_name?: string;
}

/**
 * Every bill for one flat, from both tables, in the one list the resident pays from.
 */
export async function billsForUnit(societyId: string, unit: string): Promise<BillRow[]> {
  const invoices = await querySql(
    `SELECT * FROM utility_invoices WHERE society_id = ? AND UPPER(unit) = ? ORDER BY due_date DESC`,
    [societyId, String(unit || '').toUpperCase()]
  );
  const out: BillRow[] = [];
  for (const inv of invoices) {
    const parts: [string, number][] = [
      ['maintenance', Number(inv.society_maintenance_amount || 0)],
      ['electricity', Number(inv.electricity_dg_amount || 0)],
      ['water', Number(inv.water_utility_amount || 0)],
    ];
    for (const [type, amount] of parts) {
      if (amount <= 0) continue;
      out.push({
        id: `${inv.id}:${type}`,
        bill_type: type,
        label: BILL_TYPES[type] || type,
        amount,
        due_date: String(inv.due_date || ''),
        status: String(inv.status || 'Pending'),
        source: 'utility',
        reference: String(inv.billing_period || ''),
        paid_at: inv.paid_at ? String(inv.paid_at) : undefined,
        resident_name: String(inv.resident_name || ''),
      });
    }
  }
  const bills = await querySql(
    `SELECT * FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ? ORDER BY due_date DESC`,
    [societyId, String(unit || '').toUpperCase()]
  );
  for (const b of bills) {
    out.push({
      id: String(b.id),
      bill_type: String(b.bill_type || 'other'),
      label: BILL_TYPES[String(b.bill_type)] || String(b.bill_type || 'Bill'),
      amount: Number(b.amount || 0),
      due_date: String(b.due_date || ''),
      status: String(b.status || 'Pending'),
      source: 'unit',
      reference: String(b.reference || ''),
      provider: String(b.provider || ''),
      paid_at: b.paid_at ? String(b.paid_at) : undefined,
      resident_name: String(b.resident_name || ''),
    });
  }
  // Unpaid first, then the nearest due date.
  return out.sort((a, b) => {
    if (a.status !== b.status) return a.status === 'Pending' ? -1 : 1;
    return String(a.due_date).localeCompare(String(b.due_date));
  });
}

/** Marks one bill paid. `id` is `invoiceId:type` for the utility trio, or the unit_bills id. */
export async function payBill(
  societyId: string,
  id: string,
  method: string
): Promise<{ ok: boolean; error?: string; transactionId?: string; receiptHash?: string }> {
  const txId = `TXN${Date.now().toString(36).toUpperCase()}`;
  const receiptHash = crypto.createHash('sha256').update(`${societyId}:${id}:${txId}`).digest('hex').slice(0, 24);
  const now = new Date().toISOString();
  if (id.includes(':')) {
    const [invoiceId, type] = id.split(':');
    const column = type === 'electricity' ? 'electricity_dg_amount' : type === 'water' ? 'water_utility_amount' : 'society_maintenance_amount';
    const rows = await querySql(`SELECT * FROM utility_invoices WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, invoiceId]);
    const inv = rows[0];
    if (!inv) return { ok: false, error: 'BILL_NOT_FOUND' };
    const amount = Number(inv[column] || 0);
    const remaining = Math.max(0, Number(inv.total_amount || 0) - amount);
    await executeSql(
      `UPDATE utility_invoices SET ${column} = 0, total_amount = ?, status = ?, paid_at = ?, payment_method = ?, transaction_id = ?, receipt_hash = ? WHERE id = ?`,
      [remaining, remaining <= 0 ? 'Paid' : 'Partially Paid', now, method, txId, receiptHash, invoiceId]
    );
    return { ok: true, transactionId: txId, receiptHash };
  }
  const rows = await querySql(`SELECT * FROM unit_bills WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, id]);
  if (!rows[0]) return { ok: false, error: 'BILL_NOT_FOUND' };
  await executeSql(
    `UPDATE unit_bills SET status = 'Paid', paid_at = ?, payment_method = ?, transaction_id = ?, receipt_hash = ? WHERE id = ?`,
    [now, method, txId, receiptHash, id]
  );
  return { ok: true, transactionId: txId, receiptHash };
}

/** Admin creates a bill of any of the named kinds for one flat. */
export async function createUnitBill(input: {
  societyId: string;
  unit: string;
  residentName?: string;
  billType: string;
  amount: number;
  dueDate?: string;
  provider?: string;
  reference?: string;
}): Promise<{ id: string }> {
  const id = `bill_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO unit_bills (id, society_id, unit, resident_name, bill_type, provider, reference, amount, due_date, status)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'Pending')`,
    [
      id,
      input.societyId,
      String(input.unit || '').toUpperCase(),
      input.residentName || '',
      input.billType,
      input.provider || '',
      input.reference || '',
      input.amount,
      input.dueDate || '',
    ]
  );
  return { id };
}
