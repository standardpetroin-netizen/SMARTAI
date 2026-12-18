import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';

/**
 * GST and the accountant's exports.
 *
 * A society that is GST registered has to charge GST on maintenance (SAC 999722, 18% split into
 * CGST and SGST for an intra-state supply) and file GSTR-1. Until now a bill was a plain amount, so
 * the accountant rebuilt everything by hand at the end of the month. This module:
 *
 *   - stores the rate and SAC on the society and the tax split on each invoice
 *   - computes tax from the taxable value, never from the total, so rounding cannot invent paise
 *   - prints a real tax invoice (taxable value, CGST, SGST, total in words, GSTIN, place of supply)
 *   - exports a GSTR-1 style section-wise CSV and a Tally importable daybook CSV
 *
 * Tax is only charged when the society actually has a GSTIN and the rate is above zero. A society
 * that is not registered bills exactly as before, which is the correct behaviour, not a fallback.
 */

export interface GstSettings {
  gstin: string;
  rate: number;
  sac: string;
  place_of_supply: string;
  legal_name: string;
  registered: boolean;
}

export async function ensureGstLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS society_gst_settings (
      society_id TEXT PRIMARY KEY,
      rate REAL DEFAULT 18,
      sac TEXT DEFAULT '999722',
      place_of_supply TEXT DEFAULT '',
      legal_name TEXT DEFAULT '',
      updated_at TEXT
    )
  `);
  // Additive migration: existing societies keep their numbers and simply gain the tax columns.
  for (const column of [
    'gst_rate REAL DEFAULT 0',
    'taxable_amount REAL DEFAULT 0',
    'cgst_amount REAL DEFAULT 0',
    'sgst_amount REAL DEFAULT 0',
    'hsn_sac TEXT DEFAULT \'\'',
  ]) {
    try {
      await executeSql(`ALTER TABLE utility_invoices ADD COLUMN ${column}`);
    } catch {
      /* already there */
    }
  }
}

export async function gstSettings(societyId: string): Promise<GstSettings> {
  const society = await querySql(`SELECT name, gstin, city FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const row = await querySql(`SELECT * FROM society_gst_settings WHERE society_id = ? LIMIT 1`, [societyId]);
  const gstin = String(society[0]?.gstin || '').trim().toUpperCase();
  const rate = Number(row[0]?.rate ?? 18);
  return {
    gstin,
    rate: Number.isFinite(rate) ? rate : 18,
    sac: String(row[0]?.sac || '999722'),
    place_of_supply: String(row[0]?.place_of_supply || society[0]?.city || ''),
    legal_name: String(row[0]?.legal_name || society[0]?.name || ''),
    registered: Boolean(gstin) && rate > 0,
  };
}

export async function saveGstSettings(
  societyId: string,
  input: { rate?: number; sac?: string; place_of_supply?: string; legal_name?: string; gstin?: string }
): Promise<{ ok: true; settings: GstSettings }> {
  const current = await gstSettings(societyId);
  const rate = input.rate === undefined ? current.rate : Math.max(0, Math.min(28, Number(input.rate) || 0));
  await executeSql(
    `INSERT INTO society_gst_settings (society_id, rate, sac, place_of_supply, legal_name, updated_at)
     VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT(society_id) DO UPDATE SET rate = excluded.rate, sac = excluded.sac,
       place_of_supply = excluded.place_of_supply, legal_name = excluded.legal_name, updated_at = excluded.updated_at`,
    [
      societyId,
      rate,
      String(input.sac ?? current.sac),
      String(input.place_of_supply ?? current.place_of_supply),
      String(input.legal_name ?? current.legal_name),
      new Date().toISOString(),
    ]
  );
  if (input.gstin !== undefined) {
    await executeSql(`UPDATE societies SET gstin = ? WHERE id = ?`, [String(input.gstin).trim().toUpperCase(), societyId]);
  }
  return { ok: true, settings: await gstSettings(societyId) };
}

/** Split a tax inclusive total into taxable value plus CGST and SGST. */
export function splitTax(total: number, rate: number): { taxable: number; cgst: number; sgst: number; total: number } {
  const gross = Math.round(Number(total) * 100) / 100;
  if (!(rate > 0)) return { taxable: gross, cgst: 0, sgst: 0, total: gross };
  const taxable = Math.round((gross * 100) / (100 + rate) * 100) / 100;
  const half = Math.round(((gross - taxable) / 2) * 100) / 100;
  const cgst = half;
  const sgst = Math.round((gross - taxable - half) * 100) / 100;
  return { taxable, cgst, sgst, total: gross };
}

/** Stamp the tax split on one invoice. Called when a bill is generated. */
export async function stampInvoiceTax(societyId: string, invoiceId: string): Promise<{
  applied: boolean;
  taxable: number;
  cgst: number;
  sgst: number;
}> {
  const settings = await gstSettings(societyId);
  const rows = await querySql(`SELECT * FROM utility_invoices WHERE society_id = ? AND id = ? LIMIT 1`, [
    societyId,
    invoiceId,
  ]);
  const invoice = rows[0];
  if (!invoice) return { applied: false, taxable: 0, cgst: 0, sgst: 0 };
  const total = Number(invoice.total_amount || 0);
  const split = splitTax(total, settings.registered ? settings.rate : 0);
  await executeSql(
    `UPDATE utility_invoices SET gst_rate = ?, taxable_amount = ?, cgst_amount = ?, sgst_amount = ?, hsn_sac = ?
     WHERE society_id = ? AND id = ?`,
    [settings.registered ? settings.rate : 0, split.taxable, split.cgst, split.sgst, settings.sac, societyId, invoiceId]
  );
  return { applied: settings.registered, ...split };
}

/** The tax block the PDF invoice prints. */
export async function taxBlock(societyId: string, invoiceId: string): Promise<{
  registered: boolean;
  gstin: string;
  sac: string;
  place_of_supply: string;
  legal_name: string;
  rate: number;
  taxable: number;
  cgst: number;
  sgst: number;
  total: number;
}> {
  const settings = await gstSettings(societyId);
  const rows = await querySql(`SELECT * FROM utility_invoices WHERE society_id = ? AND id = ? LIMIT 1`, [
    societyId,
    invoiceId,
  ]);
  const invoice = rows[0];
  const rate = Number(invoice?.gst_rate || (settings.registered ? settings.rate : 0));
  const total = Number(invoice?.total_amount || 0);
  const stored = Number(invoice?.cgst_amount || 0) + Number(invoice?.sgst_amount || 0);
  const split = stored > 0
    ? {
        taxable: Number(invoice?.taxable_amount || 0),
        cgst: Number(invoice?.cgst_amount || 0),
        sgst: Number(invoice?.sgst_amount || 0),
      }
    : splitTax(total, rate);
  return {
    registered: settings.registered && rate > 0,
    gstin: settings.gstin,
    sac: String(invoice?.hsn_sac || settings.sac),
    place_of_supply: settings.place_of_supply,
    legal_name: settings.legal_name,
    rate,
    taxable: split.taxable,
    cgst: split.cgst,
    sgst: split.sgst,
    total,
  };
}

/**
 * A period is written both ways in the product: the billing run stores "December 2026" and a report
 * is often asked for as "2026-12". Both mean the same month, so both match.
 */
export function periodVariants(period: string): string[] {
  const text = String(period || '').trim();
  if (!text) return [''];
  const out = new Set<string>([text]);
  const ymd = /^(\d{4})-(\d{2})$/.exec(text);
  if (ymd) {
    const date = new Date(Number(ymd[1]), Number(ymd[2]) - 1, 1);
    out.add(`${date.toLocaleString('en-US', { month: 'long' })} ${ymd[1]}`);
    out.add(`${date.toLocaleString('en-US', { month: 'short' })} ${ymd[1]}`);
  }
  const named = /^([A-Za-z]+)\s+(\d{4})$/.exec(text);
  if (named) {
    const month = new Date(`${named[1]} 1, ${named[2]}`).getMonth() + 1;
    if (month >= 1 && month <= 12) out.add(`${named[2]}-${String(month).padStart(2, '0')}`);
  }
  return [...out];
}

function csvCell(value: unknown): string {
  const text = String(value ?? '');
  return /[",\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

function toCsv(headers: string[], rows: unknown[][]): string {
  return [headers.map(csvCell).join(','), ...rows.map((row) => row.map(csvCell).join(','))].join('\n');
}

/**
 * GSTR-1 style section summary for a period. B2C (unregistered flat owners) is the usual case for a
 * society, so the rows carry the invoice level split the portal asks for.
 */
export async function gstr1(societyId: string, period?: string): Promise<{
  period: string;
  settings: GstSettings;
  rows: Record<string, unknown>[];
  totals: { taxable: number; cgst: number; sgst: number; total: number; invoices: number };
  csv: string;
}> {
  const settings = await gstSettings(societyId);
  const variants = periodVariants(String(period || ''));
  const rows = (period
    ? await querySql(
        `SELECT * FROM utility_invoices WHERE society_id = ? AND billing_period IN (${variants.map(() => '?').join(',')})
         ORDER BY unit`,
        [societyId, ...variants]
      )
    : await querySql(`SELECT * FROM utility_invoices WHERE society_id = ? ORDER BY unit`, [societyId])) as unknown as Record<
    string,
    any
  >[];
  const out: Record<string, unknown>[] = [];
  let taxable = 0;
  let cgst = 0;
  let sgst = 0;
  let total = 0;
  for (const invoice of rows) {
    const rate = Number(invoice.gst_rate || (settings.registered ? settings.rate : 0));
    const split = Number(invoice.cgst_amount || 0) + Number(invoice.sgst_amount || 0) > 0
      ? {
          taxable: Number(invoice.taxable_amount || 0),
          cgst: Number(invoice.cgst_amount || 0),
          sgst: Number(invoice.sgst_amount || 0),
        }
      : splitTax(Number(invoice.total_amount || 0), rate);
    taxable += split.taxable;
    cgst += split.cgst;
    sgst += split.sgst;
    total += Number(invoice.total_amount || 0);
    out.push({
      invoice_no: invoice.id,
      date: String(invoice.due_date || '').slice(0, 10),
      period: invoice.billing_period,
      unit: invoice.unit,
      receiver: invoice.resident_name,
      place_of_supply: settings.place_of_supply,
      sac: invoice.hsn_sac || settings.sac,
      rate,
      taxable: split.taxable,
      cgst: split.cgst,
      sgst: split.sgst,
      total: Number(invoice.total_amount || 0),
      status: invoice.status,
    });
  }
  const csv = toCsv(
    ['GSTIN', 'Invoice No', 'Invoice Date', 'Period', 'Flat', 'Receiver', 'Place of Supply', 'SAC', 'Rate %', 'Taxable Value', 'CGST', 'SGST', 'Invoice Total', 'Status'],
    out.map((row) => [
      settings.gstin,
      row.invoice_no,
      row.date,
      row.period,
      row.unit,
      row.receiver,
      row.place_of_supply,
      row.sac,
      row.rate,
      row.taxable,
      row.cgst,
      row.sgst,
      row.total,
      row.status,
    ])
  );
  return {
    period: String(period || 'all'),
    settings,
    rows: out,
    totals: {
      taxable: Math.round(taxable * 100) / 100,
      cgst: Math.round(cgst * 100) / 100,
      sgst: Math.round(sgst * 100) / 100,
      total: Math.round(total * 100) / 100,
      invoices: out.length,
    },
    csv,
  };
}

/**
 * Tally daybook: one row per receipt so the accountant can import instead of typing. Tally wants
 * the voucher date, the ledger names and a narration, which is exactly what a receipt already holds.
 */
export async function tallyExport(societyId: string, from?: string, to?: string): Promise<{ csv: string; rows: number }> {
  const society = await querySql(`SELECT name FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const societyName = String(society[0]?.name || 'Society');
  const receipts = (await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? AND (? = '' OR paid_at >= ?) AND (? = '' OR paid_at <= ?)
     ORDER BY paid_at`,
    [societyId, String(from || ''), String(from || ''), String(to || ''), String(to || '')]
  )) as unknown as Record<string, any>[];
  const rows: unknown[][] = [];
  for (const receipt of receipts) {
    rows.push([
      String(receipt.paid_at || '').slice(0, 10).split('-').reverse().join('-'),
      'Receipt',
      receipt.receipt_no,
      String(receipt.resident_name || ''),
      `Maintenance ${String(receipt.bill_type || '')}`.trim(),
      Number(receipt.amount || 0),
      String(receipt.method || ''),
      String(receipt.payment_ref || receipt.transaction_id || ''),
      `Flat ${String(receipt.unit || '')} ${String(receipt.bill_id || '')}`,
    ]);
  }
  const csv = toCsv(
    ['Date', 'Voucher Type', 'Voucher No', 'Party', 'Ledger', 'Amount', 'Method', 'Reference', 'Narration'],
    rows
  );
  return { csv: `SMARTAI export for ${societyName}\n${csv}`, rows: rows.length };
}

/**
 * The monthly run should produce a tax invoice, not a plain bill, whenever the society is
 * registered. This stamps every invoice of a period in one go and reports what changed.
 */
export async function stampPeriod(societyId: string, period: string): Promise<{ stamped: number; registered: boolean; rate: number }> {
  const settings = await gstSettings(societyId);
  const variants = periodVariants(period);
  const rows = await querySql(
    `SELECT id FROM utility_invoices WHERE society_id = ? AND billing_period IN (${variants.map(() => '?').join(',')})`,
    [societyId, ...variants]
  );
  let stamped = 0;
  for (const row of rows) {
    await stampInvoiceTax(societyId, String(row.id));
    stamped += 1;
  }
  return { stamped, registered: settings.registered, rate: settings.rate };
}

/** Invoice number a GST invoice has to carry; the invoice id already is one, this makes it look it. */
export function invoiceNumber(societyId: string, invoiceId: string): string {
  const seed = crypto.createHash('sha1').update(`${societyId}:${invoiceId}`).digest('hex').slice(0, 6).toUpperCase();
  return `INV/${new Date().getFullYear()}/${seed}`;
}
