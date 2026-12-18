import crypto from 'crypto';
import fs from 'fs';
import path from 'path';

import { DB_LOCATION, executeSql, exportHostingerSqlDump, querySql } from './db.js';
import { BILL_TYPES, createUnitBill, issueCredential } from './access.js';
import { mintReceipt } from './payments.js';

/**
 * The society's books.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro" - after the gap list. The biggest hole was
 * money: bills only existed if an admin typed them one by one, nothing generated the monthly
 * maintenance, nothing added a late fee, and a UPI credit that landed in the society account had
 * no way back to a flat. This module is that missing half of the ledger:
 *
 *   1. Billing settings per colony (rate per sqft, fixed maintenance, grace days, late fee %).
 *   2. A monthly billing run that creates one maintenance bill per occupied flat, idempotently.
 *   3. Late fee that becomes its own payable line, so the resident can actually pay it and get a
 *      receipt like any other bill (no hidden mutation of the original bill amount).
 *   4. Offline money: cash / cheque / UPI reference captured by the admin, FIFO allocated across
 *      that flat's oldest pending bills, receipt minted in the same call.
 *   5. Bank statement import that tries to match every credit line to a flat by amount or by the
 *      unit written in the narration, and leaves the rest in an unmatched queue.
 *   6. Per flat ledger, collection report, defaulter ageing, and a CSV the accountant can open.
 *   7. Bulk resident import (CSV) that issues each resident their own login ID and PIN.
 *   8. An audit trail of every admin write, and a verified SQL backup.
 */

export interface BillingSettings {
  rate_per_sqft: number;
  default_area_sqft: number;
  fixed_maintenance: number;
  late_fee_percent: number;
  grace_days: number;
  billing_day: number;
  updated_at?: string;
}

const DEFAULTS: BillingSettings = {
  rate_per_sqft: 2.5,
  default_area_sqft: 1000,
  fixed_maintenance: 2400,
  late_fee_percent: 1.5,
  grace_days: 10,
  billing_day: 10,
};

const money = (n: number): number => Math.round((Number(n) || 0) * 100) / 100;
const pad = (n: number): string => String(n).padStart(2, '0');
const isoDay = (d: Date): string => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

export function periodOf(d = new Date()): string {
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}`;
}

/** `2026-12` -> a real due date inside that month, e.g. 2026-12-10. */
export function dueDateFor(period: string, billingDay: number): string {
  const m = /^(\d{4})-(\d{2})$/.exec(period);
  if (!m) return isoDay(new Date());
  const year = Number(m[1]);
  const month = Number(m[2]);
  const day = Math.min(Math.max(billingDay || 10, 1), 28);
  return `${year}-${pad(month)}-${pad(day)}`;
}

function daysBetween(from: string, to: Date): number {
  const start = new Date(`${from}T00:00:00`);
  if (Number.isNaN(start.getTime())) return 0;
  const end = new Date(`${isoDay(to)}T00:00:00`);
  return Math.floor((end.getTime() - start.getTime()) / 86400000);
}

async function hasColumn(table: string, column: string): Promise<boolean> {
  const cols = await querySql(`PRAGMA table_info(${table})`);
  return cols.some((c) => String(c.name) === column);
}

export async function ensureBooksLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS society_billing_settings (
      society_id TEXT PRIMARY KEY,
      rate_per_sqft REAL DEFAULT 2.5,
      default_area_sqft REAL DEFAULT 1000,
      fixed_maintenance REAL DEFAULT 2400,
      late_fee_percent REAL DEFAULT 1.5,
      grace_days INTEGER DEFAULT 10,
      billing_day INTEGER DEFAULT 10,
      updated_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS offline_payments (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      unit TEXT DEFAULT '',
      amount REAL NOT NULL,
      method TEXT DEFAULT 'UPI',
      reference TEXT DEFAULT '',
      narration TEXT DEFAULT '',
      status TEXT DEFAULT 'UNMATCHED',
      bill_id TEXT DEFAULT '',
      receipt_no TEXT DEFAULT '',
      paid_on TEXT DEFAULT '',
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS admin_audit_log (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      actor TEXT DEFAULT '',
      role TEXT DEFAULT '',
      method TEXT DEFAULT '',
      path TEXT DEFAULT '',
      summary TEXT DEFAULT '',
      at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
  if (!(await hasColumn('residents', 'area_sqft'))) {
    await executeSql(`ALTER TABLE residents ADD COLUMN area_sqft REAL DEFAULT 0`);
  }
}

export async function billingSettings(societyId: string): Promise<BillingSettings> {
  const rows = await querySql(`SELECT * FROM society_billing_settings WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { ...DEFAULTS };
  return {
    rate_per_sqft: Number(row.rate_per_sqft ?? DEFAULTS.rate_per_sqft),
    default_area_sqft: Number(row.default_area_sqft ?? DEFAULTS.default_area_sqft),
    fixed_maintenance: Number(row.fixed_maintenance ?? DEFAULTS.fixed_maintenance),
    late_fee_percent: Number(row.late_fee_percent ?? DEFAULTS.late_fee_percent),
    grace_days: Number(row.grace_days ?? DEFAULTS.grace_days),
    billing_day: Number(row.billing_day ?? DEFAULTS.billing_day),
    updated_at: row.updated_at ? String(row.updated_at) : undefined,
  };
}

export async function saveBillingSettings(
  societyId: string,
  patch: Partial<BillingSettings>
): Promise<BillingSettings> {
  const current = await billingSettings(societyId);
  const next: BillingSettings = {
    rate_per_sqft: patch.rate_per_sqft !== undefined ? Number(patch.rate_per_sqft) : current.rate_per_sqft,
    default_area_sqft:
      patch.default_area_sqft !== undefined ? Number(patch.default_area_sqft) : current.default_area_sqft,
    fixed_maintenance:
      patch.fixed_maintenance !== undefined ? Number(patch.fixed_maintenance) : current.fixed_maintenance,
    late_fee_percent:
      patch.late_fee_percent !== undefined ? Number(patch.late_fee_percent) : current.late_fee_percent,
    grace_days: patch.grace_days !== undefined ? Number(patch.grace_days) : current.grace_days,
    billing_day: patch.billing_day !== undefined ? Number(patch.billing_day) : current.billing_day,
  };
  const exists = await querySql(`SELECT society_id FROM society_billing_settings WHERE society_id = ? LIMIT 1`, [
    societyId,
  ]);
  if (exists[0]) {
    await executeSql(
      `UPDATE society_billing_settings SET rate_per_sqft = ?, default_area_sqft = ?, fixed_maintenance = ?,
        late_fee_percent = ?, grace_days = ?, billing_day = ?, updated_at = ? WHERE society_id = ?`,
      [
        next.rate_per_sqft,
        next.default_area_sqft,
        next.fixed_maintenance,
        next.late_fee_percent,
        next.grace_days,
        next.billing_day,
        new Date().toISOString(),
        societyId,
      ]
    );
  } else {
    await executeSql(
      `INSERT INTO society_billing_settings
        (society_id, rate_per_sqft, default_area_sqft, fixed_maintenance, late_fee_percent, grace_days, billing_day, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        societyId,
        next.rate_per_sqft,
        next.default_area_sqft,
        next.fixed_maintenance,
        next.late_fee_percent,
        next.grace_days,
        next.billing_day,
        new Date().toISOString(),
      ]
    );
  }
  return next;
}

/** Every occupied flat of the colony, one row per unit (the first active resident wins). */
async function flatsOf(societyId: string): Promise<
  { unit: string; block: string; name: string; phone: string; area: number }[]
> {
  const rows = await querySql(
    `SELECT unit, block, owner_name, phone, COALESCE(area_sqft, 0) AS area
       FROM residents WHERE society_id = ? AND LOWER(COALESCE(status, 'active')) = 'active'`,
    [societyId]
  );
  const seen = new Set<string>();
  const out: { unit: string; block: string; name: string; phone: string; area: number }[] = [];
  for (const r of rows) {
    const unit = String(r.unit || '').toUpperCase();
    if (!unit || seen.has(unit)) continue;
    seen.add(unit);
    out.push({
      unit,
      block: String(r.block || ''),
      name: String(r.owner_name || ''),
      phone: String(r.phone || ''),
      area: Number(r.area || 0),
    });
  }
  return out;
}

export function maintenanceFor(flat: { area: number }, settings: BillingSettings): number {
  if (settings.rate_per_sqft > 0) {
    const area = flat.area > 0 ? flat.area : settings.default_area_sqft;
    if (area > 0) return money(area * settings.rate_per_sqft);
  }
  return money(settings.fixed_maintenance);
}

export interface RunResult {
  period: string;
  created: number;
  skipped: number;
  total_billed: number;
  flats: number;
  due_date: string;
  lines: { unit: string; name: string; amount: number; bill_id: string }[];
}

export async function billingPreview(societyId: string, period: string): Promise<RunResult> {
  const settings = await billingSettings(societyId);
  const flats = await flatsOf(societyId);
  const due = dueDateFor(period, settings.billing_day);
  const lines: RunResult['lines'] = [];
  let skipped = 0;
  let total = 0;
  for (const flat of flats) {
    const amount = maintenanceFor(flat, settings);
    const existing = await querySql(
      `SELECT id FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ? AND bill_type = 'maintenance' AND reference = ? LIMIT 1`,
      [societyId, flat.unit, `period:${period}`]
    );
    if (existing[0]) {
      skipped += 1;
      continue;
    }
    total += amount;
    lines.push({ unit: flat.unit, name: flat.name, amount, bill_id: '' });
  }
  return {
    period,
    created: lines.length,
    skipped,
    total_billed: money(total),
    flats: flats.length,
    due_date: due,
    lines,
  };
}

export async function runBilling(societyId: string, period: string): Promise<RunResult> {
  const settings = await billingSettings(societyId);
  const flats = await flatsOf(societyId);
  const due = dueDateFor(period, settings.billing_day);
  const lines: RunResult['lines'] = [];
  let skipped = 0;
  let total = 0;
  for (const flat of flats) {
    const amount = maintenanceFor(flat, settings);
    const existing = await querySql(
      `SELECT id FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ? AND bill_type = 'maintenance' AND reference = ? LIMIT 1`,
      [societyId, flat.unit, `period:${period}`]
    );
    if (existing[0]) {
      skipped += 1;
      continue;
    }
    const bill = await createUnitBill({
      societyId,
      unit: flat.unit,
      residentName: flat.name,
      billType: 'maintenance',
      amount,
      dueDate: due,
      provider: 'SMARTAI',
      reference: `period:${period}`,
    });
    total += amount;
    lines.push({ unit: flat.unit, name: flat.name, amount, bill_id: bill.id });
  }
  return {
    period,
    created: lines.length,
    skipped,
    total_billed: money(total),
    flats: flats.length,
    due_date: due,
    lines,
  };
}

export interface LateFeeResult {
  applied: number;
  skipped: number;
  total_fee: number;
  as_of: string;
  grace_days: number;
  percent: number;
  lines: { unit: string; period: string; days_overdue: number; fee: number; bill_id: string }[];
}

/**
 * Late fee on every overdue maintenance bill. The fee is its own bill line
 * (`latefee:<period>`), so the resident sees it, can pay it and gets a receipt - the original
 * bill never silently changes amount.
 */
export async function applyLateFees(societyId: string, asOf?: string): Promise<LateFeeResult> {
  const settings = await billingSettings(societyId);
  const today = asOf ? new Date(`${asOf}T00:00:00`) : new Date();
  const bills = await querySql(
    `SELECT * FROM unit_bills WHERE society_id = ? AND bill_type = 'maintenance'
       AND reference LIKE 'period:%' AND LOWER(COALESCE(status, 'Pending')) <> 'paid'`,
    [societyId]
  );
  const lines: LateFeeResult['lines'] = [];
  let skipped = 0;
  let total = 0;
  for (const bill of bills) {
    const period = String(bill.reference || '').replace('period:', '');
    const due = String(bill.due_date || '');
    if (!due) {
      skipped += 1;
      continue;
    }
    const graceEnd = new Date(`${due}T00:00:00`);
    graceEnd.setDate(graceEnd.getDate() + settings.grace_days);
    const daysOverdue = daysBetween(isoDay(graceEnd), today);
    if (daysOverdue <= 0) {
      skipped += 1;
      continue;
    }
    const principal = Number(bill.amount || 0);
    const fee = money(principal * (settings.late_fee_percent / 100) * (daysOverdue / 30));
    if (fee <= 0) {
      skipped += 1;
      continue;
    }
    const reference = `latefee:${period}`;
    const existing = await querySql(
      `SELECT id FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ? AND bill_type = 'maintenance' AND reference = ? LIMIT 1`,
      [societyId, String(bill.unit || '').toUpperCase(), reference]
    );
    if (existing[0]) {
      skipped += 1;
      continue;
    }
    const created = await createUnitBill({
      societyId,
      unit: String(bill.unit || ''),
      residentName: String(bill.resident_name || ''),
      billType: 'maintenance',
      amount: fee,
      dueDate: isoDay(today),
      provider: 'SMARTAI',
      reference,
    });
    total += fee;
    lines.push({
      unit: String(bill.unit || ''),
      period,
      days_overdue: daysOverdue,
      fee,
      bill_id: created.id,
    });
  }
  return {
    applied: lines.length,
    skipped,
    total_fee: money(total),
    as_of: isoDay(today),
    grace_days: settings.grace_days,
    percent: settings.late_fee_percent,
    lines,
  };
}

export interface LedgerBill {
  id: string;
  bill_type: string;
  label: string;
  reference: string;
  amount: number;
  due_date: string;
  status: string;
  paid_at: string;
  days_overdue: number;
}

export interface Ledger {
  unit: string;
  resident: { name: string; phone: string; block: string; area: number } | null;
  bills: LedgerBill[];
  receipts: { receipt_no: string; amount: number; method: string; paid_at: string; bill_type: string }[];
  billed: number;
  collected: number;
  outstanding: number;
  oldest_due: string;
  days_overdue: number;
}

/**
 * The monthly clock.
 *
 * OWNER 18 Dec 2026: "monthly auto bill run" was still a button the secretary had to remember to
 * press, which in a real colony means the run happens on the 14th some months and not at all in
 * others. This decides, for every society, whether today is the day: the run fires on the colony's own
 * billing_day, and the late fee lands once the grace days have passed. Both are idempotent per period,
 * so a restart or a second call in the same minute cannot bill a flat twice.
 */
export interface AutoRunResult {
  society_id: string;
  period: string;
  billed: number;
  total_billed: number;
  late_fee: number;
  late_fee_flats: number;
  skipped: string;
}

export async function dueAutoRuns(asOf = new Date()): Promise<AutoRunResult[]> {
  const societies = await querySql(`SELECT id FROM societies LIMIT 500`);
  const period = periodOf(asOf);
  const results: AutoRunResult[] = [];
  for (const row of societies) {
    const societyId = String(row.id || '');
    if (!societyId) continue;
    try {
      const settings = await billingSettings(societyId);
      const day = Math.min(Math.max(Number(settings.billing_day) || 1, 1), 28);
      const result: AutoRunResult = {
        society_id: societyId,
        period,
        billed: 0,
        total_billed: 0,
        late_fee: 0,
        late_fee_flats: 0,
        skipped: '',
      };
      if (asOf.getDate() >= day) {
        const run = await runBilling(societyId, period);
        result.billed = run.created;
        result.total_billed = run.total_billed;
      } else {
        result.skipped = `billing day ${day} se pehle`;
      }
      // Late fees only after the grace window, and only on bills that are still unpaid.
      const grace = Math.max(Number(settings.grace_days) || 0, 0);
      const due = dueDateFor(period, day);
      const graceEnd = new Date(`${due}T00:00:00`);
      graceEnd.setDate(graceEnd.getDate() + grace);
      if (asOf >= graceEnd) {
        const late = await applyLateFees(societyId, isoDay(asOf));
        result.late_fee = late.total_fee;
        result.late_fee_flats = late.applied;
      }
      if (result.billed > 0 || result.late_fee_flats > 0) {
        await logAdminAction({
          societyId,
          method: 'POST',
          path: '/api/books/auto-run',
          summary: `auto billing ${period}: ${result.billed} bills Rs ${result.total_billed}, late fee Rs ${result.late_fee} on ${result.late_fee_flats} flats`,
        });
      }
      results.push(result);
    } catch (err) {
      results.push({
        society_id: societyId,
        period,
        billed: 0,
        total_billed: 0,
        late_fee: 0,
        late_fee_flats: 0,
        skipped: String((err as Error).message).slice(0, 120),
      });
    }
  }
  return results;
}

export async function flatLedger(societyId: string, unitRaw: string): Promise<Ledger> {
  const unit = String(unitRaw || '').toUpperCase();
  const residents = await querySql(
    `SELECT * FROM residents WHERE society_id = ? AND UPPER(unit) = ? LIMIT 1`,
    [societyId, unit]
  );
  const rows = await querySql(
    `SELECT * FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ? ORDER BY due_date ASC`,
    [societyId, unit]
  );
  const today = new Date();
  const bills: LedgerBill[] = rows.map((b) => {
    const status = String(b.status || 'Pending');
    const due = String(b.due_date || '');
    const paid = status.toLowerCase() === 'paid';
    return {
      id: String(b.id),
      bill_type: String(b.bill_type || ''),
      label: BILL_TYPES[String(b.bill_type)] || String(b.bill_type || 'Bill'),
      reference: String(b.reference || ''),
      amount: Number(b.amount || 0),
      due_date: due,
      status,
      paid_at: b.paid_at ? String(b.paid_at) : '',
      days_overdue: paid || !due ? 0 : Math.max(0, daysBetween(due, today)),
    };
  });
  const receipts = await querySql(
    `SELECT * FROM payment_receipts WHERE society_id = ? AND UPPER(unit) = ? ORDER BY paid_at DESC`,
    [societyId, unit]
  );
  const billed = money(bills.reduce((s, b) => s + b.amount, 0));
  const collected = money(
    receipts.reduce((s, r) => s + Number(r.amount || 0), 0)
  );
  const unpaid = bills.filter((b) => b.status.toLowerCase() !== 'paid' && b.due_date);
  const oldest = unpaid.map((b) => b.due_date).sort()[0] || '';
  const r0 = residents[0];
  return {
    unit,
    resident: r0
      ? {
          name: String(r0.owner_name || ''),
          phone: String(r0.phone || ''),
          block: String(r0.block || ''),
          area: Number(r0.area_sqft || 0),
        }
      : null,
    bills,
    receipts: receipts.map((r) => ({
      receipt_no: String(r.receipt_no || ''),
      amount: Number(r.amount || 0),
      method: String(r.method || ''),
      paid_at: String(r.paid_at || ''),
      bill_type: BILL_TYPES[String(r.bill_type || '')] || String(r.bill_type || ''),
    })),
    billed,
    collected,
    outstanding: money(Math.max(0, billed - collected)),
    oldest_due: oldest,
    days_overdue: oldest ? Math.max(0, daysBetween(oldest, today)) : 0,
  };
}

export interface CollectionReport {
  period: string;
  billed: number;
  collected: number;
  outstanding: number;
  collection_rate: number;
  bills: number;
  paid_bills: number;
  flats: number;
  defaulters: number;
  ageing: { bucket: string; units: number; amount: number }[];
  top_defaulters: { unit: string; name: string; amount: number; days_overdue: number }[];
}

export async function collectionReport(societyId: string, period?: string): Promise<CollectionReport> {
  const flatRows = await flatsOf(societyId);
  const bills = await querySql(`SELECT * FROM unit_bills WHERE society_id = ?`, [societyId]);
  const receipts = await querySql(`SELECT * FROM payment_receipts WHERE society_id = ?`, [societyId]);
  const inPeriod = (reference: string, dueDate: string): boolean => {
    if (!period) return true;
    if (reference.includes(`:${period}`)) return true;
    return String(dueDate || '').startsWith(period);
  };
  const scoped = bills.filter((b) => inPeriod(String(b.reference || ''), String(b.due_date || '')));
  const billed = money(scoped.reduce((s, b) => s + Number(b.amount || 0), 0));
  const paidBills = scoped.filter((b) => String(b.status || '').toLowerCase() === 'paid');
  const paidFromBills = money(paidBills.reduce((s, b) => s + Number(b.amount || 0), 0));
  const collected = period
    ? money(
        receipts
          .filter((r) => String(r.paid_at || '').startsWith(period))
          .reduce((s, r) => s + Number(r.amount || 0), 0)
      )
    : money(receipts.reduce((s, r) => s + Number(r.amount || 0), 0));
  const outstanding = money(Math.max(0, billed - paidFromBills));

  const today = new Date();
  const byUnit = new Map<string, { amount: number; days: number; name: string }>();
  for (const b of scoped) {
    if (String(b.status || '').toLowerCase() === 'paid') continue;
    const unit = String(b.unit || '').toUpperCase();
    const due = String(b.due_date || '');
    const days = due ? Math.max(0, daysBetween(due, today)) : 0;
    const cur = byUnit.get(unit) || { amount: 0, days: 0, name: String(b.resident_name || '') };
    cur.amount = money(cur.amount + Number(b.amount || 0));
    cur.days = Math.max(cur.days, days);
    if (!cur.name) cur.name = String(b.resident_name || '');
    byUnit.set(unit, cur);
  }
  const buckets = [
    { bucket: '0-30 days', min: 0, max: 30 },
    { bucket: '31-60 days', min: 31, max: 60 },
    { bucket: '61-90 days', min: 61, max: 90 },
    { bucket: '90+ days', min: 91, max: 100000 },
  ];
  const ageing = buckets.map((b) => {
    let units = 0;
    let amount = 0;
    for (const [, v] of byUnit) {
      if (v.days >= b.min && v.days <= b.max) {
        units += 1;
        amount = money(amount + v.amount);
      }
    }
    return { bucket: b.bucket, units, amount };
  });
  const top = [...byUnit.entries()]
    .map(([unit, v]) => ({ unit, name: v.name, amount: v.amount, days_overdue: v.days }))
    .sort((a, b) => b.amount - a.amount)
    .slice(0, 12);

  return {
    period: period || 'all',
    billed,
    collected,
    outstanding,
    collection_rate: billed > 0 ? Math.round((paidFromBills / billed) * 1000) / 10 : 0,
    bills: scoped.length,
    paid_bills: paidBills.length,
    flats: flatRows.length,
    defaulters: byUnit.size,
    ageing,
    top_defaulters: top,
  };
}

/** CSV the society's accountant can open in Excel or import into Tally. */
export async function duesCsv(societyId: string): Promise<string> {
  const bills = await querySql(
    `SELECT b.*, r.block AS block, r.phone AS phone FROM unit_bills b
       LEFT JOIN residents r ON r.society_id = b.society_id AND UPPER(r.unit) = UPPER(b.unit)
      WHERE b.society_id = ? ORDER BY b.due_date ASC`,
    [societyId]
  );
  const today = new Date();
  const head = [
    'Unit',
    'Block',
    'Resident',
    'Phone',
    'Bill type',
    'Reference',
    'Amount',
    'Due date',
    'Status',
    'Days overdue',
    'Paid at',
  ];
  const esc = (v: unknown): string => {
    const s = String(v ?? '');
    return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const lines = [head.join(',')];
  for (const b of bills) {
    const paid = String(b.status || '').toLowerCase() === 'paid';
    const due = String(b.due_date || '');
    lines.push(
      [
        b.unit,
        b.block,
        b.resident_name,
        b.phone,
        BILL_TYPES[String(b.bill_type || '')] || b.bill_type,
        b.reference,
        Number(b.amount || 0).toFixed(2),
        due,
        b.status,
        paid || !due ? 0 : Math.max(0, daysBetween(due, today)),
        b.paid_at,
      ]
        .map(esc)
        .join(',')
    );
  }
  return lines.join('\n');
}

export interface OfflinePayment {
  id: string;
  unit: string;
  amount: number;
  method: string;
  reference: string;
  narration: string;
  status: string;
  receipt_no: string;
  paid_on: string;
  allocated: { bill_id: string; amount: number; receipt_no: string }[];
  leftover: number;
}

async function pendingBillsOf(societyId: string, unit: string): Promise<Record<string, unknown>[]> {
  return querySql(
    `SELECT * FROM unit_bills WHERE society_id = ? AND UPPER(unit) = ?
       AND LOWER(COALESCE(status, 'Pending')) <> 'paid'
      ORDER BY due_date ASC, created_at ASC`,
    [societyId, unit.toUpperCase()]
  );
}

/** Marks one bill paid and mints its receipt. Shared by the FIFO allocator and the match queue. */
async function settleBill(societyId: string, bill: Record<string, unknown>, method: string, ref: string) {
  const billId = String(bill.id);
  const amount = Number(bill.amount || 0);
  await executeSql(
    `UPDATE unit_bills SET status = 'Paid', paid_at = ?, payment_method = ?, transaction_id = ? WHERE id = ?`,
    [new Date().toISOString(), method, ref, billId]
  );
  const receipt = await mintReceipt({
    societyId,
    billId,
    billType: String(bill.bill_type || 'maintenance'),
    unit: String(bill.unit || ''),
    residentName: String(bill.resident_name || ''),
    provider: String(bill.provider || 'SMARTAI'),
    reference: String(bill.reference || ''),
    amount,
    method,
    paymentRef: ref,
    transactionId: ref,
  });
  return { bill_id: billId, amount, receipt_no: receipt.receipt_no };
}

/**
 * Money the admin took outside the app (cash at the desk, a cheque, a UPI reference read off the
 * bank app). Allocated FIFO across that flat's oldest pending bills; anything left over stays on
 * the payment as unallocated credit instead of being silently lost.
 */
export async function recordOfflinePayment(input: {
  societyId: string;
  unit: string;
  amount: number;
  method?: string;
  reference?: string;
  narration?: string;
  paidOn?: string;
  billId?: string;
}): Promise<OfflinePayment> {
  const unit = String(input.unit || '').toUpperCase();
  const method = String(input.method || 'Cash');
  const reference = String(input.reference || '');
  const id = `pay_${crypto.randomBytes(6).toString('hex')}`;
  let remaining = money(input.amount);
  const allocated: OfflinePayment['allocated'] = [];

  if (input.billId) {
    const rows = await querySql(`SELECT * FROM unit_bills WHERE society_id = ? AND id = ? LIMIT 1`, [
      input.societyId,
      input.billId,
    ]);
    if (rows[0]) {
      const settled = await settleBill(input.societyId, rows[0], method, reference);
      allocated.push(settled);
      remaining = money(remaining - settled.amount);
    }
  } else if (unit) {
    const bills = await pendingBillsOf(input.societyId, unit);
    for (const bill of bills) {
      const amount = Number(bill.amount || 0);
      if (amount > remaining + 0.001) continue;
      const settled = await settleBill(input.societyId, bill, method, reference);
      allocated.push(settled);
      remaining = money(remaining - amount);
      if (remaining <= 0.001) break;
    }
  }

  const status = allocated.length > 0 ? 'MATCHED' : 'UNMATCHED';
  const paidOn = input.paidOn || isoDay(new Date());
  await executeSql(
    `INSERT INTO offline_payments
       (id, society_id, unit, amount, method, reference, narration, status, bill_id, receipt_no, paid_on, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      input.societyId,
      unit,
      money(input.amount),
      method,
      reference,
      String(input.narration || ''),
      status,
      allocated.map((a) => a.bill_id).join(','),
      allocated.map((a) => a.receipt_no).join(','),
      paidOn,
      new Date().toISOString(),
    ]
  );
  return {
    id,
    unit,
    amount: money(input.amount),
    method,
    reference,
    narration: String(input.narration || ''),
    status,
    receipt_no: allocated.map((a) => a.receipt_no).join(','),
    paid_on: paidOn,
    allocated,
    leftover: remaining,
  };
}

interface StatementLine {
  paid_on: string;
  amount: number;
  narration: string;
}

/**
 * Reads "date, amount, narration" out of a pasted bank/UPI statement, whatever the column order.
 * The date is cut out first, because its year is a number too and used to win the "largest number"
 * test (a Rs 999 credit was being read as Rs 2026). Transaction reference runs are dropped from
 * the narration but a flat like M-102 survives, which is what the matcher needs.
 */
export function parseStatement(text: string): StatementLine[] {
  const out: StatementLine[] = [];
  for (const raw of String(text || '').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    if (/^(date|txn|s\.?no)/i.test(line)) continue;
    const dateMatch = /(\d{1,2})[/-](\d{1,2})[/-](\d{4})|(\d{4})-(\d{2})-(\d{2})/.exec(line);
    if (!dateMatch) continue;
    const rest = line.replace(dateMatch[0], ' ');
    // Money only: a number with paise, else the biggest plain amount below a crore.
    const withPaise = [...rest.matchAll(/(\d[\d,]*\.\d{1,2})\b/g)]
      .map((m) => Number(m[1].replace(/,/g, '')))
      .filter((n) => Number.isFinite(n) && n > 0);
    const plain = [...rest.matchAll(/\b(\d[\d,]{1,9})\b/g)]
      .map((m) => Number(m[1].replace(/,/g, '')))
      .filter((n) => Number.isFinite(n) && n > 0 && n < 10000000);
    const amount = withPaise.length > 0 ? withPaise[withPaise.length - 1] : plain.length > 0 ? Math.max(...plain) : 0;
    if (!amount) continue;
    const paidOn = dateMatch[4]
      ? `${dateMatch[4]}-${dateMatch[5]}-${dateMatch[6]}`
      : `${dateMatch[3]}-${pad(Number(dateMatch[2]))}-${pad(Number(dateMatch[1]))}`;
    const narration = rest
      .replace(/\d[\d,]*\.\d{1,2}/g, ' ')
      .replace(/\b\d{6,}\b/g, ' ')
      .replace(/[|;]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    out.push({ paid_on: paidOn, amount: money(amount), narration });
  }
  return out;
}

export interface StatementImportResult {
  parsed: number;
  matched: number;
  unmatched: number;
  payments: OfflinePayment[];
}

/**
 * Every credit line is tried against the colony's pending bills: first an exact amount that only
 * one flat owes, then a unit written in the narration. Whatever cannot be proven stays in the
 * unmatched queue for a human, which is the honest behaviour for someone else's money.
 */
export async function importStatement(societyId: string, text: string): Promise<StatementImportResult> {
  const lines = parseStatement(text);
  const pending = await querySql(
    `SELECT * FROM unit_bills WHERE society_id = ? AND LOWER(COALESCE(status, 'Pending')) <> 'paid'`,
    [societyId]
  );
  const units = new Set(
    (await querySql(`SELECT unit FROM residents WHERE society_id = ?`, [societyId])).map((r) =>
      String(r.unit || '').toUpperCase()
    )
  );
  const payments: OfflinePayment[] = [];
  let matched = 0;
  for (const line of lines) {
    let unit = '';
    let billId = '';
    const exact = pending.filter((b) => money(Number(b.amount || 0)) === line.amount);
    if (exact.length === 1) {
      unit = String(exact[0].unit || '');
      billId = String(exact[0].id);
    } else {
      const tokens = line.narration.toUpperCase().match(/[A-Z0-9]{1,6}[-/]?[A-Z0-9]{1,4}/g) || [];
      for (const token of tokens) {
        const cleaned = token.replace(/[^A-Z0-9-]/g, '');
        if (units.has(cleaned)) {
          unit = cleaned;
          break;
        }
      }
      if (!unit && exact.length > 1) {
        // Several flats owe the same amount: prefer one whose unit shows up in the narration.
        const hit = exact.find((b) => line.narration.toUpperCase().includes(String(b.unit || '').toUpperCase()));
        if (hit) {
          unit = String(hit.unit || '');
          billId = String(hit.id);
        }
      }
    }
    const payment = await recordOfflinePayment({
      societyId,
      unit,
      amount: line.amount,
      method: 'UPI',
      reference: line.narration.slice(0, 60),
      narration: line.narration,
      paidOn: line.paid_on,
      billId: billId || undefined,
    });
    if (payment.allocated.length > 0) matched += 1;
    payments.push(payment);
  }
  return { parsed: lines.length, matched, unmatched: payments.length - matched, payments };
}

export async function unmatchedPayments(societyId: string): Promise<OfflinePayment[]> {
  const rows = await querySql(
    `SELECT * FROM offline_payments WHERE society_id = ? AND status = 'UNMATCHED' ORDER BY created_at DESC`,
    [societyId]
  );
  return rows.map((r) => ({
    id: String(r.id),
    unit: String(r.unit || ''),
    amount: Number(r.amount || 0),
    method: String(r.method || ''),
    reference: String(r.reference || ''),
    narration: String(r.narration || ''),
    status: String(r.status || ''),
    receipt_no: String(r.receipt_no || ''),
    paid_on: String(r.paid_on || ''),
    allocated: [],
    leftover: Number(r.amount || 0),
  }));
}

export async function matchUnmatched(
  societyId: string,
  paymentId: string,
  unit: string
): Promise<{ matched: boolean; payment?: OfflinePayment; error?: string }> {
  const rows = await querySql(`SELECT * FROM offline_payments WHERE society_id = ? AND id = ? LIMIT 1`, [
    societyId,
    paymentId,
  ]);
  const row = rows[0];
  if (!row) return { matched: false, error: 'payment not found' };
  const target = String(unit || '').toUpperCase();
  const amount = Number(row.amount || 0);
  const bills = await pendingBillsOf(societyId, target);
  const allocated: OfflinePayment['allocated'] = [];
  let remaining = money(amount);
  for (const bill of bills) {
    const billAmount = Number(bill.amount || 0);
    if (billAmount > remaining + 0.001) continue;
    const settled = await settleBill(societyId, bill, String(row.method || 'UPI'), String(row.reference || ''));
    allocated.push(settled);
    remaining = money(remaining - billAmount);
    if (remaining <= 0.001) break;
  }
  if (allocated.length === 0) return { matched: false, error: `no pending bill of ${target} fits this amount` };
  await executeSql(
    `UPDATE offline_payments SET status = 'MATCHED', unit = ?, bill_id = ?, receipt_no = ? WHERE id = ?`,
    [target, allocated.map((a) => a.bill_id).join(','), allocated.map((a) => a.receipt_no).join(','), paymentId]
  );
  return {
    matched: true,
    payment: {
      id: paymentId,
      unit: target,
      amount,
      method: String(row.method || ''),
      reference: String(row.reference || ''),
      narration: String(row.narration || ''),
      status: 'MATCHED',
      receipt_no: allocated.map((a) => a.receipt_no).join(','),
      paid_on: String(row.paid_on || ''),
      allocated,
      leftover: remaining,
    },
  };
}

export interface ImportRow {
  unit: string;
  block: string;
  name: string;
  role: 'resident' | 'guard';
  phone: string;
  email: string;
  parking: string;
  area: number;
  status: 'created' | 'skipped';
  reason?: string;
  login_id?: string;
  pin?: string;
}

/**
 * Bulk enrolment. A 400-flat colony cannot be typed in one resident at a time, so the admin pastes
 * (or uploads) a CSV and every row becomes a resident with their own issued login ID and PIN.
 * Header row optional; accepted columns: unit, block, name, role, phone, email, parking, area.
 */
export async function importResidentsCsv(
  societyId: string,
  colonyCode: string,
  csv: string
): Promise<{ created: number; skipped: number; rows: ImportRow[] }> {
  const raw = String(csv || '').split(/\r?\n/).filter((l) => l.trim().length > 0);
  const rows: ImportRow[] = [];
  if (raw.length === 0) return { created: 0, skipped: 0, rows };
  const split = (line: string): string[] => {
    const out: string[] = [];
    let cur = '';
    let quoted = false;
    for (let i = 0; i < line.length; i += 1) {
      const ch = line[i];
      if (ch === '"') {
        if (quoted && line[i + 1] === '"') {
          cur += '"';
          i += 1;
        } else quoted = !quoted;
      } else if ((ch === ',' || ch === '\t' || ch === ';') && !quoted) {
        out.push(cur.trim());
        cur = '';
      } else cur += ch;
    }
    out.push(cur.trim());
    return out;
  };
  const first = split(raw[0]).map((c) => c.toLowerCase());
  const hasHeader = first.some((c) => ['unit', 'flat', 'name', 'owner'].includes(c));
  const order = hasHeader
    ? first
    : ['unit', 'block', 'name', 'role', 'phone', 'email', 'parking', 'area'];
  const body = hasHeader ? raw.slice(1) : raw;

  for (const line of body) {
    const cells = split(line);
    const get = (key: string): string => {
      const idx = order.indexOf(key);
      return idx >= 0 ? String(cells[idx] || '').trim() : '';
    };
    const unit = get('unit') || get('flat') || '';
    const name = get('name') || get('owner') || '';
    const roleRaw = (get('role') || 'resident').toLowerCase();
    const role: 'resident' | 'guard' = roleRaw.startsWith('guard') ? 'guard' : 'resident';
    if (!unit || !name) {
      rows.push({
        unit,
        block: get('block'),
        name,
        role,
        phone: '',
        email: '',
        parking: '',
        area: 0,
        status: 'skipped',
        reason: 'unit and name are required',
      });
      continue;
    }
    const exists = await querySql(
      `SELECT id FROM residents WHERE society_id = ? AND UPPER(unit) = ? LIMIT 1`,
      [societyId, unit.toUpperCase()]
    );
    if (exists[0]) {
      rows.push({
        unit,
        block: get('block'),
        name,
        role,
        phone: get('phone'),
        email: get('email'),
        parking: get('parking'),
        area: Number(get('area') || 0),
        status: 'skipped',
        reason: 'flat already enrolled',
      });
      continue;
    }
    const residentId = `res_${crypto.randomBytes(6).toString('hex')}`;
    await executeSql(
      `INSERT INTO residents (id, society_id, unit, block, owner_name, resident_type, phone, email, parking_slot, has_pets, status, area_sqft)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 'active', ?)`,
      [
        residentId,
        societyId,
        unit.toUpperCase(),
        get('block') || unit.replace(/[^A-Za-z]/g, '').slice(0, 2).toUpperCase() || 'A',
        name,
        get('type') || 'Owner',
        get('phone'),
        get('email'),
        get('parking'),
        Number(get('area') || 0),
      ]
    );
    const credential = await issueCredential({
      societyId,
      colonyCode,
      role,
      subjectId: residentId,
      unit: unit.toUpperCase(),
      name,
      phone: get('phone'),
      issuedBy: 'bulk-import',
    });
    rows.push({
      unit: unit.toUpperCase(),
      block: get('block'),
      name,
      role,
      phone: get('phone'),
      email: get('email'),
      parking: get('parking'),
      area: Number(get('area') || 0),
      status: 'created',
      login_id: credential.login_id,
      pin: credential.pin,
    });
  }
  return {
    created: rows.filter((r) => r.status === 'created').length,
    skipped: rows.filter((r) => r.status === 'skipped').length,
    rows,
  };
}

export async function logAdminAction(input: {
  societyId: string;
  actor?: string;
  role?: string;
  method: string;
  path: string;
  summary?: string;
}): Promise<void> {
  await executeSql(
    `INSERT INTO admin_audit_log (id, society_id, actor, role, method, path, summary, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      `aud_${crypto.randomBytes(6).toString('hex')}`,
      input.societyId,
      input.actor || 'admin',
      input.role || 'admin',
      input.method,
      input.path,
      (input.summary || '').slice(0, 300),
      new Date().toISOString(),
    ]
  );
}

export async function auditTrail(societyId: string, limit = 100): Promise<Record<string, unknown>[]> {
  return querySql(
    `SELECT * FROM admin_audit_log WHERE society_id = ? ORDER BY at DESC LIMIT ?`,
    [societyId, Math.min(Math.max(limit, 1), 500)]
  );
}

export interface BackupResult {
  file: string;
  bytes: number;
  tables: number;
  inserts: number;
  taken_at: string;
}

/** A real SQL dump on disk, with the counts read back so "backup taken" is not just a promise. */
export async function runBackup(): Promise<BackupResult> {
  // A binary copy next to the dump: it restores in one step, the dump is for the accountant and for
  // moving to MySQL. Keeping both means a damaged ledger always has something exact to fall back to.
  try {
    const source = DB_LOCATION;
    if (fs.existsSync(source)) {
      const backupDir = path.join(path.dirname(source), 'backups');
      fs.mkdirSync(backupDir, { recursive: true });
      const stamp = new Date().toISOString().replace(/[:.]/g, '-');
      fs.copyFileSync(source, path.join(backupDir, `smartaisociety-${stamp}.sqlite`));
      pruneBackups(backupDir, 10);
    }
  } catch (err) {
    console.error('[smartaisociety] binary snapshot failed:', err);
  }
  const dump = await exportHostingerSqlDump();
  const dir = path.join(path.dirname(DB_LOCATION), 'backups');
  fs.mkdirSync(dir, { recursive: true });
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const file = path.join(dir, `smartaisociety-${stamp}.sql`);
  fs.writeFileSync(file, dump, 'utf8');
  const tables = (dump.match(/CREATE TABLE/gi) || []).length;
  const inserts = (dump.match(/INSERT INTO/gi) || []).length;
  return { file: path.basename(file), bytes: Buffer.byteLength(dump), tables, inserts, taken_at: new Date().toISOString() };
}

/** Keep the newest few of each kind, so the disk does not fill with old copies. */
function pruneBackups(dir: string, keep: number): void {
  try {
    const groups = ['.sqlite', '.sql'];
    for (const ext of groups) {
      const files = fs
        .readdirSync(dir)
        .filter((name) => name.endsWith(ext))
        .sort();
      for (const name of files.slice(0, Math.max(files.length - keep, 0))) {
        fs.unlinkSync(path.join(dir, name));
      }
    }
  } catch {
    /* pruning is housekeeping, never a reason to fail a backup */
  }
}

/**
 * OWNER 18 Dec 2026: the live ledger once came back malformed and there was nothing to restore from
 * automatically. A snapshot now runs by itself once a day, so the next time something goes wrong the
 * self-heal in db.ts has a good copy to fall back to.
 */
export async function dailyBackupIfDue(): Promise<BackupResult | null> {
  const dir = path.join(path.dirname(DB_LOCATION), 'backups');
  const today = new Date().toISOString().slice(0, 10);
  try {
    if (fs.existsSync(dir)) {
      const done = fs.readdirSync(dir).some((name) => name.startsWith(`smartaisociety-${today}`));
      if (done) return null;
    }
  } catch {
    /* fall through and take one */
  }
  return runBackup();
}

/** Reads the newest dump back and proves it parses: tables, inserts and the societies it holds. */
export async function verifyLatestBackup(): Promise<{
  file: string;
  bytes: number;
  tables: number;
  inserts: number;
  societies: string[];
  ok: boolean;
}> {
  const dir = path.join(path.dirname(DB_LOCATION), 'backups');
  if (!fs.existsSync(dir)) return { file: '', bytes: 0, tables: 0, inserts: 0, societies: [], ok: false };
  const files = fs
    .readdirSync(dir)
    .filter((f) => f.endsWith('.sql'))
    .sort();
  const latest = files[files.length - 1];
  if (!latest) return { file: '', bytes: 0, tables: 0, inserts: 0, societies: [], ok: false };
  const dump = fs.readFileSync(path.join(dir, latest), 'utf8');
  const tables = (dump.match(/CREATE TABLE/gi) || []).length;
  const inserts = (dump.match(/INSERT INTO/gi) || []).length;
  const societies = [...dump.matchAll(/INSERT INTO societies[^;]*?VALUES\s*\(([^)]*)\)/gi)]
    .map((m) => (m[1].match(/'([^']+)'/g) || [])[1] || '')
    .map((s) => s.replace(/'/g, ''))
    .filter(Boolean)
    .slice(0, 10);
  return {
    file: latest,
    bytes: Buffer.byteLength(dump),
    tables,
    inserts,
    societies,
    ok: tables > 0 && inserts > 0,
  };
}
/* deploy nudge 17:33:11Z */
