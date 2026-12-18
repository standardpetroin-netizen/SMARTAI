import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';
import { call, keysFor } from './razorpay.js';

/**
 * Where the money lands, and how it goes back.
 *
 * Two gaps made the payment story incomplete:
 *   1. A society that had not pasted its own keys saw its money sit in the platform account, with the
 *      amount shown as "held for the colony" and a transfer done by hand in the dashboard.
 *   2. A cancelled clubhouse booking had a refund policy written down but no way to actually refund.
 *
 * Razorpay Route solves the first: the society's linked account receives a transfer for each captured
 * payment, so the money reaches the society's own bank without anyone logging into a dashboard.
 * Creating a linked account needs the society's KYC, so this module takes the account id the society
 * (or we) created in Razorpay and then does the transfers, recording each one.
 *
 * Refunds are a real API call, and they also put the books back the way they were: the receipt is
 * marked refunded and the bill line is reopened, so a refunded payment cannot look paid.
 */

export async function ensurePayoutsLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS society_payout_accounts (
      society_id TEXT PRIMARY KEY,
      rzp_account_id TEXT DEFAULT '',
      account_name TEXT DEFAULT '',
      status TEXT DEFAULT 'active',
      note TEXT DEFAULT '',
      updated_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS payout_transfers (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      order_ref TEXT DEFAULT '',
      rzp_payment_id TEXT DEFAULT '',
      rzp_account_id TEXT DEFAULT '',
      rzp_transfer_id TEXT DEFAULT '',
      amount_paise INTEGER DEFAULT 0,
      status TEXT DEFAULT 'created',
      error TEXT DEFAULT '',
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS payment_refunds (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      order_ref TEXT DEFAULT '',
      rzp_payment_id TEXT DEFAULT '',
      rzp_refund_id TEXT DEFAULT '',
      amount_paise INTEGER DEFAULT 0,
      reason TEXT DEFAULT '',
      status TEXT DEFAULT 'created',
      reopened_bill TEXT DEFAULT '',
      created_at TEXT
    )
  `);
}

export async function payoutAccount(societyId: string): Promise<{
  linked: boolean;
  rzp_account_id: string;
  account_name: string;
  status: string;
  note: string;
}> {
  const rows = await querySql(`SELECT * FROM society_payout_accounts WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0] as unknown as Record<string, any> | undefined;
  return {
    linked: Boolean(row?.rzp_account_id),
    rzp_account_id: String(row?.rzp_account_id || ''),
    account_name: String(row?.account_name || ''),
    status: String(row?.status || 'none'),
    note: String(row?.note || ''),
  };
}

export async function setPayoutAccount(
  societyId: string,
  input: { rzpAccountId: string; accountName?: string; note?: string }
): Promise<{ ok: boolean; error?: string; account?: Awaited<ReturnType<typeof payoutAccount>> }> {
  const accountId = String(input.rzpAccountId || '').trim();
  if (!accountId) return { ok: false, error: 'A Razorpay linked account id (acc_...) is required.' };
  if (!/^acc_/.test(accountId)) return { ok: false, error: 'A Route account id starts with acc_.' };
  await executeSql(
    `INSERT INTO society_payout_accounts (society_id, rzp_account_id, account_name, status, note, updated_at)
     VALUES (?, ?, ?, 'active', ?, ?)
     ON CONFLICT(society_id) DO UPDATE SET rzp_account_id = excluded.rzp_account_id,
       account_name = excluded.account_name, status = 'active', note = excluded.note, updated_at = excluded.updated_at`,
    [societyId, accountId, String(input.accountName || ''), String(input.note || ''), new Date().toISOString()]
  );
  return { ok: true, account: await payoutAccount(societyId) };
}

/**
 * Transfer one paid order to the society's own account. The amount is what Razorpay actually
 * captured, never a number from the browser.
 */
export async function transferOrder(
  societyId: string,
  orderRef: string
): Promise<{ ok: boolean; error?: string; transfer?: Record<string, unknown>; already?: boolean }> {
  const orders = await querySql(`SELECT * FROM razorpay_orders WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, orderRef]);
  const order = orders[0] as unknown as Record<string, any> | undefined;
  if (!order) return { ok: false, error: 'That order does not belong to this society.' };
  if (String(order.status) !== 'paid') return { ok: false, error: 'Only a paid order can be transferred.' };
  if (!order.rzp_payment_id) return { ok: false, error: 'Razorpay has not confirmed a payment id for this order.' };
  if (String(order.key_owner) === 'society') {
    return { ok: false, error: 'This payment already went straight to the society account.' };
  }
  const existing = await querySql(`SELECT * FROM payout_transfers WHERE society_id = ? AND order_ref = ? LIMIT 1`, [
    societyId,
    orderRef,
  ]);
  if (existing[0] && ['created', 'processed'].includes(String(existing[0].status))) {
    return { ok: true, already: true, transfer: existing[0] as unknown as Record<string, unknown> };
  }

  const account = await payoutAccount(societyId);
  if (!account.linked) {
    return { ok: false, error: 'Add the society Route account id first, then transfers can run automatically.' };
  }

  const keys = await keysFor(societyId, 'bill');
  let transfer: any = null;
  let failure = '';
  try {
    transfer = await call('POST', `/payments/${String(order.rzp_payment_id)}/transfers`, keys, {
      transfers: [
        {
          account: account.rzp_account_id,
          amount: Number(order.amount_paise),
          currency: 'INR',
          notes: { order_ref: orderRef, society_id: societyId },
          on_hold: false,
        },
      ],
    });
  } catch (err) {
    failure = String((err as Error).message);
  }
  const created = Array.isArray(transfer?.items) ? transfer.items[0] : transfer;
  const id = `trf_${crypto.randomBytes(6).toString('hex')}`;
  await executeSql(
    `INSERT INTO payout_transfers (id, society_id, order_ref, rzp_payment_id, rzp_account_id, rzp_transfer_id,
       amount_paise, status, error, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      societyId,
      orderRef,
      String(order.rzp_payment_id),
      account.rzp_account_id,
      String(created?.id || ''),
      Number(order.amount_paise),
      created?.id ? 'processed' : 'failed',
      failure.slice(0, 300),
      new Date().toISOString(),
    ]
  );
  if (!created?.id) return { ok: false, error: failure || 'Razorpay did not accept the transfer.' };
  await executeSql(`UPDATE razorpay_orders SET held_for_society = 0 WHERE id = ?`, [orderRef]);
  const row = await querySql(`SELECT * FROM payout_transfers WHERE id = ? LIMIT 1`, [id]);
  return { ok: true, transfer: row[0] as unknown as Record<string, unknown> };
}

export async function listTransfers(societyId: string, limit = 40): Promise<Record<string, unknown>[]> {
  return (await querySql(
    `SELECT * FROM payout_transfers WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, limit]
  )) as unknown as Record<string, unknown>[];
}

/** Put a bill line back to unpaid after its money went back, so the ledger tells the truth. */
async function reopenBill(societyId: string, billId: string, amount: number): Promise<string> {
  if (billId.includes(':')) {
    const [invoiceId, type] = billId.split(':');
    const column =
      type === 'electricity' ? 'electricity_dg_amount' : type === 'water' ? 'water_utility_amount' : 'society_maintenance_amount';
    const rows = await querySql(`SELECT * FROM utility_invoices WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, invoiceId]);
    const invoice = rows[0];
    if (!invoice) return '';
    const restored = Number(invoice[column] || 0) + Number(amount || 0);
    const total = Number(invoice.total_amount || 0) + Number(amount || 0);
    await executeSql(
      `UPDATE utility_invoices SET ${column} = ?, total_amount = ?, status = 'Partially Paid', paid_at = NULL WHERE id = ?`,
      [restored, total, invoiceId]
    );
    return invoiceId;
  }
  const rows = await querySql(`SELECT * FROM unit_bills WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, billId]);
  if (!rows[0]) return '';
  await executeSql(`UPDATE unit_bills SET status = 'Pending', paid_at = NULL WHERE id = ?`, [billId]);
  return billId;
}

/**
 * Refund a paid order. Razorpay is called with the captured amount or the requested part of it, and
 * the receipt and the bill are corrected locally so nothing claims to be paid after the money is back.
 */
export async function refundOrder(
  societyId: string,
  orderRef: string,
  input: { amountInr?: number; reason?: string; speed?: 'normal' | 'optimum' } = {}
): Promise<{ ok: boolean; error?: string; refund?: Record<string, unknown>; reopened?: string; note?: string }> {
  const orders = await querySql(`SELECT * FROM razorpay_orders WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, orderRef]);
  const order = orders[0] as unknown as Record<string, any> | undefined;
  if (!order) return { ok: false, error: 'That order does not belong to this society.' };
  if (String(order.status) === 'refunded') return { ok: false, error: 'This payment has already been refunded.' };
  if (String(order.status) !== 'paid' || !order.rzp_payment_id) {
    return { ok: false, error: 'Only a paid payment can be refunded.' };
  }
  const captured = Number(order.amount_paise);
  const amountPaise = input.amountInr ? Math.round(Number(input.amountInr) * 100) : captured;
  if (!(amountPaise > 0)) return { ok: false, error: 'The refund amount must be more than zero.' };
  if (amountPaise > captured) {
    return { ok: false, error: `The payment was Rs ${captured / 100}, so it cannot be refunded by more.` };
  }

  const keys = await keysFor(societyId, (order.purpose || 'bill') as any);
  let refund: any = null;
  let failure = '';
  try {
    refund = await call('POST', `/payments/${String(order.rzp_payment_id)}/refund`, keys, {
      amount: amountPaise,
      speed: input.speed === 'optimum' ? 'optimum' : 'normal',
      notes: { reason: String(input.reason || 'Refund from the SMARTAI panel'), order_ref: orderRef },
    });
  } catch (err) {
    failure = String((err as Error).message);
  }
  const id = `rfd_${crypto.randomBytes(6).toString('hex')}`;
  const full = amountPaise >= captured;
  let reopened = '';
  if (refund?.id) {
    reopened = full ? await reopenBill(societyId, String(order.ref_id || ''), Number(order.amount_paise) / 100) : '';
    if (full) {
      await executeSql(`UPDATE razorpay_orders SET status = 'refunded' WHERE id = ?`, [orderRef]);
      await executeSql(`UPDATE payment_receipts SET method = 'Refunded' WHERE society_id = ? AND payment_ref = ?`, [
        societyId,
        String(order.rzp_payment_id),
      ]);
    }
  }
  await executeSql(
    `INSERT INTO payment_refunds (id, society_id, order_ref, rzp_payment_id, rzp_refund_id, amount_paise, reason,
       status, reopened_bill, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      societyId,
      orderRef,
      String(order.rzp_payment_id),
      String(refund?.id || ''),
      amountPaise,
      String(input.reason || ''),
      refund?.id ? (refund.status === 'processed' ? 'processed' : 'created') : 'failed',
      reopened,
      new Date().toISOString(),
    ]
  );
  if (!refund?.id) return { ok: false, error: failure || 'Razorpay did not accept the refund.' };
  const row = await querySql(`SELECT * FROM payment_refunds WHERE id = ? LIMIT 1`, [id]);
  return {
    ok: true,
    refund: row[0] as unknown as Record<string, unknown>,
    reopened,
    note: full
      ? 'The full amount went back and the bill is payable again.'
      : 'A part of the payment went back; the bill stays paid.',
  };
}

export async function listRefunds(societyId: string, limit = 40): Promise<Record<string, unknown>[]> {
  return (await querySql(
    `SELECT * FROM payment_refunds WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, limit]
  )) as unknown as Record<string, unknown>[];
}

/** What the panel shows: how much of the colony's money is still sitting with us. */
export async function settlementPosition(societyId: string): Promise<{
  account: Awaited<ReturnType<typeof payoutAccount>>;
  held_inr: number;
  held_orders: number;
  transferred_inr: number;
  transferred_orders: number;
  refunded_inr: number;
  refunds: number;
}> {
  const held = await querySql(
    `SELECT COUNT(*) AS n, COALESCE(SUM(amount_paise), 0) AS total FROM razorpay_orders
     WHERE society_id = ? AND status = 'paid' AND held_for_society = 1`,
    [societyId]
  );
  const transferred = await querySql(
    `SELECT COUNT(*) AS n, COALESCE(SUM(amount_paise), 0) AS total FROM payout_transfers
     WHERE society_id = ? AND status = 'processed'`,
    [societyId]
  );
  const refunded = await querySql(
    `SELECT COUNT(*) AS n, COALESCE(SUM(amount_paise), 0) AS total FROM payment_refunds
     WHERE society_id = ? AND status IN ('processed', 'created')`,
    [societyId]
  );
  return {
    account: await payoutAccount(societyId),
    held_inr: Number(held[0]?.total || 0) / 100,
    held_orders: Number(held[0]?.n || 0),
    transferred_inr: Number(transferred[0]?.total || 0) / 100,
    transferred_orders: Number(transferred[0]?.n || 0),
    refunded_inr: Number(refunded[0]?.total || 0) / 100,
    refunds: Number(refunded[0]?.n || 0),
  };
}
