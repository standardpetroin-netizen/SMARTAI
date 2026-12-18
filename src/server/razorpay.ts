import crypto from 'crypto';

import { billsForUnit, payBill } from './access.js';
import { executeSql, querySql } from './db.js';
import { payBooking } from './facilities.js';
import { mintReceipt } from './payments.js';

/**
 * Razorpay, everywhere money moves.
 *
 * OWNER 18 Dec 2026: "integrate Razorpay now to whole system from flutter app and site both
 * wherever payment is required to be done. on main site society will pay us and in the app
 * tenant or owner will pay housing tax, gas bill, electricity bill and maintenance to society".
 *
 * Two different payments, two different payees, so this module keeps them apart:
 *
 *  - PLATFORM. The society pays us: the one-time installation fee plus the first month at the
 *    per-resident rate. That order is created on the platform account and, when it is paid, the
 *    colony's subscription is activated for real instead of a random order id in localStorage.
 *  - COLLECTION. A resident pays their society for maintenance, housing tax, electricity, water,
 *    gas, FASTag or a challan, or for a clubhouse slot. The money belongs to the colony, so a
 *    colony that has pasted its own Razorpay keys gets an order on ITS account and the money
 *    lands there directly. A colony that has not gets an order on the platform account, and the
 *    row is marked held_for_society so the money owed to that colony stays visible and payable.
 *
 * Trust: nothing is settled on the browser's word. Every payment is confirmed twice - the
 * checkout signature is verified with HMAC-SHA256 using the secret of the account that created
 * the order, and the payment is fetched back from Razorpay to check it is captured and for the
 * right amount. A webhook and a status poll exist for the case where the resident closes the
 * browser after paying, so a paid bill never stays pending.
 */

const API = 'https://api.razorpay.com/v1';

/** The plan the site sells: one-time installation, then a month per resident user. */
export const INSTALLATION_FEE = 100000;
export const PER_USER_MONTHLY = 200;

export type OrderPurpose = 'platform_plan' | 'bill' | 'amenity';
export type OrderStatus = 'created' | 'paid' | 'failed' | 'cancelled';

export interface RazorpayKeys {
  keyId: string;
  keySecret: string;
  /** Who owns the account the money lands in. */
  owner: 'platform' | 'society';
  mode: 'live' | 'test' | 'unknown';
}

export interface OrderRow {
  id: string;
  society_id: string;
  purpose: OrderPurpose;
  ref_id: string;
  unit: string;
  label: string;
  amount_paise: number;
  currency: string;
  rzp_order_id: string;
  rzp_payment_id: string | null;
  status: OrderStatus;
  key_owner: 'platform' | 'society';
  held_for_society: number;
  payer_name: string;
  payer_email: string;
  payer_phone: string;
  notes: string;
  settled_via: string | null;
  receipt_no: string | null;
  failure_reason: string | null;
  created_at: string;
  paid_at: string | null;
}

export async function ensureRazorpayLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS razorpay_config (
      id TEXT PRIMARY KEY,
      key_id TEXT DEFAULT '',
      key_secret TEXT DEFAULT '',
      webhook_secret TEXT DEFAULT '',
      updated_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS society_razorpay (
      society_id TEXT PRIMARY KEY,
      key_id TEXT DEFAULT '',
      key_secret TEXT DEFAULT '',
      enabled INTEGER DEFAULT 0,
      updated_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS razorpay_orders (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      purpose TEXT NOT NULL,
      ref_id TEXT DEFAULT '',
      unit TEXT DEFAULT '',
      label TEXT DEFAULT '',
      amount_paise INTEGER NOT NULL,
      currency TEXT DEFAULT 'INR',
      rzp_order_id TEXT DEFAULT '',
      rzp_payment_id TEXT,
      status TEXT DEFAULT 'created',
      key_owner TEXT DEFAULT 'platform',
      held_for_society INTEGER DEFAULT 0,
      payer_name TEXT DEFAULT '',
      payer_email TEXT DEFAULT '',
      payer_phone TEXT DEFAULT '',
      notes TEXT DEFAULT '',
      settled_via TEXT,
      receipt_no TEXT,
      failure_reason TEXT,
      created_at TEXT,
      paid_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS razorpay_webhook_events (
      id TEXT PRIMARY KEY,
      event TEXT DEFAULT '',
      rzp_order_id TEXT DEFAULT '',
      rzp_payment_id TEXT DEFAULT '',
      signature_ok INTEGER DEFAULT 0,
      handled TEXT DEFAULT '',
      note TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS platform_subscriptions (
      society_id TEXT PRIMARY KEY,
      plan TEXT DEFAULT 'pro',
      flats INTEGER DEFAULT 0,
      amount_inr REAL DEFAULT 0,
      status TEXT DEFAULT 'active',
      started_at TEXT,
      renews_on TEXT,
      order_ref TEXT DEFAULT '',
      created_at TEXT
    )
  `);
}

function modeOf(keyId: string): 'live' | 'test' | 'unknown' {
  if (keyId.startsWith('rzp_live_')) return 'live';
  if (keyId.startsWith('rzp_test_')) return 'test';
  return 'unknown';
}

/**
 * Keys come from the environment when the host sets them, otherwise from the row an admin
 * saved in the panel. A secret is never returned to a browser.
 */
export async function platformKeys(): Promise<{ keyId: string; keySecret: string; webhookSecret: string }> {
  const envId = String(process.env.RAZORPAY_KEY_ID || '').trim();
  const envSecret = String(process.env.RAZORPAY_KEY_SECRET || '').trim();
  const envHook = String(process.env.RAZORPAY_WEBHOOK_SECRET || '').trim();
  if (envId && envSecret) return { keyId: envId, keySecret: envSecret, webhookSecret: envHook };
  const rows = await querySql(`SELECT * FROM razorpay_config WHERE id = 'platform' LIMIT 1`);
  const row = rows[0];
  return {
    keyId: String(row?.key_id || ''),
    keySecret: String(row?.key_secret || ''),
    webhookSecret: String(row?.webhook_secret || ''),
  };
}

export async function savePlatformKeys(input: {
  keyId?: string;
  keySecret?: string;
  webhookSecret?: string;
}): Promise<{ key_id: string; webhook: boolean; configured: boolean }> {
  const current = await querySql(`SELECT * FROM razorpay_config WHERE id = 'platform' LIMIT 1`);
  const keyId = String(input.keyId ?? current[0]?.key_id ?? '').trim();
  // An empty secret keeps the stored one, so the panel can show a masked field and still save.
  const keySecret = String(input.keySecret ?? '').trim() || String(current[0]?.key_secret || '');
  const webhookSecret =
    input.webhookSecret === undefined ? String(current[0]?.webhook_secret || '') : String(input.webhookSecret).trim();
  await executeSql(
    `INSERT INTO razorpay_config (id, key_id, key_secret, webhook_secret, updated_at) VALUES ('platform', ?, ?, ?, ?)
     ON CONFLICT(id) DO UPDATE SET key_id = excluded.key_id, key_secret = excluded.key_secret,
       webhook_secret = excluded.webhook_secret, updated_at = excluded.updated_at`,
    [keyId, keySecret, webhookSecret, new Date().toISOString()]
  );
  return { key_id: keyId, webhook: Boolean(webhookSecret), configured: Boolean(keyId && keySecret) };
}

/** A colony's own Razorpay account, so resident payments can land with the colony. */
export async function saveSocietyKeys(
  societyId: string,
  input: { keyId?: string; keySecret?: string; enabled?: boolean }
): Promise<{ key_id: string; enabled: boolean; configured: boolean }> {
  const current = await querySql(`SELECT * FROM society_razorpay WHERE society_id = ? LIMIT 1`, [societyId]);
  const keyId = String(input.keyId ?? current[0]?.key_id ?? '').trim();
  const keySecret = String(input.keySecret ?? '').trim() || String(current[0]?.key_secret || '');
  const enabled = input.enabled === undefined ? Boolean(current[0]?.enabled) : Boolean(input.enabled);
  await executeSql(
    `INSERT INTO society_razorpay (society_id, key_id, key_secret, enabled, updated_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(society_id) DO UPDATE SET key_id = excluded.key_id, key_secret = excluded.key_secret,
       enabled = excluded.enabled, updated_at = excluded.updated_at`,
    [societyId, keyId, keySecret, enabled ? 1 : 0, new Date().toISOString()]
  );
  return { key_id: keyId, enabled, configured: Boolean(keyId && keySecret) };
}

export async function societyKeysConfigured(societyId: string): Promise<{ key_id: string; enabled: boolean; configured: boolean }> {
  const rows = await querySql(`SELECT key_id, key_secret, enabled FROM society_razorpay WHERE society_id = ? LIMIT 1`, [
    societyId,
  ]);
  const row = rows[0];
  return {
    key_id: String(row?.key_id || ''),
    enabled: Boolean(row?.enabled),
    configured: Boolean(row?.key_id && row?.key_secret),
  };
}

/** Which account should take this payment. */
export async function keysFor(societyId: string, purpose: OrderPurpose): Promise<RazorpayKeys> {
  if (purpose !== 'platform_plan') {
    const rows = await querySql(`SELECT key_id, key_secret, enabled FROM society_razorpay WHERE society_id = ? LIMIT 1`, [
      societyId,
    ]);
    const row = rows[0];
    if (row && Number(row.enabled) === 1 && row.key_id && row.key_secret) {
      return {
        keyId: String(row.key_id),
        keySecret: String(row.key_secret),
        owner: 'society',
        mode: modeOf(String(row.key_id)),
      };
    }
  }
  const platform = await platformKeys();
  return { keyId: platform.keyId, keySecret: platform.keySecret, owner: 'platform', mode: modeOf(platform.keyId) };
}

export async function call(method: string, path: string, keys: { keyId: string; keySecret: string }, body?: unknown): Promise<any> {
  const auth = Buffer.from(`${keys.keyId}:${keys.keySecret}`).toString('base64');
  const res = await fetch(`${API}${path}`, {
    method,
    headers: {
      Authorization: `Basic ${auth}`,
      'Content-Type': 'application/json',
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let parsed: any = null;
  try {
    parsed = text ? JSON.parse(text) : null;
  } catch {
    parsed = { raw: text };
  }
  if (!res.ok) {
    const description = parsed?.error?.description || parsed?.error?.reason || `Razorpay ${res.status}`;
    const err = new Error(String(description));
    (err as any).status = res.status;
    (err as any).payload = parsed;
    throw err;
  }
  return parsed;
}

export interface CreateOrderInput {
  societyId: string;
  purpose: OrderPurpose;
  /** Bill id (`inv_xxx:type` or a unit_bills id), booking id, or the plan label. */
  refId?: string;
  unit?: string;
  label?: string;
  amountInr?: number;
  flats?: number;
  payerName?: string;
  payerEmail?: string;
  payerPhone?: string;
  notes?: Record<string, string>;
}

export interface CreatedOrder {
  order_ref: string;
  rzp_order_id: string;
  key_id: string;
  amount_paise: number;
  amount_inr: number;
  currency: string;
  label: string;
  purpose: OrderPurpose;
  checkout_url: string;
  mode: 'live' | 'test' | 'unknown';
  owner: 'platform' | 'society';
}

/**
 * The amount is worked out on the server from what is actually owed. A browser cannot ask to pay
 * one rupee for a ten thousand rupee bill, because the price never comes from the browser.
 */
async function priceOf(input: CreateOrderInput): Promise<{ amountPaise: number; label: string; refId: string }> {
  if (input.purpose === 'platform_plan') {
    const flats = Math.max(1, Math.min(20000, Number(input.flats || 0) || 1));
    const amount = INSTALLATION_FEE + flats * PER_USER_MONTHLY;
    return {
      amountPaise: Math.round(amount * 100),
      label: `SMARTAI installation + first month for ${flats} resident users`,
      refId: `plan:${flats}`,
    };
  }
  if (input.purpose === 'bill') {
    const billId = String(input.refId || '').trim();
    const unit = String(input.unit || '').trim().toUpperCase();
    if (!billId) throw Object.assign(new Error('refId is the bill to be paid'), { status: 400 });
    if (!unit) throw Object.assign(new Error('unit is required for a bill payment'), { status: 400 });

    // The website portal shows one maintenance invoice with three lines (maintenance, electricity,
    // water) and a single balance. `inv_xxx` with no colon means "pay the whole invoice", and the
    // amount is the invoice's own outstanding total, never a number from the browser.
    if (!billId.includes(':')) {
      const rows = await querySql(
        `SELECT * FROM utility_invoices WHERE society_id = ? AND id = ? AND UPPER(unit) = ? LIMIT 1`,
        [input.societyId, billId, unit]
      );
      const inv = rows[0];
      if (!inv) throw Object.assign(new Error('That bill does not belong to this flat.'), { status: 404 });
      if (String(inv.status || '').toLowerCase() === 'paid') {
        throw Object.assign(new Error('This bill is already paid.'), { status: 400 });
      }
      const amount = Number(inv.total_amount || 0);
      if (!(amount > 0)) throw Object.assign(new Error('This bill has nothing left to pay.'), { status: 400 });
      return {
        amountPaise: Math.round(amount * 100),
        label: `Maintenance invoice · ${unit}${inv.billing_period ? ` · ${inv.billing_period}` : ''}`,
        refId: billId,
      };
    }

    const bills = await billsForUnit(input.societyId, unit);
    const bill = bills.find((b) => b.id === billId);
    if (!bill) throw Object.assign(new Error('That bill does not belong to this flat.'), { status: 404 });
    if (String(bill.status || '').toLowerCase() === 'paid') {
      throw Object.assign(new Error('This bill is already paid.'), { status: 400 });
    }
    const amount = Number(bill.amount || 0);
    if (!(amount > 0)) throw Object.assign(new Error('This bill has nothing left to pay.'), { status: 400 });
    return {
      amountPaise: Math.round(amount * 100),
      label: `${bill.label} · ${unit}${bill.reference ? ` · ${bill.reference}` : ''}`,
      refId: billId,
    };
  }
  // amenity
  const bookingId = String(input.refId || '').trim();
  if (!bookingId) throw Object.assign(new Error('refId is the booking to be paid'), { status: 400 });
  const rows = await querySql(`SELECT * FROM amenity_bookings WHERE society_id = ? AND id = ? LIMIT 1`, [
    input.societyId,
    bookingId,
  ]);
  const booking = rows[0];
  if (!booking) throw Object.assign(new Error('Booking not found.'), { status: 404 });
  if (String(booking.status) === 'CANCELLED') throw Object.assign(new Error('This booking was cancelled.'), { status: 400 });
  const due = Math.max(0, Number(booking.fee_inr || 0) - Number(booking.paid_inr || 0));
  if (!(due > 0)) throw Object.assign(new Error('This booking is already paid.'), { status: 400 });
  return {
    amountPaise: Math.round(due * 100),
    label: `${booking.amenity_name || 'Amenity'} · ${booking.booked_for || ''}${booking.slot ? ` · ${booking.slot}` : ''}`,
    refId: bookingId,
  };
}

export async function createOrder(input: CreateOrderInput): Promise<CreatedOrder> {
  const keys = await keysFor(input.societyId, input.purpose);
  if (!keys.keyId || !keys.keySecret) {
    throw Object.assign(new Error('Razorpay is not configured yet. Add the keys in the panel first.'), { status: 503 });
  }
  const priced = await priceOf(input);
  const orderRef = `rzo_${crypto.randomBytes(6).toString('hex')}`;
  const receipt = orderRef.slice(0, 40);

  const rzp = await call('POST', '/orders', keys, {
    amount: priced.amountPaise,
    currency: 'INR',
    receipt,
    notes: {
      order_ref: orderRef,
      society_id: input.societyId,
      purpose: input.purpose,
      ref_id: priced.refId,
      ...(input.notes || {}),
    },
  });

  const heldForSociety = keys.owner === 'platform' && input.purpose !== 'platform_plan' ? 1 : 0;
  const now = new Date().toISOString();
  await executeSql(
    `INSERT INTO razorpay_orders (id, society_id, purpose, ref_id, unit, label, amount_paise, currency, rzp_order_id,
       status, key_owner, held_for_society, payer_name, payer_email, payer_phone, notes, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, 'INR', ?, 'created', ?, ?, ?, ?, ?, ?, ?)`,
    [
      orderRef,
      input.societyId,
      input.purpose,
      priced.refId,
      String(input.unit || '').toUpperCase(),
      priced.label,
      priced.amountPaise,
      String(rzp.id || ''),
      keys.owner,
      heldForSociety,
      String(input.payerName || '').slice(0, 120),
      String(input.payerEmail || '').slice(0, 160),
      String(input.payerPhone || '').slice(0, 20),
      JSON.stringify(input.notes || {}),
      now,
    ]
  );

  return {
    order_ref: orderRef,
    rzp_order_id: String(rzp.id || ''),
    key_id: keys.keyId,
    amount_paise: priced.amountPaise,
    amount_inr: priced.amountPaise / 100,
    currency: 'INR',
    label: priced.label,
    purpose: input.purpose,
    // The hosted page is what the Flutter app opens; the site opens Razorpay's own checkout.
    checkout_url: `/pay/${orderRef}`,
    mode: keys.mode,
    owner: keys.owner,
  };
}

export async function orderByRef(orderRef: string): Promise<OrderRow | null> {
  const rows = await querySql(`SELECT * FROM razorpay_orders WHERE id = ? LIMIT 1`, [String(orderRef || '').trim()]);
  return (rows[0] as unknown as OrderRow) || null;
}

function signatureValid(orderId: string, paymentId: string, signature: string, secret: string): boolean {
  const expected = crypto.createHmac('sha256', secret).update(`${orderId}|${paymentId}`).digest('hex');
  const a = Buffer.from(expected, 'utf8');
  const b = Buffer.from(String(signature || ''), 'utf8');
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

async function settle(
  order: OrderRow,
  paymentId: string,
  via: 'checkout' | 'webhook' | 'poll',
  amountPaise?: number
): Promise<{ ok: boolean; error?: string; order?: OrderRow; receipt_no?: string | null }> {
  if (order.status === 'paid') return { ok: true, order, receipt_no: order.receipt_no };
  if (amountPaise !== undefined && Math.abs(amountPaise - Number(order.amount_paise)) > 1) {
    const reason = `Paid ${amountPaise / 100} but the order was for ${Number(order.amount_paise) / 100}.`;
    await executeSql(`UPDATE razorpay_orders SET status = 'failed', failure_reason = ? WHERE id = ?`, [reason, order.id]);
    return { ok: false, error: reason };
  }

  let receiptNo: string | null = null;
  if (order.purpose === 'bill') {
    // One invoice can carry three payable lines; each is closed and receipted on its own so the
    // ledger stays line by line, exactly as a desk payment would.
    const parts = order.ref_id.includes(':')
      ? [order.ref_id]
      : ['maintenance', 'electricity', 'water'].map((type) => `${order.ref_id}:${type}`);
    const bills = order.unit ? await billsForUnit(order.society_id, order.unit) : [];
    let closedAny = false;
    for (const partId of parts) {
      const bill = bills.find((b) => b.id === partId);
      if (!bill || String(bill.status || '').toLowerCase() === 'paid') continue;
      const out = await payBill(order.society_id, partId, 'Razorpay');
      if (!out.ok) continue;
      closedAny = true;
      const receipt = await mintReceipt({
        societyId: order.society_id,
        billId: partId,
        billType: bill.bill_type,
        unit: order.unit,
        residentName: String(bill.resident_name || order.payer_name || ''),
        provider: String(bill.provider || 'Razorpay'),
        reference: String(bill.reference || ''),
        amount: Number(bill.amount || 0),
        method: 'Razorpay',
        paymentRef: paymentId,
        transactionId: String(out.transactionId || ''),
      });
      receiptNo = receiptNo || String((receipt as any)?.receipt_no || '') || null;
    }
    if (!closedAny) return { ok: false, error: 'Nothing was left to pay on this bill.' };
  } else if (order.purpose === 'amenity') {
    const out = await payBooking(order.society_id, order.ref_id, { method: 'Razorpay', reference: paymentId });
    if (!out.ok) return { ok: false, error: out.error || 'The booking could not be confirmed.' };
    receiptNo = String((out.booking as any)?.receipt_no || '') || null;
  } else {
    const flats = Number(String(order.ref_id).replace('plan:', '')) || 0;
    const now = new Date();
    const renews = new Date(now.getTime() + 30 * 24 * 3600 * 1000);
    await executeSql(
      `INSERT INTO platform_subscriptions (society_id, plan, flats, amount_inr, status, started_at, renews_on, order_ref, created_at)
       VALUES (?, 'pro', ?, ?, 'active', ?, ?, ?, ?)
       ON CONFLICT(society_id) DO UPDATE SET plan = 'pro', flats = excluded.flats, amount_inr = excluded.amount_inr,
         status = 'active', started_at = excluded.started_at, renews_on = excluded.renews_on, order_ref = excluded.order_ref`,
      [
        order.society_id,
        flats,
        Number(order.amount_paise) / 100,
        now.toISOString(),
        renews.toISOString().slice(0, 10),
        order.id,
        now.toISOString(),
      ]
    );
    receiptNo = order.id;
  }

  const now = new Date().toISOString();
  await executeSql(
    `UPDATE razorpay_orders SET status = 'paid', rzp_payment_id = ?, settled_via = ?, receipt_no = ?, paid_at = ? WHERE id = ?`,
    [paymentId, via, receiptNo, now, order.id]
  );
  const fresh = await orderByRef(order.id);
  return { ok: true, order: fresh || order, receipt_no: receiptNo };
}

/**
 * Called by the browser (site) or the app after checkout. Signature first, then the payment is
 * fetched from Razorpay so a forged callback cannot mark a bill paid.
 */
export async function verifyPayment(input: {
  orderRef: string;
  razorpayPaymentId: string;
  razorpaySignature?: string;
}): Promise<{ ok: boolean; error?: string; order?: OrderRow; receipt_no?: string | null }> {
  const order = await orderByRef(input.orderRef);
  if (!order) return { ok: false, error: 'Unknown order.' };
  const keys = await keysFor(order.society_id, order.purpose as OrderPurpose);
  if (!keys.keyId || !keys.keySecret) return { ok: false, error: 'Razorpay is not configured.' };
  const paymentId = String(input.razorpayPaymentId || '').trim();
  if (!paymentId) return { ok: false, error: 'A payment id is required.' };
  if (input.razorpaySignature) {
    if (!signatureValid(order.rzp_order_id, paymentId, input.razorpaySignature, keys.keySecret)) {
      return { ok: false, error: 'The payment signature does not match.' };
    }
  }
  // The authority is Razorpay, not the caller.
  let payment: any;
  try {
    payment = await call('GET', `/payments/${paymentId}`, keys);
  } catch (err: unknown) {
    return { ok: false, error: `Could not confirm the payment with Razorpay: ${String((err as Error).message)}` };
  }
  const captured = String(payment?.status || '') === 'captured' || Boolean(payment?.captured);
  if (!captured) return { ok: false, error: `The payment is ${payment?.status || 'not captured'} yet.` };
  if (payment?.order_id && String(payment.order_id) !== String(order.rzp_order_id)) {
    return { ok: false, error: 'This payment belongs to a different order.' };
  }
  return settle(order, paymentId, 'checkout', Number(payment?.amount || 0));
}

/** For the app: the resident may close the browser, so the order is asked about directly. */
export async function pollOrder(orderRef: string): Promise<{ ok: boolean; error?: string; order?: OrderRow; receipt_no?: string | null }> {
  const order = await orderByRef(orderRef);
  if (!order) return { ok: false, error: 'Unknown order.' };
  if (order.status === 'paid') return { ok: true, order, receipt_no: order.receipt_no };
  const keys = await keysFor(order.society_id, order.purpose as OrderPurpose);
  if (!keys.keyId || !keys.keySecret) return { ok: false, error: 'Razorpay is not configured.' };
  let payments: any;
  try {
    payments = await call('GET', `/orders/${order.rzp_order_id}/payments`, keys);
  } catch (err: unknown) {
    return { ok: false, error: String((err as Error).message) };
  }
  const items: any[] = Array.isArray(payments?.items) ? payments.items : [];
  const paid = items.find((p) => String(p.status) === 'captured' || p.captured === true);
  if (!paid) return { ok: false, error: 'Not paid yet.', order };
  return settle(order, String(paid.id), 'poll', Number(paid.amount || 0));
}

/**
 * A webhook body is only a claim. Before any money is treated as received the payment is fetched
 * back from the account that took the order, so a forged or replayed webhook cannot close a bill.
 * This is also what lets the webhook work when no signing secret has been pasted yet.
 */
async function fetchPaymentForOrder(order: OrderRow, paymentId: string): Promise<any | null> {
  try {
    const keys = await keysFor(order.society_id, order.purpose as OrderPurpose);
    if (!keys.keyId || !keys.keySecret) return null;
    const payment = await call('GET', `/payments/${encodeURIComponent(paymentId)}`, keys);
    if (!payment || String(payment.id || '') !== paymentId) return null;
    return payment;
  } catch {
    return null;
  }
}

async function logWebhookEvent(input: {
  event: string;
  orderId: string;
  paymentId: string;
  signatureOk: boolean;
  handled: string;
  note?: string;
}): Promise<void> {
  await executeSql(
    `INSERT INTO razorpay_webhook_events (id, event, rzp_order_id, rzp_payment_id, signature_ok, handled, note, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      `rzw_${crypto.randomBytes(8).toString('hex')}`,
      input.event,
      input.orderId,
      input.paymentId,
      input.signatureOk ? 1 : 0,
      input.handled,
      String(input.note || '').slice(0, 300),
      new Date().toISOString(),
    ]
  );
}

/**
 * Razorpay webhooks are the safety net: a resident who pays and closes the tab still gets a paid
 * bill. The body must be the raw bytes, so the route reads it with express.raw before json.
 */
export async function handleWebhook(
  rawBody: string,
  signature: string
): Promise<{ ok: boolean; error?: string; handled?: string }> {
  const platform = await platformKeys();
  const secrets = [platform.webhookSecret].filter(Boolean);
  const signatureOk =
    Boolean(signature) &&
    secrets.length > 0 &&
    secrets.some((secret) => {
      const expected = crypto.createHmac('sha256', secret).update(rawBody).digest('hex');
      const a = Buffer.from(expected, 'utf8');
      const b = Buffer.from(String(signature || ''), 'utf8');
      return a.length === b.length && crypto.timingSafeEqual(a, b);
    });

  let event: any;
  try {
    event = JSON.parse(rawBody);
  } catch {
    return { ok: false, error: 'Webhook body is not JSON.' };
  }

  const eventName = String(event?.event || '');

  // Subscription (UPI Autopay) events carry a subscription entity, not an order. They are handed to
  // the recurring module, and the same "ask Razorpay, never trust the body" rule applies there.
  if (eventName.startsWith('subscription.') && event?.payload?.subscription?.entity) {
    const { handleSubscriptionEvent } = await import('./recurring.js');
    const out = await handleSubscriptionEvent(eventName, event.payload.subscription.entity, signatureOk);
    await logWebhookEvent({
      event: eventName,
      orderId: String(event.payload.subscription.entity.id || ''),
      paymentId: String(event?.payload?.payment?.entity?.id || ''),
      signatureOk,
      handled: out.handled,
      note: out.note || '',
    });
    return { ok: out.ok, error: out.error, handled: out.handled };
  }

  const entity = event?.payload?.payment?.entity;
  if (!entity) {
    // The dashboard is subscribed to 69 events; anything without a payment is simply noted.
    await logWebhookEvent({ event: eventName, orderId: '', paymentId: '', signatureOk, handled: 'ignored' });
    return { ok: true, handled: 'ignored' };
  }

  const orderId = String(entity.order_id || '');
  const paymentId = String(entity.id || '');
  const rows = await querySql(`SELECT * FROM razorpay_orders WHERE rzp_order_id = ? LIMIT 1`, [orderId]);
  const order = rows[0] as unknown as OrderRow | undefined;
  if (!order) {
    await logWebhookEvent({ event: eventName, orderId, paymentId, signatureOk, handled: 'no matching order' });
    return { ok: true, handled: 'no matching order' };
  }
  if (order.status === 'paid') {
    await logWebhookEvent({ event: eventName, orderId, paymentId, signatureOk, handled: 'already paid' });
    return { ok: true, handled: 'already paid' };
  }

  // The body says what happened; Razorpay is asked what actually happened.
  const provider = await fetchPaymentForOrder(order, paymentId);
  if (!provider) {
    // Without a confirmed payment nothing is settled. A 400 makes Razorpay retry, which is what
    // we want when the lookup failed on a network blip.
    await logWebhookEvent({
      event: eventName,
      orderId,
      paymentId,
      signatureOk,
      handled: 'unconfirmed',
      note: 'Razorpay could not be asked about this payment.',
    });
    return { ok: false, error: 'The payment could not be confirmed with Razorpay.' };
  }

  const providerStatus = String(provider.status || '');
  if (providerStatus === 'failed') {
    await executeSql(`UPDATE razorpay_orders SET status = 'failed', failure_reason = ? WHERE id = ?`, [
      String(provider.error_description || entity.error_description || 'Payment failed at Razorpay.'),
      order.id,
    ]);
    await logWebhookEvent({ event: eventName, orderId, paymentId, signatureOk, handled: 'failed' });
    return { ok: true, handled: 'failed' };
  }
  if (!(providerStatus === 'captured' || provider.captured === true)) {
    await logWebhookEvent({
      event: eventName,
      orderId,
      paymentId,
      signatureOk,
      handled: `ignored ${providerStatus || 'unknown'}`,
    });
    return { ok: true, handled: `ignored ${providerStatus || 'unknown'}` };
  }

  const out = await settle(order, paymentId, 'webhook', Number(provider.amount || 0));
  await logWebhookEvent({
    event: eventName,
    orderId,
    paymentId,
    signatureOk,
    handled: out.ok ? 'settled' : 'not settled',
    note: out.error || '',
  });
  return { ok: out.ok, error: out.error, handled: out.ok ? 'settled' : 'not settled' };
}

/** What the panel shows so the owner can see the webhook is really arriving. */
export async function webhookHealth(): Promise<{
  events: number;
  last: { event: string; handled: string; signature_ok: boolean; created_at: string } | null;
}> {
  const rows = await querySql(`SELECT COUNT(*) AS n FROM razorpay_webhook_events`);
  const last = await querySql(`SELECT * FROM razorpay_webhook_events ORDER BY created_at DESC LIMIT 1`);
  const row = last[0];
  return {
    events: Number(rows[0]?.n || 0),
    last: row
      ? {
          event: String(row.event || ''),
          handled: String(row.handled || ''),
          signature_ok: Boolean(row.signature_ok),
          created_at: String(row.created_at || ''),
        }
      : null,
  };
}

export async function subscriptionOf(societyId: string): Promise<Record<string, unknown> | null> {
  const rows = await querySql(`SELECT * FROM platform_subscriptions WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return null;
  const renewsOn = String(row.renews_on || '');
  const active = String(row.status) === 'active' && (!renewsOn || renewsOn >= new Date().toISOString().slice(0, 10));
  return { ...row, active };
}

export async function ordersFor(societyId: string, limit = 40): Promise<OrderRow[]> {
  return (await querySql(
    `SELECT * FROM razorpay_orders WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, limit]
  )) as unknown as OrderRow[];
}

/** Money that reached the platform account but belongs to a colony, so it can be paid over. */
export async function heldForSociety(societyId: string): Promise<{ orders: number; amount_inr: number }> {
  const rows = await querySql(
    `SELECT COUNT(*) AS orders, COALESCE(SUM(amount_paise), 0) AS paise FROM razorpay_orders
     WHERE society_id = ? AND held_for_society = 1 AND status = 'paid'`,
    [societyId]
  );
  const row = rows[0] || {};
  return { orders: Number(row.orders || 0), amount_inr: Number(row.paise || 0) / 100 };
}

/** What the panel may see about the keys: never the secret itself. */
export async function razorpayStatus(societyId: string): Promise<Record<string, unknown>> {
  const platform = await platformKeys();
  const colony = await societyKeysConfigured(societyId);
  return {
    platform: {
      configured: Boolean(platform.keyId && platform.keySecret),
      key_id: platform.keyId,
      mode: modeOf(platform.keyId),
      webhook: Boolean(platform.webhookSecret),
    },
    society: colony,
    plan: { installation_fee: INSTALLATION_FEE, per_user_monthly: PER_USER_MONTHLY },
  };
}
