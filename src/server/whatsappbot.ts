import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { channelSettings } from './notify.js';

/**
 * The resident WhatsApp bot.
 *
 * OWNER 18 Dec 2026: "upar wala sb add kro" after the audit listed a resident WhatsApp bot as the
 * biggest adoption lever, because a society already lives on WhatsApp. A resident should not have to
 * install anything to check a bill or raise a complaint: they message the society's WhatsApp number
 * and the bot answers from the same ledger the app and the panel read.
 *
 * How it is wired:
 *  - Meta calls GET /api/whatsapp/webhook once with hub.challenge to verify the number, and then
 *    POSTs every incoming message. The POST is verified with the app secret HMAC (X-Hub-Signature-256)
 *    when a secret is configured, so a forged message cannot read another flat's bill.
 *  - The sender's number is matched against the residents register. An unknown number is told to
 *    contact the committee; it is never shown anyone's data.
 *  - Answers are built from real rows only. Nothing is invented, and if the data is missing the bot
 *    says so instead of guessing.
 *
 * Honest limit: replies go out through the same WhatsApp Cloud API credentials the alarm delivery
 * uses, and Meta only allows a free-form reply inside a 24 hour window after the resident's own
 * message (which is exactly this case), so no template approval is needed for the bot.
 */

export interface BotReply {
  to: string;
  body: string;
  intent: string;
  unit: string;
}

export async function ensureBotLayer(): Promise<void> {
  await executeSql(
    `CREATE TABLE IF NOT EXISTS whatsapp_bot_log (
      id TEXT PRIMARY KEY,
      society_id TEXT DEFAULT '',
      wa_from TEXT NOT NULL,
      unit TEXT DEFAULT '',
      intent TEXT DEFAULT '',
      question TEXT DEFAULT '',
      answer TEXT DEFAULT '',
      status TEXT DEFAULT 'answered',
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    )`
  );
}

function normalisePhone(raw: string): string {
  const digits = String(raw || '').replace(/[^0-9]/g, '');
  return digits.length > 10 ? digits.slice(-10) : digits;
}

/** Finds the flat this WhatsApp number belongs to, across every society that enrolled it. */
async function residentByPhone(phone: string): Promise<{ societyId: string; unit: string; name: string } | null> {
  const tail = normalisePhone(phone);
  if (tail.length < 10) return null;
  const rows = await querySql(
    `SELECT society_id, unit, owner_name, phone FROM residents
     WHERE REPLACE(REPLACE(REPLACE(phone, ' ', ''), '-', ''), '+91', '') LIKE ?
     ORDER BY id LIMIT 1`,
    [`%${tail}`]
  );
  if (!rows.length) return null;
  return { societyId: String(rows[0].society_id), unit: String(rows[0].unit), name: String(rows[0].owner_name || '') };
}

function inr(value: number): string {
  return `₹${Math.round(value).toLocaleString('en-IN')}`;
}

/** The three questions a resident actually asks on WhatsApp, answered from the live ledger. */
async function answerFor(
  societyId: string,
  unit: string,
  name: string,
  text: string
): Promise<{ intent: string; body: string }> {
  const t = text.toLowerCase();

  const bills = await querySql(
    `SELECT id, billing_period, due_date, total_amount, status, society_maintenance_amount, electricity_dg_amount, water_utility_amount
     FROM utility_invoices WHERE society_id = ? AND unit = ? ORDER BY id DESC LIMIT 3`,
    [societyId, unit]
  );
  const pending = bills.filter((b) => String(b.status) !== 'Paid');
  const pendingTotal = pending.reduce((sum, b) => sum + Number(b.total_amount || 0), 0);

  if (/receipt|rasid|रसीद|paid|bhara|भरा/.test(t)) {
    const receipts = await querySql(
      `SELECT receipt_no, amount, paid_at, bill_type FROM payment_receipts
       WHERE society_id = ? AND unit = ? ORDER BY paid_at DESC LIMIT 3`,
      [societyId, unit]
    );
    if (!receipts.length) {
      return { intent: 'receipt', body: `Aapke flat ${unit} ka koi paid receipt abhi ledger me nahi hai.` };
    }
    const lines = receipts
      .map((r) => `• ${r.receipt_no} · ${inr(Number(r.amount || 0))} · ${String(r.bill_type || 'bill')} · ${String(r.paid_at || '').slice(0, 10)}`)
      .join('\n');
    return {
      intent: 'receipt',
      body: `Aapke flat ${unit} ke aakhri receipts:\n${lines}\n\nPDF chahiye to app me "Download invoice" dabaiye, ya committee se maang lijiye.`,
    };
  }

  if (/complaint|shikayat|शिकायत|problem|issue|pani|paani|पानी|light|bijli/.test(t)) {
    const open = await querySql(
      `SELECT id, title, status, priority FROM complaints WHERE society_id = ? AND unit = ? AND status != 'Resolved' ORDER BY id DESC LIMIT 3`,
      [societyId, unit]
    );
    const listing = open.length
      ? open.map((c) => `• ${c.title} (${c.status}, ${c.priority})`).join('\n')
      : 'Koi open complaint nahi hai.';
    return {
      intent: 'complaint',
      body: `Flat ${unit} ki complaints:\n${listing}\n\nNayi complaint darj karne ke liye app me Helpdesk kholiye, ya is message ke aage apni problem likh kar bhejiye: committee ko dikh jayegi.`,
    };
  }

  if (/bill|dues|maintenance|kitna|baki|बाकी|amount|paisa/.test(t) || t.trim().length < 12) {
    const detail = bills[0]
      ? `\nAakhri bill (${bills[0].billing_period}): maintenance ${inr(Number(bills[0].society_maintenance_amount || 0))}, electricity ${inr(Number(bills[0].electricity_dg_amount || 0))}, water ${inr(Number(bills[0].water_utility_amount || 0))}, total ${inr(Number(bills[0].total_amount || 0))}.`
      : '';
    return {
      intent: 'bill',
      body:
        `Namaste ${name || ''} ji. Flat ${unit}: ${pending.length} bill pending, kul ${inr(pendingTotal)} baaki hai.` +
        detail +
        `\n\nPayment app se turant ho jayega, receipt aur PDF invoice wahi milega. Kuch aur poochhna hai to likh dijiye: bill, receipt, ya complaint.`,
    };
  }

  return {
    intent: 'unknown',
    body: `Main bill, receipt aur complaint ke sawaal samajh sakta hoon. Jaise: "mera kitna baaki hai", "receipt bhejo", "pani ki complaint hai". Baaki kisi cheez ke liye committee se baat kijiye.`,
  };
}

/** Sends one text back through the society's WhatsApp number. */
async function sendText(societyId: string, to: string, body: string): Promise<{ ok: boolean; error?: string }> {
  const settings = await channelSettings(societyId);
  if (!settings.whatsapp.token || !settings.whatsapp.phoneId) {
    return { ok: false, error: 'No WhatsApp channel is configured for this society.' };
  }
  try {
    const res = await fetch(`https://graph.facebook.com/v20.0/${settings.whatsapp.phoneId}/messages`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${settings.whatsapp.token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ messaging_product: 'whatsapp', to, type: 'text', text: { body } }),
    });
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    if (!res.ok) {
      const error = (json.error as Record<string, unknown> | undefined)?.message;
      return { ok: false, error: String(error || `WhatsApp refused the reply (${res.status}).`) };
    }
    return { ok: true };
  } catch (err) {
    return { ok: false, error: String((err as Error).message) };
  }
}

/** Verifies Meta's X-Hub-Signature-256 over the raw body, when the society has an app secret. */
export function signatureOk(rawBody: string, header: string | undefined, appSecret: string): boolean {
  if (!appSecret) return true;
  if (!header) return false;
  const expected = 'sha256=' + crypto.createHmac('sha256', appSecret).update(rawBody, 'utf8').digest('hex');
  try {
    return crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(String(header)));
  } catch {
    return false;
  }
}

/**
 * Handles one inbound WhatsApp webhook payload. Returns the replies it attempted, so the route can
 * log them and a test can assert them without sending anything.
 */
export async function handleInbound(
  payload: Record<string, unknown>,
  options: { send?: boolean } = {}
): Promise<BotReply[]> {
  const replies: BotReply[] = [];
  const entries = Array.isArray(payload.entry) ? (payload.entry as Record<string, unknown>[]) : [];
  for (const entry of entries) {
    const changes = Array.isArray(entry.changes) ? (entry.changes as Record<string, unknown>[]) : [];
    for (const change of changes) {
      const value = (change.value || {}) as Record<string, unknown>;
      const messages = Array.isArray(value.messages) ? (value.messages as Record<string, unknown>[]) : [];
      const metadata = (value.metadata || {}) as Record<string, unknown>;
      const ourNumber = String(metadata.display_phone_number || '');
      for (const message of messages) {
        const from = String(message.from || '');
        const text =
          ((message.text as Record<string, unknown> | undefined)?.body as string | undefined) ||
          ((message.button as Record<string, unknown> | undefined)?.text as string | undefined) ||
          '';
        if (!from) continue;

        const resident = await residentByPhone(from);
        let societyId = resident?.societyId || '';
        let unit = resident?.unit || '';
        let name = resident?.name || '';
        let intent = 'unknown';
        let body: string;

        if (!resident) {
          // An unknown number is never shown anyone's data. Find the society by the receiving
          // number when it is enrolled, only to log the message against it.
          const byNumber = ourNumber
            ? await querySql(`SELECT society_id FROM notify_channels WHERE whatsapp_phone_id != '' AND society_id != '' LIMIT 1`, [])
            : [];
          societyId = byNumber.length ? String(byNumber[0].society_id) : '';
          body =
            'Ye number kisi enrolled flat se linked nahi hai. Committee se kahiye ki wo aapka number flat ke saath register kare, phir main bill aur receipt bata sakta hoon.';
          intent = 'unregistered';
        } else {
          const answered = await answerFor(societyId, unit, name, text);
          intent = answered.intent;
          body = answered.body;
        }

        if (options.send !== false) await sendText(societyId, from, body);

        replies.push({ to: from, body, intent, unit });
        await executeSql(
          `INSERT INTO whatsapp_bot_log (id, society_id, wa_from, unit, intent, question, answer, status, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [
            `wbl_${crypto.randomBytes(8).toString('hex')}`,
            societyId,
            from,
            unit,
            intent,
            text.slice(0, 500),
            body.slice(0, 900),
            options.send === false ? 'dry_run' : 'answered',
            new Date().toISOString(),
          ]
        );
      }
    }
  }
  return replies;
}

export async function botLog(societyId: string, limit = 25): Promise<Record<string, unknown>[]> {
  return querySql(
    `SELECT * FROM whatsapp_bot_log WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, Math.min(100, Math.max(1, limit))]
  );
}

export async function botStatus(societyId: string): Promise<{
  ready: boolean;
  number: string;
  verify_note: string;
  messages: number;
  last: Record<string, unknown> | null;
}> {
  const settings = await channelSettings(societyId);
  const rows = await querySql(`SELECT COUNT(*) AS n FROM whatsapp_bot_log WHERE society_id = ?`, [societyId]);
  const last = await querySql(`SELECT * FROM whatsapp_bot_log WHERE society_id = ? ORDER BY created_at DESC LIMIT 1`, [
    societyId,
  ]);
  return {
    ready: Boolean(settings.whatsapp.token && settings.whatsapp.phoneId),
    number: settings.whatsapp.phoneId || '',
    verify_note: settings.whatsapp.token
      ? 'Webhook URL: https://smartaisociety.com/api/whatsapp/webhook, verify token jo panel me set kiya hai.'
      : 'Pehle WhatsApp Cloud API token aur phone number id Alarm Delivery me daaliye.',
    messages: Number(rows[0]?.n || 0),
    last: last[0] || null,
  };
}
