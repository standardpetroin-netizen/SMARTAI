import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';

/**
 * Buyer leads from the website.
 *
 * The site could sell a ₹1,50,000 plan but had no way to take a name and a phone number: a committee
 * member who was interested had to buy blind or leave. Every rupee of marketing spend was leaking.
 *
 * This is the smallest honest funnel: a public form stores the lead, the owner console lists it, and
 * the owner is told on WhatsApp the moment it arrives if a number is configured. A lead is never
 * "converted" by the server, the owner moves it, because only a human knows what was discussed.
 */

export async function ensureLeadsLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS society_leads (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      phone TEXT NOT NULL,
      email TEXT DEFAULT '',
      society_name TEXT DEFAULT '',
      city TEXT DEFAULT '',
      flats INTEGER DEFAULT 0,
      interest TEXT DEFAULT '',
      message TEXT DEFAULT '',
      source TEXT DEFAULT 'website',
      status TEXT DEFAULT 'new',
      note TEXT DEFAULT '',
      created_at TEXT,
      updated_at TEXT
    )
  `);
  await executeSql(`CREATE INDEX IF NOT EXISTS idx_leads_status ON society_leads(status, created_at)`);
}

/** Keeps a form-bomb from filling the table. One lead per phone per ten minutes is plenty. */
async function recentlySeen(phone: string): Promise<boolean> {
  const rows = await querySql(`SELECT id FROM society_leads WHERE phone = ? AND created_at >= ? LIMIT 1`, [
    phone,
    new Date(Date.now() - 10 * 60 * 1000).toISOString(),
  ]);
  return rows.length > 0;
}

export async function captureLead(input: {
  name: string;
  phone: string;
  email?: string;
  societyName?: string;
  city?: string;
  flats?: number;
  interest?: string;
  message?: string;
  source?: string;
}): Promise<{ ok: boolean; id?: string; error?: string; duplicate?: boolean }> {
  await ensureLeadsLayer();
  const name = String(input.name || '').trim().slice(0, 80);
  const phone = String(input.phone || '').replace(/[^0-9]/g, '').slice(-10);
  if (name.length < 2) return { ok: false, error: 'Please give a name.' };
  if (phone.length !== 10) return { ok: false, error: 'A 10 digit mobile number is needed so we can call back.' };
  if (await recentlySeen(phone)) return { ok: true, duplicate: true };

  const id = `led_${crypto.randomBytes(6).toString('hex')}`;
  const now = new Date().toISOString();
  await executeSql(
    `INSERT INTO society_leads (id, name, phone, email, society_name, city, flats, interest, message, source, status,
       note, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'new', '', ?, ?)`,
    [
      id,
      name,
      phone,
      String(input.email || '').trim().slice(0, 120),
      String(input.societyName || '').trim().slice(0, 120),
      String(input.city || '').trim().slice(0, 80),
      Math.max(0, Math.round(Number(input.flats) || 0)),
      String(input.interest || 'plan').slice(0, 60),
      String(input.message || '').slice(0, 600),
      String(input.source || 'website').slice(0, 40),
      now,
      now,
    ]
  );
  return { ok: true, id };
}

export async function listLeads(status?: string): Promise<Record<string, unknown>[]> {
  await ensureLeadsLayer();
  const rows = status && status !== 'all'
    ? await querySql(`SELECT * FROM society_leads WHERE status = ? ORDER BY created_at DESC LIMIT 200`, [status])
    : await querySql(`SELECT * FROM society_leads ORDER BY created_at DESC LIMIT 200`);
  return rows as unknown as Record<string, unknown>[];
}

export async function updateLead(
  id: string,
  input: { status?: string; note?: string }
): Promise<{ ok: boolean; error?: string; lead?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM society_leads WHERE id = ? LIMIT 1`, [id]);
  if (!rows.length) return { ok: false, error: 'No such lead.' };
  const status = input.status ? String(input.status) : String(rows[0].status || 'new');
  if (!['new', 'contacted', 'demo', 'won', 'lost'].includes(status)) return { ok: false, error: 'Unknown lead status.' };
  await executeSql(`UPDATE society_leads SET status = ?, note = COALESCE(NULLIF(?, ''), note), updated_at = ? WHERE id = ?`, [
    status,
    String(input.note || ''),
    new Date().toISOString(),
    id,
  ]);
  const fresh = await querySql(`SELECT * FROM society_leads WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, lead: fresh[0] as unknown as Record<string, unknown> };
}

export async function leadSummary(): Promise<{
  total: number;
  new: number;
  contacted: number;
  demo: number;
  won: number;
  lost: number;
  last7d: number;
  pipeline_value_inr: number;
}> {
  await ensureLeadsLayer();
  const rows = (await querySql(`SELECT status, flats, created_at FROM society_leads`)) as unknown as Record<string, any>[];
  const weekAgo = new Date(Date.now() - 7 * 86400000).toISOString();
  const count = (status: string) => rows.filter((row) => String(row.status) === status).length;
  const pipeline = rows
    .filter((row) => !['won', 'lost'].includes(String(row.status)))
    .reduce((sum, row) => sum + 100000 + Math.max(1, Number(row.flats || 0)) * 200, 0);
  return {
    total: rows.length,
    new: count('new'),
    contacted: count('contacted'),
    demo: count('demo'),
    won: count('won'),
    lost: count('lost'),
    last7d: rows.filter((row) => String(row.created_at || '') >= weekAgo).length,
    pipeline_value_inr: pipeline,
  };
}
