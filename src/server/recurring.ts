import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';
import { call, platformKeys } from './razorpay.js';

/**
 * Recurring collection, the missing half of the platform's own revenue.
 *
 * The plan is ₹1,00,000 once and then ₹200 per resident user per month. Charging that by hand every
 * month is a support ticket generator, so this module puts it on a mandate:
 *
 *   - a Razorpay Plan is created for a society's resident count (₹200 x flats per month)
 *   - a Subscription is created against it, and its short_url is the page where the society
 *     authorises UPI Autopay or a card once
 *   - every cycle Razorpay charges by itself and tells us through the webhook, which extends the
 *     society's subscription in platform_subscriptions, so the panel never guesses a renewal date
 *
 * Nothing is charged here and nothing is charged at authorisation time. The mandate is the society's
 * own bank mandate, and it can be cancelled from the panel in one click.
 */

const PER_USER_MONTHLY = 200;
const INSTALLATION_FEE = 100000;

export async function ensureRecurringLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS rzp_plans (
      society_id TEXT NOT NULL,
      flats INTEGER NOT NULL,
      amount_paise INTEGER NOT NULL,
      rzp_plan_id TEXT NOT NULL,
      created_at TEXT,
      PRIMARY KEY (society_id, flats)
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS rzp_mandates (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      rzp_subscription_id TEXT DEFAULT '',
      rzp_plan_id TEXT DEFAULT '',
      flats INTEGER DEFAULT 0,
      amount_paise INTEGER DEFAULT 0,
      status TEXT DEFAULT 'created',
      short_url TEXT DEFAULT '',
      current_start TEXT,
      current_end TEXT,
      paid_count INTEGER DEFAULT 0,
      created_at TEXT,
      updated_at TEXT
    )
  `);
  await executeSql(
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_rzp_mandates_society ON rzp_mandates(society_id)`
  );
  await executeSql(`
    CREATE TABLE IF NOT EXISTS rzp_mandate_charges (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      rzp_subscription_id TEXT DEFAULT '',
      rzp_payment_id TEXT DEFAULT '',
      amount_paise INTEGER DEFAULT 0,
      period_start TEXT,
      period_end TEXT,
      status TEXT DEFAULT 'captured',
      created_at TEXT
    )
  `);
}

export function monthlyAmountPaise(flats: number): number {
  const count = Math.max(1, Math.round(Number(flats) || 0));
  return count * PER_USER_MONTHLY * 100;
}

export function planQuote(flats: number): {
  flats: number;
  per_user_monthly: number;
  installation_fee: number;
  monthly_paise: number;
  monthly_inr: number;
  first_month_inr: number;
} {
  const count = Math.max(1, Math.round(Number(flats) || 0));
  return {
    flats: count,
    per_user_monthly: PER_USER_MONTHLY,
    installation_fee: INSTALLATION_FEE,
    monthly_paise: monthlyAmountPaise(count),
    monthly_inr: count * PER_USER_MONTHLY,
    first_month_inr: INSTALLATION_FEE + count * PER_USER_MONTHLY,
  };
}

async function ensurePlan(societyId: string, flats: number): Promise<{ planId: string; amountPaise: number }> {
  const count = Math.max(1, Math.round(Number(flats) || 0));
  const amountPaise = monthlyAmountPaise(count);
  const existing = await querySql(`SELECT rzp_plan_id, amount_paise FROM rzp_plans WHERE society_id = ? AND flats = ? LIMIT 1`, [
    societyId,
    count,
  ]);
  if (existing[0]?.rzp_plan_id) return { planId: String(existing[0].rzp_plan_id), amountPaise };

  const keys = await platformKeys();
  if (!keys.keyId || !keys.keySecret) throw Object.assign(new Error('Razorpay keys are not saved yet.'), { status: 400 });
  const society = await querySql(`SELECT name FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const plan = await call('POST', '/plans', keys, {
    period: 'monthly',
    interval: 1,
    item: {
      name: `SMARTAI ${count} resident users`,
      amount: amountPaise,
      currency: 'INR',
      description: `SMARTAI monthly platform fee for ${society[0]?.name || 'a society'}, ${count} resident users at Rs ${PER_USER_MONTHLY} each`,
    },
    notes: { society_id: societyId, flats: String(count) },
  });
  if (!plan?.id) throw Object.assign(new Error('Razorpay did not return a plan id.'), { status: 502 });
  await executeSql(
    `INSERT INTO rzp_plans (society_id, flats, amount_paise, rzp_plan_id, created_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(society_id, flats) DO UPDATE SET rzp_plan_id = excluded.rzp_plan_id, amount_paise = excluded.amount_paise`,
    [societyId, count, amountPaise, String(plan.id), new Date().toISOString()]
  );
  return { planId: String(plan.id), amountPaise };
}

/**
 * Create the mandate. The society opens the returned short_url once and authorises it; from then on
 * the charge is automatic. The plan is created on demand, so the amount always matches the resident
 * count that was quoted.
 */
export async function startMandate(
  societyId: string,
  flats: number
): Promise<{ ok: boolean; short_url?: string; subscription_id?: string; amount_inr?: number; error?: string; note?: string }> {
  const open = await querySql(`SELECT * FROM rzp_mandates WHERE society_id = ? LIMIT 1`, [societyId]);
  const current = open[0] as unknown as Record<string, any> | undefined;
  if (current && ['active', 'authenticated', 'created', 'pending'].includes(String(current.status))) {
    return {
      ok: true,
      short_url: String(current.short_url || ''),
      subscription_id: String(current.rzp_subscription_id || ''),
      amount_inr: Number(current.amount_paise || 0) / 100,
      note: 'A mandate already exists. Cancel it first to change the amount.',
    };
  }

  const { planId, amountPaise } = await ensurePlan(societyId, flats);
  const keys = await platformKeys();
  const subscription = await call('POST', '/subscriptions', keys, {
    plan_id: planId,
    // 120 cycles is ten years, which Razorpay accepts as "until cancelled".
    total_count: 120,
    quantity: 1,
    customer_notify: 1,
    notes: { society_id: societyId, purpose: 'platform_monthly' },
  });
  if (!subscription?.id) {
    return { ok: false, error: String(subscription?.error?.description || 'Razorpay did not return a subscription.') };
  }
  const now = new Date().toISOString();
  const id = `mnd_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO rzp_mandates (id, society_id, rzp_subscription_id, rzp_plan_id, flats, amount_paise, status, short_url,
       created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(society_id) DO UPDATE SET rzp_subscription_id = excluded.rzp_subscription_id,
       rzp_plan_id = excluded.rzp_plan_id, flats = excluded.flats, amount_paise = excluded.amount_paise,
       status = excluded.status, short_url = excluded.short_url, updated_at = excluded.updated_at`,
    [
      id,
      societyId,
      String(subscription.id),
      planId,
      Math.max(1, Math.round(Number(flats) || 0)),
      amountPaise,
      String(subscription.status || 'created'),
      String(subscription.short_url || ''),
      now,
      now,
    ]
  );
  return {
    ok: true,
    short_url: String(subscription.short_url || ''),
    subscription_id: String(subscription.id),
    amount_inr: amountPaise / 100,
    note: 'Open this link, authorise UPI Autopay once, and the monthly fee charges itself.',
  };
}

export async function mandateStatus(societyId: string): Promise<{
  exists: boolean;
  status: string;
  amount_inr: number;
  flats: number;
  short_url: string;
  current_start: string | null;
  current_end: string | null;
  paid_count: number;
  charges: Record<string, unknown>[];
}> {
  const rows = await querySql(`SELECT * FROM rzp_mandates WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0] as unknown as Record<string, any> | undefined;
  const charges = await querySql(
    `SELECT * FROM rzp_mandate_charges WHERE society_id = ? ORDER BY created_at DESC LIMIT 24`,
    [societyId]
  );
  return {
    exists: Boolean(row),
    status: String(row?.status || 'none'),
    amount_inr: Number(row?.amount_paise || 0) / 100,
    flats: Number(row?.flats || 0),
    short_url: String(row?.short_url || ''),
    current_start: row?.current_start ? String(row.current_start) : null,
    current_end: row?.current_end ? String(row.current_end) : null,
    paid_count: Number(row?.paid_count || 0),
    charges: charges as unknown as Record<string, unknown>[],
  };
}

export async function cancelMandate(societyId: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM rzp_mandates WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  if (!row) return { ok: false, error: 'There is no mandate to cancel.' };
  const keys = await platformKeys();
  try {
    await call('POST', `/subscriptions/${String(row.rzp_subscription_id)}/cancel`, keys, { cancel_at_cycle_end: 0 });
  } catch (err) {
    // A subscription that Razorpay already closed answers with an error; the local state still moves.
    if (!/already|not found|cannot/i.test(String((err as Error).message))) {
      return { ok: false, error: String((err as Error).message) };
    }
  }
  await executeSql(`UPDATE rzp_mandates SET status = 'cancelled', updated_at = ? WHERE society_id = ?`, [
    new Date().toISOString(),
    societyId,
  ]);
  return { ok: true };
}

function monthAfter(iso: string): string {
  const date = new Date(iso);
  date.setMonth(date.getMonth() + 1);
  return date.toISOString().slice(0, 10);
}

/**
 * Webhook side. A charge is recorded and the society's renewal date moves forward, so the panel's
 * subscription state is a fact rather than a hope. A halt or cancellation is recorded too.
 */
export async function handleSubscriptionEvent(
  eventName: string,
  subscription: Record<string, any>,
  signatureOk: boolean
): Promise<{ ok: boolean; handled: string; error?: string; note?: string }> {
  const societyId = String(subscription?.notes?.society_id || '');
  const subscriptionId = String(subscription?.id || '');
  const rows = await querySql(
    `SELECT * FROM rzp_mandates WHERE ${societyId ? 'society_id = ?' : 'rzp_subscription_id = ?'} LIMIT 1`,
    [societyId || subscriptionId]
  );
  const mandate = rows[0] as unknown as Record<string, any> | undefined;
  if (!mandate) return { ok: true, handled: 'no matching mandate' };

  const status = String(subscription.status || '');
  const currentStart = subscription.current_start
    ? new Date(Number(subscription.current_start) * 1000).toISOString()
    : mandate.current_start;
  const currentEnd = subscription.current_end
    ? new Date(Number(subscription.current_end) * 1000).toISOString()
    : mandate.current_end;

  await executeSql(
    `UPDATE rzp_mandates SET status = ?, current_start = ?, current_end = ?, paid_count = ?, updated_at = ?
     WHERE society_id = ?`,
    [
      status || String(mandate.status),
      currentStart || null,
      currentEnd || null,
      Number(subscription.paid_count || mandate.paid_count || 0),
      new Date().toISOString(),
      String(mandate.society_id),
    ]
  );

  if (eventName === 'subscription.charged') {
    const payment = subscription?.notes?.payment_id || '';
    const amountPaise = Number(subscription?.amount || mandate.amount_paise || 0);
    const periodStart = currentStart || new Date().toISOString();
    await executeSql(
      `INSERT INTO rzp_mandate_charges (id, society_id, rzp_subscription_id, rzp_payment_id, amount_paise,
         period_start, period_end, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, 'captured', ?)`,
      [
        `mnc_${crypto.randomBytes(6).toString('hex')}`,
        String(mandate.society_id),
        subscriptionId,
        String(payment),
        amountPaise,
        String(periodStart).slice(0, 10),
        String(currentEnd || '').slice(0, 10),
        new Date().toISOString(),
      ]
    );
    const renewsOn = monthAfter(String(periodStart));
    await executeSql(
      `INSERT INTO platform_subscriptions (society_id, plan, flats, amount_inr, status, started_at, renews_on, order_ref, created_at)
       VALUES (?, 'pro', ?, ?, 'active', ?, ?, ?, ?)
       ON CONFLICT(society_id) DO UPDATE SET plan = 'pro', flats = excluded.flats, amount_inr = excluded.amount_inr,
         status = 'active', renews_on = excluded.renews_on, order_ref = excluded.order_ref`,
      [
        String(mandate.society_id),
        Number(mandate.flats || 0),
        amountPaise / 100,
        periodStart,
        renewsOn,
        `mandate:${subscriptionId}`,
        new Date().toISOString(),
      ]
    );
    return { ok: true, handled: `charged, renews ${renewsOn}`, note: signatureOk ? '' : 'unsigned event, state moved on Razorpay data' };
  }

  if (eventName === 'subscription.halted') {
    await executeSql(`UPDATE platform_subscriptions SET status = 'halted' WHERE society_id = ?`, [String(mandate.society_id)]);
    return { ok: true, handled: 'halted' };
  }
  if (eventName === 'subscription.cancelled' || eventName === 'subscription.completed') {
    await executeSql(`UPDATE platform_subscriptions SET status = 'cancelled' WHERE society_id = ?`, [String(mandate.society_id)]);
    return { ok: true, handled: 'cancelled' };
  }
  return { ok: true, handled: `recorded ${status || eventName}` };
}

/**
 * The panel's money strip: what is due this month, what the mandate has actually collected, and
 * whether the mandate needs attention.
 */
export async function recurringSummary(societyId: string): Promise<{
  quote: ReturnType<typeof planQuote>;
  mandate: Awaited<ReturnType<typeof mandateStatus>>;
  collected_inr: number;
  cycles: number;
  next_charge_on: string | null;
  attention: string;
}> {
  const flatsRow = await querySql(`SELECT COUNT(*) AS n FROM residents WHERE society_id = ?`, [societyId]);
  const flats = Number(flatsRow[0]?.n || 0);
  const mandate = await mandateStatus(societyId);
  const collected = (mandate.charges as any[]).reduce((sum, row) => sum + Number(row.amount_paise || 0), 0) / 100;
  const attention =
    mandate.status === 'active'
      ? ''
      : mandate.status === 'halted'
        ? 'The bank stopped the mandate. Ask the society to re-authorise it.'
        : mandate.status === 'none'
          ? 'No mandate yet. The monthly fee has to be collected by hand until one is authorised.'
          : mandate.status === 'cancelled'
            ? 'The mandate was cancelled. Create a new one to resume automatic collection.'
            : `Mandate status: ${mandate.status}.`;
  return {
    quote: planQuote(flats),
    mandate,
    collected_inr: Math.round(collected * 100) / 100,
    cycles: mandate.charges.length,
    next_charge_on: mandate.current_end ? String(mandate.current_end).slice(0, 10) : null,
    attention,
  };
}
