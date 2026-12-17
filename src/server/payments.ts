import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { BILL_TYPES } from './access.js';

/**
 * Money reaches the society, not us.
 *
 * OWNER 17 Dec: "maintence will be paid to society so give a system to society admin to add
 * bank details or upi bar code when some resident pay on it, it will generate bill for them
 * real time, i mean paid invoice in app and on website".
 *
 * So each colony keeps its own collection account here: a UPI id (which the app turns into a
 * scannable QR for the exact bill amount) and/or bank details. A payment made in the app is
 * recorded against the bill and a numbered receipt is minted in the same call, which the
 * resident can open again from the app or the website.
 */

export async function ensurePaymentLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_payment_account (
      society_id TEXT PRIMARY KEY,
      upi_id TEXT DEFAULT '',
      payee_name TEXT DEFAULT '',
      bank_name TEXT DEFAULT '',
      account_no TEXT DEFAULT '',
      ifsc TEXT DEFAULT '',
      account_type TEXT DEFAULT 'Current',
      qr_image TEXT,
      note TEXT,
      updated_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS payment_receipts (
      id TEXT PRIMARY KEY,
      receipt_no TEXT NOT NULL,
      society_id TEXT NOT NULL,
      unit TEXT DEFAULT '',
      resident_name TEXT DEFAULT '',
      bill_id TEXT NOT NULL,
      bill_type TEXT NOT NULL,
      provider TEXT DEFAULT '',
      reference TEXT DEFAULT '',
      amount REAL NOT NULL,
      method TEXT DEFAULT 'UPI',
      payment_ref TEXT DEFAULT '',
      transaction_id TEXT DEFAULT '',
      paid_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
  await executeSql(
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_receipt_no ON payment_receipts (society_id, receipt_no)`
  );
}

export interface PaymentAccount {
  upi_id: string;
  payee_name: string;
  bank_name: string;
  account_no: string;
  ifsc: string;
  account_type: string;
  qr_image: string;
  note: string;
  configured: boolean;
}

const EMPTY_ACCOUNT: PaymentAccount = {
  upi_id: '',
  payee_name: '',
  bank_name: '',
  account_no: '',
  ifsc: '',
  account_type: 'Current',
  qr_image: '',
  note: '',
  configured: false,
};

/** Hides all but the last four digits: a resident never needs the full account number. */
function maskAccount(value: string): string {
  const clean = String(value || '').replace(/\s+/g, '');
  if (clean.length <= 4) return clean;
  return `${'•'.repeat(Math.max(0, clean.length - 4))}${clean.slice(-4)}`;
}

export async function paymentAccountOf(societyId: string, forResident = false): Promise<PaymentAccount> {
  const rows = await querySql(`SELECT * FROM colony_payment_account WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { ...EMPTY_ACCOUNT };
  const account: PaymentAccount = {
    upi_id: String(row.upi_id || ''),
    payee_name: String(row.payee_name || ''),
    bank_name: String(row.bank_name || ''),
    account_no: String(row.account_no || ''),
    ifsc: String(row.ifsc || ''),
    account_type: String(row.account_type || 'Current'),
    qr_image: String(row.qr_image || ''),
    note: String(row.note || ''),
    configured: Boolean(row.upi_id || row.account_no),
  };
  if (forResident) account.account_no = maskAccount(account.account_no);
  return account;
}

export async function savePaymentAccount(
  societyId: string,
  input: Partial<PaymentAccount>
): Promise<PaymentAccount> {
  const current = await paymentAccountOf(societyId);
  const next: PaymentAccount = {
    upi_id: String(input.upi_id ?? current.upi_id ?? '').trim(),
    payee_name: String(input.payee_name ?? current.payee_name ?? '').trim(),
    bank_name: String(input.bank_name ?? current.bank_name ?? '').trim(),
    account_no: String(input.account_no ?? current.account_no ?? '').replace(/\s+/g, ''),
    ifsc: String(input.ifsc ?? current.ifsc ?? '').trim().toUpperCase(),
    account_type: String(input.account_type ?? current.account_type ?? 'Current').trim(),
    qr_image: String(input.qr_image ?? current.qr_image ?? ''),
    note: String(input.note ?? current.note ?? '').trim(),
    configured: false,
  };
  next.configured = Boolean(next.upi_id || next.account_no);
  await executeSql(
    `INSERT INTO colony_payment_account
       (society_id, upi_id, payee_name, bank_name, account_no, ifsc, account_type, qr_image, note, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
     ON CONFLICT(society_id) DO UPDATE SET
       upi_id = excluded.upi_id, payee_name = excluded.payee_name, bank_name = excluded.bank_name,
       account_no = excluded.account_no, ifsc = excluded.ifsc, account_type = excluded.account_type,
       qr_image = excluded.qr_image, note = excluded.note, updated_at = CURRENT_TIMESTAMP`,
    [
      societyId,
      next.upi_id,
      next.payee_name,
      next.bank_name,
      next.account_no,
      next.ifsc,
      next.account_type,
      next.qr_image,
      next.note,
    ]
  );
  return next;
}

/** The string a UPI app expects when the QR is scanned for this exact bill. */
export function upiIntent(input: {
  upiId: string;
  payeeName: string;
  amount: number;
  note: string;
}): string {
  const params = new URLSearchParams({
    pa: input.upiId,
    pn: input.payeeName || 'Society',
    am: Number(input.amount || 0).toFixed(2),
    cu: 'INR',
    tn: input.note.slice(0, 48),
  });
  return `upi://pay?${params.toString()}`;
}

export interface Receipt {
  receipt_no: string;
  id: string;
  society_id: string;
  unit: string;
  resident_name: string;
  bill_id: string;
  bill_type: string;
  bill_label: string;
  provider: string;
  reference: string;
  amount: number;
  method: string;
  payment_ref: string;
  transaction_id: string;
  paid_at: string;
}

function receiptNo(): string {
  const now = new Date();
  const stamp = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}`;
  return `RCPT-${stamp}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
}

/** Mints the paid invoice for a bill. One bill, one receipt. */
export async function mintReceipt(input: {
  societyId: string;
  billId: string;
  billType: string;
  unit: string;
  residentName: string;
  provider: string;
  reference: string;
  amount: number;
  method: string;
  paymentRef: string;
  transactionId: string;
}): Promise<Receipt> {
  const existing = await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? AND bill_id = ? LIMIT 1`,
    [input.societyId, input.billId]
  );
  if (existing[0]) return toReceipt(existing[0]);

  const id = `rcpt_${crypto.randomBytes(6).toString('hex')}`;
  const number = receiptNo();
  await executeSql(
    `INSERT INTO payment_receipts
       (id, receipt_no, society_id, unit, resident_name, bill_id, bill_type, provider, reference,
        amount, method, payment_ref, transaction_id, paid_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      number,
      input.societyId,
      input.unit || '',
      input.residentName || '',
      input.billId,
      input.billType,
      input.provider || '',
      input.reference || '',
      Number(input.amount || 0),
      input.method || 'UPI',
      input.paymentRef || '',
      input.transactionId || '',
      new Date().toISOString(),
    ]
  );
  return {
    receipt_no: number,
    id,
    society_id: input.societyId,
    unit: input.unit || '',
    resident_name: input.residentName || '',
    bill_id: input.billId,
    bill_type: input.billType,
    bill_label: BILL_TYPES[input.billType] || input.billType,
    provider: input.provider || '',
    reference: input.reference || '',
    amount: Number(input.amount || 0),
    method: input.method || 'UPI',
    payment_ref: input.paymentRef || '',
    transaction_id: input.transactionId || '',
    paid_at: new Date().toISOString(),
  };
}

function toReceipt(row: Record<string, unknown>): Receipt {
  const type = String(row.bill_type || 'other');
  return {
    receipt_no: String(row.receipt_no || ''),
    id: String(row.id || ''),
    society_id: String(row.society_id || ''),
    unit: String(row.unit || ''),
    resident_name: String(row.resident_name || ''),
    bill_id: String(row.bill_id || ''),
    bill_type: type,
    bill_label: BILL_TYPES[type] || type,
    provider: String(row.provider || ''),
    reference: String(row.reference || ''),
    amount: Number(row.amount || 0),
    method: String(row.method || 'UPI'),
    payment_ref: String(row.payment_ref || ''),
    transaction_id: String(row.transaction_id || ''),
    paid_at: String(row.paid_at || ''),
  };
}

export async function receiptsForUnit(societyId: string, unit: string): Promise<Receipt[]> {
  const rows = await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? AND UPPER(unit) = ? ORDER BY paid_at DESC`,
    [societyId, String(unit || '').toUpperCase()]
  );
  return rows.map(toReceipt);
}

export async function receiptForBill(societyId: string, billId: string): Promise<Receipt | null> {
  const rows = await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? AND bill_id = ? LIMIT 1`,
    [societyId, billId]
  );
  return rows[0] ? toReceipt(rows[0]) : null;
}

export async function receiptsForSociety(societyId: string, limit = 50): Promise<Receipt[]> {
  const rows = await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? ORDER BY paid_at DESC LIMIT ?`,
    [societyId, limit]
  );
  return rows.map(toReceipt);
}
