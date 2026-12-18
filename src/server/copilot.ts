import { executeSql, querySql } from './db.js';
import { tenancySummary } from './tenancy.js';

/**
 * The committee copilot.
 *
 * A committee member does not want a dashboard, they want an answer: "is mahine collection kitna
 * hua", "kaun 60 din se pending hai", "water tank kitna bhara hai". This module answers those in
 * Hinglish from the society's own numbers.
 *
 * It is deliberately deterministic. Every number comes from a SQL query on live data, the intent is
 * matched on Hindi, Hinglish and English words, and when it does not understand it says so instead of
 * inventing an answer. That is the honest design for money and safety questions: a confident wrong
 * number is worse than "I did not understand". An optional LLM hook exists for free-form phrasing,
 * but the facts always come from here.
 */

export interface CopilotAnswer {
  intent: string;
  question: string;
  answer: string;
  facts: Record<string, unknown>;
  suggestions: string[];
  confidence: 'high' | 'medium' | 'low';
}

const money = (value: number): string => `₹${Math.round(Number(value) || 0).toLocaleString('en-IN')}`;

function has(text: string, words: string[]): boolean {
  return words.some((word) => text.includes(word));
}

async function collectionFacts(societyId: string): Promise<Record<string, any>> {
  const invoices = (await querySql(
    `SELECT * FROM utility_invoices WHERE society_id = ? ORDER BY due_date DESC`,
    [societyId]
  )) as unknown as Record<string, any>[];
  const today = new Date().toISOString().slice(0, 10);
  const billed = invoices.reduce((sum, row) => sum + Number(row.total_amount || 0), 0);
  const outstanding = invoices
    .filter((row) => String(row.status) !== 'Paid')
    .reduce((sum, row) => sum + Number(row.total_amount || 0), 0);
  const overdue = invoices.filter(
    (row) => String(row.status) !== 'Paid' && String(row.due_date || '') && String(row.due_date) < today
  );
  const paid = invoices.filter((row) => String(row.status) === 'Paid');
  const receipts = (await querySql(
    `SELECT COALESCE(SUM(amount), 0) AS total, COUNT(*) AS n FROM payment_receipts WHERE society_id = ?`,
    [societyId]
  )) as unknown as Record<string, any>[];
  const periods = [...new Set(invoices.map((row) => String(row.billing_period || '')))].filter(Boolean).slice(0, 3);
  const perPeriod: Record<string, { billed: number; paid: number }> = {};
  for (const period of periods) {
    const rows = invoices.filter((row) => String(row.billing_period) === period);
    perPeriod[period] = {
      billed: rows.reduce((sum, row) => sum + Number(row.total_amount || 0), 0),
      paid: rows.filter((row) => String(row.status) === 'Paid').reduce((sum, row) => sum + Number(row.total_amount || 0), 0),
    };
  }
  return {
    billed,
    outstanding,
    overdue_count: overdue.length,
    overdue_amount: overdue.reduce((sum, row) => sum + Number(row.total_amount || 0), 0),
    paid_invoices: paid.length,
    total_invoices: invoices.length,
    collected: Number(receipts[0]?.total || 0),
    receipts: Number(receipts[0]?.n || 0),
    efficiency: billed > 0 ? Math.round(((billed - outstanding) / billed) * 1000) / 10 : 0,
    per_period: perPeriod,
  };
}

async function overdueList(societyId: string, days: number): Promise<Record<string, any>[]> {
  const cutoff = new Date(Date.now() - days * 24 * 3600 * 1000).toISOString().slice(0, 10);
  return (await querySql(
    `SELECT unit, resident_name, billing_period, due_date, total_amount, status FROM utility_invoices
     WHERE society_id = ? AND status != 'Paid' AND due_date <= ? ORDER BY total_amount DESC LIMIT 12`,
    [societyId, cutoff]
  )) as unknown as Record<string, any>[];
}

async function complaintFacts(societyId: string): Promise<Record<string, any>> {
  const rows = (await querySql(
    `SELECT status, priority, created_at, resolved_at, category, title FROM complaints WHERE society_id = ?`,
    [societyId]
  )) as unknown as Record<string, any>[];
  const open = rows.filter((row) => !/closed|resolved/i.test(String(row.status)));
  const now = Date.now();
  const breaching = open.filter((row) => {
    const age = (now - new Date(String(row.created_at || now)).getTime()) / 3600000;
    const limit = /high|critical/i.test(String(row.priority)) ? 24 : /medium/i.test(String(row.priority)) ? 48 : 72;
    return age > limit;
  });
  const resolved = rows.filter((row) => row.resolved_at);
  const avgHours = resolved.length
    ? Math.round(
        (resolved.reduce(
          (sum, row) => sum + (new Date(String(row.resolved_at)).getTime() - new Date(String(row.created_at)).getTime()),
          0
        ) /
          resolved.length /
          3600000) *
          10
      ) / 10
    : 0;
  const byCategory: Record<string, number> = {};
  for (const row of open) byCategory[String(row.category || 'other')] = (byCategory[String(row.category || 'other')] || 0) + 1;
  return { total: rows.length, open: open.length, breaching: breaching.length, avg_hours: avgHours, by_category: byCategory };
}

async function waterFacts(societyId: string): Promise<Record<string, any>> {
  const tanks = (await querySql(`SELECT * FROM water_tanks WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const pumps = (await querySql(`SELECT * FROM water_pumps WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const lowest = tanks.slice().sort((a, b) => Number(a.level_percentage || 0) - Number(b.level_percentage || 0))[0];
  return {
    tanks: tanks.length,
    lowest_level: Number(lowest?.level_percentage || 0),
    lowest_tank: String(lowest?.name || ''),
    capacity: tanks.reduce((sum, row) => sum + Number(row.capacity_litres || 0), 0),
    current: tanks.reduce((sum, row) => sum + Number(row.current_litres || 0), 0),
    pumps_running: pumps.filter((row) => String(row.state).toUpperCase() === 'RUNNING').length,
    pumps: pumps.length,
  };
}

async function staffFacts(societyId: string): Promise<Record<string, any>> {
  const passes = (await querySql(`SELECT * FROM staff_passes WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const today = new Date().toISOString().slice(0, 10);
  const expired = passes.filter((row) => String(row.pv_expires_on || '') && String(row.pv_expires_on) < today);
  const amc = (await querySql(`SELECT * FROM amc_contracts WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const amcDue = amc.filter((row) => String(row.end_on || '') && String(row.end_on) <= new Date(Date.now() + 30 * 86400000).toISOString().slice(0, 10));
  return {
    passes: passes.length,
    pv_expired: expired.length,
    pv_expired_names: expired.slice(0, 5).map((row) => String(row.name || row.staff_name || '')),
    amc_total: amc.length,
    amc_due: amcDue.length,
    amc_due_names: amcDue.slice(0, 5).map((row) => String(row.vendor || row.name || '')),
  };
}

async function visitorFacts(societyId: string): Promise<Record<string, any>> {
  const today = new Date().toISOString().slice(0, 10);
  const rows = (await querySql(
    `SELECT * FROM premises_visitors WHERE society_id = ? AND created_at >= ?`,
    [societyId, today]
  ).catch(() => [])) as unknown as Record<string, any>[];
  return {
    today: rows.length,
    inside: rows.filter((row) => !row.exited_at).length,
    names: rows.slice(0, 5).map((row) => String(row.visitor_name || row.name || '')),
  };
}

async function noticeDraft(societyId: string, question: string): Promise<string> {
  const facts = await collectionFacts(societyId);
  const society = await querySql(`SELECT name FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const name = String(society[0]?.name || 'The Society');
  const overdue = await overdueList(societyId, 15);
  const lines = overdue.slice(0, 5).map((row) => `  • Flat ${row.unit} (${row.resident_name}): ${money(Number(row.total_amount))}, due ${row.due_date}`);
  const topic = question.replace(/notice|notice banao|draft|likho|banao/gi, '').trim();
  return [
    `${name} — Notice`,
    '',
    `Subject: ${topic || 'Maintenance dues'}`,
    '',
    `Dear residents,`,
    '',
    `Total outstanding on the society ledger is ${money(facts.outstanding)} across ${facts.total_invoices - facts.paid_invoices} invoices. ` +
      `${facts.overdue_count} invoice(s) worth ${money(facts.overdue_amount)} are past the due date.`,
    '',
    lines.length ? 'The following flats have the oldest dues:' : '',
    ...lines,
    '',
    'Please clear the balance from the resident app (Razorpay, UPI or card) so the common areas, security and water services are not affected.',
    '',
    'Regards,',
    'Managing Committee',
  ]
    .filter((line) => line !== '')
    .join('\n');
}

export async function ask(societyId: string, question: string): Promise<CopilotAnswer> {
  const raw = String(question || '').trim();
  const q = raw.toLowerCase();
  if (!q) {
    return {
      intent: 'empty',
      question: raw,
      answer: 'Kuch poochhiye, jaise "is mahine collection kitna hua" ya "kaun 60 din se pending hai".',
      facts: {},
      suggestions: defaultSuggestions(),
      confidence: 'low',
    };
  }

  if (has(q, ['collection', 'vasooli', 'vasuli', 'kolekshan', 'kitna aaya', 'efficiency', 'paid kitna'])) {
    const facts = await collectionFacts(societyId);
    return {
      intent: 'collection',
      question: raw,
      answer:
        `Ab tak ${money(facts.collected)} collect hua hai (${facts.receipts} receipts). ` +
        `Total bill ${money(facts.billed)} me se ${money(facts.outstanding)} abhi bhi pending hai, ` +
        `collection efficiency ${facts.efficiency}%. ${facts.overdue_count} invoice due date cross kar chuke hain, ` +
        `unpar ${money(facts.overdue_amount)} baaki hai.`,
      facts,
      suggestions: ['Kaun 60 din se pending hai?', 'Notice draft karo', 'Water tank kitna bhara hai?'],
      confidence: 'high',
    };
  }

  if (has(q, ['pending', 'overdue', 'defaulters', 'defaulter', 'baaki', 'bakaya', 'baki', 'dues'])) {
    const days = /90/.test(q) ? 90 : /60/.test(q) ? 60 : /30/.test(q) ? 30 : 30;
    const rows = await overdueList(societyId, days);
    const total = rows.reduce((sum, row) => sum + Number(row.total_amount || 0), 0);
    return {
      intent: 'overdue',
      question: raw,
      answer: rows.length
        ? `${days} din se zyada purani ${rows.length} invoice pending hain, total ${money(total)}. ` +
          `Sabse bada: ${rows
            .slice(0, 3)
            .map((row) => `Flat ${row.unit} ${money(Number(row.total_amount))}`)
            .join(', ')}.`
        : `${days} din se zyada purani koi pending invoice nahi hai. Ledger saaf hai.`,
      facts: { days, rows: rows.slice(0, 8), total },
      suggestions: ['Is mahine collection kitna hua?', 'Reminder bhejo', 'Notice draft karo'],
      confidence: 'high',
    };
  }

  if (has(q, ['complaint', 'shikayat', 'ticket', 'helpdesk', 'sla'])) {
    const facts = await complaintFacts(societyId);
    const top = Object.entries(facts.by_category)
      .sort((a, b) => Number(b[1]) - Number(a[1]))
      .slice(0, 2)
      .map(([key, value]) => `${key} (${value})`)
      .join(', ');
    return {
      intent: 'complaints',
      question: raw,
      answer:
        `${facts.open} complaint khuli hain, total ${facts.total} me se. ` +
        `${facts.breaching} SLA cross kar chuki hain. Average closure ${facts.avg_hours} ghante.` +
        (top ? ` Sabse zyada ${top}.` : ''),
      facts,
      suggestions: ['Kaunsi complaint SLA miss kar rahi hai?', 'Water tank kitna bhara hai?', 'Staff verification batao'],
      confidence: 'high',
    };
  }

  if (has(q, ['water', 'paani', 'pani', 'tank', 'pump', 'boring'])) {
    const facts = await waterFacts(societyId);
    return {
      intent: 'water',
      question: raw,
      answer:
        `${facts.tanks} tank hain, sabse kam ${facts.lowest_tank || 'koi nahi'} me ${facts.lowest_level}% hai. ` +
        `Total ${Math.round(facts.current).toLocaleString('en-IN')} litre pada hai ${Math.round(facts.capacity).toLocaleString('en-IN')} litre capacity me. ` +
        `${facts.pumps_running} pump chal raha hai ${facts.pumps} me se.`,
      facts,
      suggestions: ['Refill kab tak?', 'Pump dry run hua kya?', 'Collection kitna hua?'],
      confidence: 'high',
    };
  }

  if (has(q, ['staff', 'guard', 'verification', 'pv', 'amc', 'vendor'])) {
    const facts = await staffFacts(societyId);
    return {
      intent: 'staff',
      question: raw,
      answer:
        `${facts.passes} staff passes hain, ${facts.pv_expired} ka police verification expire ho gaya hai` +
        (facts.pv_expired_names.length ? ` (${facts.pv_expired_names.join(', ')})` : '') +
        `. ${facts.amc_due} AMC ${facts.amc_total} me se 30 din me khatam ho raha hai` +
        (facts.amc_due_names.length ? ` (${facts.amc_due_names.join(', ')})` : '') +
        '.',
      facts,
      suggestions: ['AMC list dikhao', 'Complaint status batao', 'Tenant paperwork batao'],
      confidence: 'high',
    };
  }

  if (has(q, ['tenant', 'kiraya', 'kirayedar', 'rent', 'agreement', 'noc', 'police verification'])) {
    const facts = await tenancySummary(societyId);
    return {
      intent: 'tenancy',
      question: raw,
      answer:
        `${facts.tenants} flats par tenant hain. ${facts.active_agreements} agreement active, ${facts.expired_agreements} expire ho gaye. ` +
        `${facts.verifications_valid} police verification valid, ${facts.verifications_expired} expire. ` +
        `${facts.nocs_pending} NOC committee ke paas pending hai.` +
        (facts.expiring_30d.length
          ? ` 30 din me: ${facts.expiring_30d
              .slice(0, 3)
              .map((row) => `${row.unit} ${row.what} ${row.on}`)
              .join('; ')}.`
          : ''),
      facts,
      suggestions: ['Kaunsi flat ka agreement expire hai?', 'NOC approve karo', 'Notice draft karo'],
      confidence: 'high',
    };
  }

  if (has(q, ['visitor', 'aaj kaun aaya', 'gate', 'parcel', 'delivery'])) {
    const facts = await visitorFacts(societyId);
    return {
      intent: 'visitors',
      question: raw,
      answer: `Aaj ${facts.today} visitor entry hui, ${facts.inside} abhi andar hain.`,
      facts,
      suggestions: ['Collection kitna hua?', 'Water level batao', 'Complaint status batao'],
      confidence: 'medium',
    };
  }

  if (has(q, ['notice', 'likho', 'draft', 'banao', 'circular'])) {
    const draft = await noticeDraft(societyId, raw);
    return {
      intent: 'notice_draft',
      question: raw,
      answer: draft,
      facts: { characters: draft.length },
      suggestions: ['Isko publish karo', 'Collection kitna hua?', 'Kaun pending hai?'],
      confidence: 'medium',
    };
  }

  if (has(q, ['summary', 'report', 'overview', 'sab batao', 'status'])) {
    const collection = await collectionFacts(societyId);
    const complaints = await complaintFacts(societyId);
    const water = await waterFacts(societyId);
    const tenancy = await tenancySummary(societyId);
    return {
      intent: 'summary',
      question: raw,
      answer:
        `Aaj ka status: collection ${money(collection.collected)}, pending ${money(collection.outstanding)}. ` +
        `${complaints.open} complaint khuli, ${complaints.breaching} SLA cross. ` +
        `Paani ${water.lowest_level}% sabse kam. ${tenancy.expired_agreements} agreement expire, ${tenancy.nocs_pending} NOC pending.`,
      facts: { collection, complaints, water, tenancy },
      suggestions: ['Kaun 60 din se pending hai?', 'Notice draft karo', 'Water refill kab tak?'],
      confidence: 'high',
    };
  }

  return {
    intent: 'unknown',
    question: raw,
    answer:
      'Ye main samajh nahi paaya, aur galat number dena galat hoga. Aap poochh sakte hain: collection, pending dues, complaints, water, staff/AMC, tenant paperwork, ya "notice draft karo".',
    facts: {},
    suggestions: defaultSuggestions(),
    confidence: 'low',
  };
}

function defaultSuggestions(): string[] {
  return [
    'Is mahine collection kitna hua?',
    'Kaun 60 din se pending hai?',
    'Complaint status batao',
    'Water tank kitna bhara hai?',
    'Tenant paperwork batao',
    'Notice draft karo',
  ];
}

export async function history(societyId: string, limit = 20): Promise<Record<string, unknown>[]> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS copilot_log (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      question TEXT,
      intent TEXT,
      confidence TEXT,
      created_at TEXT
    )
  `);
  return (await querySql(`SELECT * FROM copilot_log WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`, [
    societyId,
    limit,
  ])) as unknown as Record<string, unknown>[];
}

export async function askAndLog(societyId: string, question: string): Promise<CopilotAnswer> {
  const answer = await ask(societyId, question);
  await history(societyId, 1); // ensures the log table exists
  await executeSql(`INSERT INTO copilot_log (id, society_id, question, intent, confidence, created_at) VALUES (?, ?, ?, ?, ?, ?)`, [
    `cpl_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`,
    societyId,
    String(question).slice(0, 300),
    answer.intent,
    answer.confidence,
    new Date().toISOString(),
  ]);
  return answer;
}
