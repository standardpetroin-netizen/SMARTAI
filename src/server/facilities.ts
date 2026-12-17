import crypto from 'crypto';

import { executeSql, querySql } from './db.js';

/**
 * Amenities with money attached, and the water a tanker actually delivers.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro". Two gaps were left in the amenity and
 * water side of that list, and both are places where a colony quietly loses money or trust:
 *
 *   1. A clubhouse slot is not a booking until it is paid, and a cancellation is not fair unless the
 *      refund rule is written down. So a booking carries a fee, a payment, a refund policy in hours,
 *      a refund amount computed from that policy, and a receipt number that the books can trace.
 *   2. A water tanker is accepted on evidence, not on the driver's word: volume, TDS and pH are
 *      recorded at the gate, the TDS decides ACCEPTED / CONDITIONAL / REJECTED, and a rejected
 *      tanker is not billed.
 *
 * Honest limit: the TDS bands below are the usual drinking-water guidance (IS 10500 puts the
 * acceptable TDS limit at 500 mg/L, with 2,000 as the outer limit when no better source exists).
 * A colony can change them, and the reading itself comes from the guard's meter, not from here.
 */

export async function ensureFacilitiesLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS amenity_slots (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      name TEXT NOT NULL,
      fee_inr REAL DEFAULT 0,
      capacity INTEGER DEFAULT 1,
      refund_hours INTEGER DEFAULT 24,
      refund_percent_before REAL DEFAULT 100,
      refund_percent_after REAL DEFAULT 50,
      open_from TEXT DEFAULT '06:00',
      open_to TEXT DEFAULT '23:00',
      status TEXT DEFAULT 'ACTIVE'
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS amenity_bookings (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      amenity_id TEXT,
      amenity_name TEXT,
      unit TEXT NOT NULL,
      booked_for TEXT NOT NULL,
      slot TEXT,
      guests INTEGER DEFAULT 1,
      fee_inr REAL DEFAULT 0,
      paid_inr REAL DEFAULT 0,
      refund_inr REAL DEFAULT 0,
      payment_ref TEXT,
      receipt_no TEXT,
      status TEXT DEFAULT 'PENDING_PAYMENT',
      refund_rule TEXT,
      created_at TEXT,
      cancelled_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS water_tankers (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      tanker_no TEXT,
      supplier TEXT,
      source TEXT,
      litres REAL,
      tds_ppm REAL,
      ph REAL,
      verdict TEXT,
      billed_inr REAL DEFAULT 0,
      logged_by TEXT,
      notes TEXT,
      logged_at TEXT
    )
  `);
}

const id = (prefix: string) => `${prefix}_${crypto.randomBytes(5).toString('hex')}`;
const now = () => new Date().toISOString();

/* ------------------------------------------------------------------ amenities */

export async function saveAmenity(
  societyId: string,
  input: {
    id?: string;
    name: string;
    fee_inr?: number;
    capacity?: number;
    refund_hours?: number;
    refund_percent_before?: number;
    refund_percent_after?: number;
    open_from?: string;
    open_to?: string;
  }
): Promise<{ ok: boolean; error?: string; amenity?: Record<string, unknown> }> {
  if (!String(input.name || '').trim()) return { ok: false, error: 'Give the amenity a name.' };
  const amenityId = input.id || id('amn');
  const values = [
    String(input.name).trim(),
    Number(input.fee_inr ?? 0),
    Math.max(1, Number(input.capacity ?? 1)),
    Math.max(0, Number(input.refund_hours ?? 24)),
    Number(input.refund_percent_before ?? 100),
    Number(input.refund_percent_after ?? 50),
    String(input.open_from || '06:00'),
    String(input.open_to || '23:00'),
  ];
  const existing = await querySql(`SELECT id FROM amenity_slots WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, amenityId]);
  if (existing[0]) {
    await executeSql(
      `UPDATE amenity_slots SET name = ?, fee_inr = ?, capacity = ?, refund_hours = ?, refund_percent_before = ?,
        refund_percent_after = ?, open_from = ?, open_to = ? WHERE society_id = ? AND id = ?`,
      [...values, societyId, amenityId]
    );
  } else {
    await executeSql(
      `INSERT INTO amenity_slots (id, society_id, name, fee_inr, capacity, refund_hours, refund_percent_before,
        refund_percent_after, open_from, open_to, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE')`,
      [amenityId, societyId, ...values]
    );
  }
  const rows = await querySql(`SELECT * FROM amenity_slots WHERE id = ? LIMIT 1`, [amenityId]);
  return { ok: true, amenity: rows[0] };
}

export async function listAmenities(societyId: string): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM amenity_slots WHERE society_id = ? ORDER BY name LIMIT 50`, [societyId]);
}

/** Capacity is per amenity per date and slot, so two flats cannot hold the same hall at 7pm. */
export async function amenityAvailability(
  societyId: string,
  amenityId: string,
  bookedFor: string
): Promise<{ capacity: number; taken: number; free: number; slots: { slot: string; taken: number; free: number }[] }> {
  const amenityRows = await querySql(`SELECT * FROM amenity_slots WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, amenityId]);
  const amenity = amenityRows[0];
  const capacity = Math.max(1, Number(amenity?.capacity || 1));
  const bookings = await querySql(
    `SELECT slot, COALESCE(SUM(guests), 1) AS used FROM amenity_bookings
      WHERE society_id = ? AND amenity_id = ? AND booked_for = ? AND status != 'CANCELLED' GROUP BY slot`,
    [societyId, amenityId, bookedFor]
  );
  const used = new Map<string, number>();
  let taken = 0;
  for (const b of bookings) {
    used.set(String(b.slot || ''), Number(b.used || 0));
    taken += Number(b.used || 0);
  }
  const openFrom = String(amenity?.open_from || '06:00');
  const openTo = String(amenity?.open_to || '23:00');
  const startHour = Number(openFrom.slice(0, 2));
  const endHour = Number(openTo.slice(0, 2));
  const slots: { slot: string; taken: number; free: number }[] = [];
  for (let h = startHour; h < endHour; h += 1) {
    const slot = `${String(h).padStart(2, '0')}:00-${String(h + 1).padStart(2, '0')}:00`;
    const inUse = used.get(slot) || 0;
    slots.push({ slot, taken: inUse, free: Math.max(0, capacity - inUse) });
  }
  return { capacity, taken, free: Math.max(0, capacity - taken), slots };
}

export interface BookingResult {
  ok: boolean;
  error?: string;
  booking?: Record<string, unknown>;
  needs_payment?: number;
}

/**
 * A booking starts unpaid. It becomes real when the money lands, which is what stops a hall being
 * blocked for weeks by people who never intended to pay.
 */
export async function bookAmenity(
  societyId: string,
  input: { amenity_id: string; unit: string; booked_for: string; slot: string; guests?: number }
): Promise<BookingResult> {
  const amenityRows = await querySql(`SELECT * FROM amenity_slots WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, input.amenity_id]);
  const amenity = amenityRows[0];
  if (!amenity) return { ok: false, error: 'No such amenity in this colony.' };
  const availability = await amenityAvailability(societyId, String(input.amenity_id), String(input.booked_for));
  const slotRow = availability.slots.find((s) => s.slot === String(input.slot));
  if (!slotRow) return { ok: false, error: 'That slot is outside the amenity timings.' };
  const guests = Math.max(1, Number(input.guests || 1));
  if (slotRow.free < guests) {
    return { ok: false, error: `${input.slot} has ${slotRow.free} place(s) left on ${input.booked_for}.` };
  }
  const bookingId = id('bkg');
  const fee = Number(amenity.fee_inr || 0);
  await executeSql(
    `INSERT INTO amenity_bookings (id, society_id, amenity_id, amenity_name, unit, booked_for, slot, guests, fee_inr,
       paid_inr, refund_inr, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 'PENDING_PAYMENT', ?)`,
    [
      bookingId,
      societyId,
      String(input.amenity_id),
      String(amenity.name),
      String(input.unit || '').toUpperCase(),
      String(input.booked_for),
      String(input.slot),
      guests,
      fee,
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM amenity_bookings WHERE id = ? LIMIT 1`, [bookingId]);
  return { ok: true, booking: rows[0], needs_payment: fee };
}

/** Paying is what confirms the slot, and the receipt number is the resident's proof. */
export async function payBooking(
  societyId: string,
  bookingId: string,
  input: { method?: string; reference?: string; amount?: number }
): Promise<{ ok: boolean; error?: string; booking?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM amenity_bookings WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, bookingId]);
  const booking = rows[0];
  if (!booking) return { ok: false, error: 'Booking not found.' };
  if (String(booking.status) === 'CANCELLED') return { ok: false, error: 'This booking was cancelled.' };
  if (Number(booking.paid_inr || 0) > 0) return { ok: true, booking };
  const due = Number(booking.fee_inr || 0);
  const amount = Number(input.amount ?? due);
  if (amount + 0.01 < due) return { ok: false, error: `₹${due} is due for this slot.` };
  const receipt = `AMN-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
  await executeSql(
    `UPDATE amenity_bookings SET paid_inr = ?, payment_ref = ?, receipt_no = ?, status = 'CONFIRMED' WHERE id = ?`,
    [amount, String(input.reference || input.method || 'UPI'), receipt, bookingId]
  );
  const updated = await querySql(`SELECT * FROM amenity_bookings WHERE id = ? LIMIT 1`, [bookingId]);
  return { ok: true, booking: updated[0] };
}

/**
 * The refund is not a favour, it is the rule the colony set: full refund before the cut-off, part
 * after it. The booking keeps the rule it was cancelled under, so the money can be explained later.
 */
export async function cancelBooking(
  societyId: string,
  bookingId: string,
  when = new Date()
): Promise<{ ok: boolean; error?: string; refund_inr?: number; rule?: string; booking?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM amenity_bookings WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, bookingId]);
  const booking = rows[0];
  if (!booking) return { ok: false, error: 'Booking not found.' };
  if (String(booking.status) === 'CANCELLED') return { ok: false, error: 'Already cancelled.' };
  const amenityRows = await querySql(`SELECT * FROM amenity_slots WHERE id = ? LIMIT 1`, [String(booking.amenity_id)]);
  const amenity = amenityRows[0] || {};
  const refundHours = Number(amenity.refund_hours ?? 24);
  const beforePct = Number(amenity.refund_percent_before ?? 100);
  const afterPct = Number(amenity.refund_percent_after ?? 50);
  const startOfBooking = new Date(`${String(booking.booked_for)}T${String(booking.slot || '00:00').slice(0, 5)}:00`);
  const hoursAhead = (startOfBooking.getTime() - when.getTime()) / 3600000;
  const paid = Number(booking.paid_inr || 0);
  const percent = hoursAhead >= refundHours ? beforePct : afterPct;
  const refund = Math.round((paid * percent) / 100);
  const rule = `Cancelled ${hoursAhead >= refundHours ? 'more' : 'less'} than ${refundHours}h before the slot: ${percent}% of ₹${paid}`;
  await executeSql(
    `UPDATE amenity_bookings SET status = 'CANCELLED', refund_inr = ?, refund_rule = ?, cancelled_at = ? WHERE id = ?`,
    [refund, rule, now(), bookingId]
  );
  const updated = await querySql(`SELECT * FROM amenity_bookings WHERE id = ? LIMIT 1`, [bookingId]);
  return { ok: true, refund_inr: refund, rule, booking: updated[0] };
}

export async function listBookings(societyId: string, unit?: string): Promise<Record<string, unknown>[]> {
  if (unit) {
    return await querySql(
      `SELECT * FROM amenity_bookings WHERE society_id = ? AND UPPER(unit) = UPPER(?) ORDER BY booked_for DESC, slot LIMIT 100`,
      [societyId, unit]
    );
  }
  return await querySql(`SELECT * FROM amenity_bookings WHERE society_id = ? ORDER BY booked_for DESC, slot LIMIT 200`, [societyId]);
}

/* -------------------------------------------------------------- water tankers */

export interface TankerVerdict {
  verdict: 'ACCEPTED' | 'CONDITIONAL' | 'REJECTED';
  reason: string;
}

/**
 * IS 10500 keeps drinking water under 500 mg/L TDS, and allows up to 2,000 only when no better
 * source exists. A tanker outside that is not water a colony should pay for.
 */
export function judgeTanker(tdsPpm: number, ph?: number): TankerVerdict {
  if (!Number.isFinite(tdsPpm) || tdsPpm <= 0) return { verdict: 'REJECTED', reason: 'No TDS reading, so the load cannot be accepted.' };
  if (ph !== undefined && Number.isFinite(ph) && (ph < 6.5 || ph > 8.5)) {
    return { verdict: 'REJECTED', reason: `pH ${ph} is outside the 6.5 to 8.5 band for drinking water.` };
  }
  if (tdsPpm <= 500) return { verdict: 'ACCEPTED', reason: `TDS ${tdsPpm} mg/L is within the 500 mg/L limit.` };
  if (tdsPpm <= 2000) return { verdict: 'CONDITIONAL', reason: `TDS ${tdsPpm} mg/L is above 500 but within the 2,000 outer limit. Accept only if no better source is available.` };
  return { verdict: 'REJECTED', reason: `TDS ${tdsPpm} mg/L is above the 2,000 mg/L outer limit.` };
}

export async function logTanker(
  societyId: string,
  input: {
    tanker_no?: string;
    supplier?: string;
    source?: string;
    litres?: number;
    tds_ppm: number;
    ph?: number;
    billed_inr?: number;
    logged_by?: string;
    notes?: string;
  }
): Promise<{ ok: boolean; error?: string; tanker?: Record<string, unknown>; verdict?: TankerVerdict }> {
  const verdict = judgeTanker(Number(input.tds_ppm), input.ph !== undefined ? Number(input.ph) : undefined);
  const tankerId = id('tnk');
  const billed = verdict.verdict === 'REJECTED' ? 0 : Number(input.billed_inr || 0);
  await executeSql(
    `INSERT INTO water_tankers (id, society_id, tanker_no, supplier, source, litres, tds_ppm, ph, verdict, billed_inr,
       logged_by, notes, logged_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      tankerId,
      societyId,
      String(input.tanker_no || ''),
      String(input.supplier || ''),
      String(input.source || ''),
      Number(input.litres || 0),
      Number(input.tds_ppm || 0),
      input.ph !== undefined ? Number(input.ph) : null,
      verdict.verdict,
      billed,
      String(input.logged_by || ''),
      String(input.notes || ''),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM water_tankers WHERE id = ? LIMIT 1`, [tankerId]);
  return { ok: true, tanker: rows[0], verdict };
}

export async function tankerLog(societyId: string, limit = 60): Promise<{
  entries: Record<string, unknown>[];
  litres_accepted: number;
  litres_rejected: number;
  billed_inr: number;
}> {
  const entries = await querySql(`SELECT * FROM water_tankers WHERE society_id = ? ORDER BY logged_at DESC LIMIT ?`, [societyId, limit]);
  let accepted = 0;
  let rejected = 0;
  let billed = 0;
  for (const e of entries) {
    const litres = Number(e.litres || 0);
    if (String(e.verdict) === 'REJECTED') rejected += litres;
    else accepted += litres;
    billed += Number(e.billed_inr || 0);
  }
  return { entries, litres_accepted: accepted, litres_rejected: rejected, billed_inr: billed };
}
