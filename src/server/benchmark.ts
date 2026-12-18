import { querySql } from './db.js';

/**
 * Cross society benchmarking, the platform's own scoreboard.
 *
 * Each society already knows its own numbers. What no single society can know is whether 78% collection
 * is normal or terrible, or whether 165 litres per flat per day is high. Aggregating across societies
 * turns the platform from a set of tools into a benchmark, and it is also the most honest sales pitch:
 * "your colony uses more water per flat than the median of similar sized colonies" is a fact, not a claim.
 *
 * Privacy: only the platform owner sees other societies by name. A society admin sees their own row
 * plus the median, never another colony's identity.
 */

export interface BenchmarkRow {
  society_id: string;
  society: string;
  flats: number;
  billed_inr: number;
  collected_inr: number;
  outstanding_inr: number;
  collection_efficiency: number;
  overdue_invoices: number;
  complaints_open: number;
  complaint_closure_hours: number;
  water_litres_per_flat: number;
  alarms_open: number;
  tenants: number;
  paperwork_flags: number;
  score: number;
  band: 'top' | 'above_median' | 'below_median' | 'watch';
}

function median(values: number[]): number {
  const sorted = values.filter((value) => Number.isFinite(value)).sort((a, b) => a - b);
  if (!sorted.length) return 0;
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : Math.round(((sorted[mid - 1] + sorted[mid]) / 2) * 10) / 10;
}

export async function benchmark(): Promise<{
  societies: BenchmarkRow[];
  medians: Record<string, number>;
  note: string;
}> {
  const societies = (await querySql(`SELECT id, name, total_flats FROM societies ORDER BY name`)) as unknown as Record<string, any>[];
  const rows: BenchmarkRow[] = [];

  for (const society of societies) {
    const id = String(society.id);
    const invoices = (await querySql(
      `SELECT status, total_amount, due_date FROM utility_invoices WHERE society_id = ?`,
      [id]
    )) as unknown as Record<string, any>[];
    const billed = invoices.reduce((sum, row) => sum + Number(row.total_amount || 0), 0);
    const outstanding = invoices
      .filter((row) => String(row.status) !== 'Paid')
      .reduce((sum, row) => sum + Number(row.total_amount || 0), 0);
    const today = new Date().toISOString().slice(0, 10);
    const overdue = invoices.filter((row) => String(row.status) !== 'Paid' && String(row.due_date || '') < today).length;
    const receipts = (await querySql(
      `SELECT COALESCE(SUM(amount), 0) AS total FROM payment_receipts WHERE society_id = ?`,
      [id]
    )) as unknown as Record<string, any>[];

    const complaints = (await querySql(
      `SELECT status, created_at, resolved_at FROM complaints WHERE society_id = ?`,
      [id]
    )) as unknown as Record<string, any>[];
    const open = complaints.filter((row) => !/closed|resolved/i.test(String(row.status))).length;
    const resolved = complaints.filter((row) => row.resolved_at);
    const closureHours = resolved.length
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

    const water = (await querySql(
      `SELECT COALESCE(SUM(current_litres), 0) AS litres, COUNT(*) AS n FROM water_tanks WHERE society_id = ?`,
      [id]
    )) as unknown as Record<string, any>[];
    const flatsRow = (await querySql(`SELECT COUNT(*) AS n FROM residents WHERE society_id = ?`, [id])) as unknown as Record<string, any>[];
    const flats = Number(flatsRow[0]?.n || society.total_flats || 0);
    const alarms = (await querySql(
      `SELECT COUNT(*) AS n FROM colony_notifications WHERE society_id = ? AND severity IN ('CRITICAL','WARNING') AND created_at >= ?`,
      [id, new Date(Date.now() - 7 * 86400000).toISOString()]
    )) as unknown as Record<string, any>[];
    const tenants = (await querySql(
      `SELECT COUNT(*) AS n FROM tenancy_agreements WHERE society_id = ? AND status = 'active'`,
      [id]
    )) as unknown as Record<string, any>[];
    const flags = (await querySql(
      `SELECT COUNT(*) AS n FROM tenant_verifications WHERE society_id = ? AND expires_on < ?`,
      [id, today]
    )) as unknown as Record<string, any>[];

    rows.push({
      society_id: id,
      society: String(society.name || id),
      flats,
      billed_inr: Math.round(billed),
      collected_inr: Math.round(Number(receipts[0]?.total || 0)),
      outstanding_inr: Math.round(outstanding),
      collection_efficiency: billed > 0 ? Math.round(((billed - outstanding) / billed) * 1000) / 10 : 0,
      overdue_invoices: overdue,
      complaints_open: open,
      complaint_closure_hours: closureHours,
      water_litres_per_flat: flats > 0 ? Math.round(Number(water[0]?.litres || 0) / flats) : 0,
      alarms_open: Number(alarms[0]?.n || 0),
      tenants: Number(tenants[0]?.n || 0),
      paperwork_flags: Number(flags[0]?.n || 0),
      score: 0,
      band: 'watch',
    });
  }

  // Score is a simple, explainable blend. A mystery score nobody can reproduce is worse than none.
  for (const row of rows) {
    const efficiency = Math.min(100, row.collection_efficiency);
    const closure = row.complaint_closure_hours > 0 ? Math.max(0, 100 - row.complaint_closure_hours * 2) : 60;
    const paperwork = Math.max(0, 100 - row.paperwork_flags * 10);
    const alarms = Math.max(0, 100 - row.alarms_open * 5);
    row.score = Math.round(efficiency * 0.45 + closure * 0.2 + paperwork * 0.2 + alarms * 0.15);
  }
  const scores = rows.map((row) => row.score).sort((a, b) => a - b);
  for (const row of rows) {
    const position = scores.filter((score) => score <= row.score).length / (scores.length || 1);
    row.band = position >= 0.75 ? 'top' : position >= 0.5 ? 'above_median' : position >= 0.25 ? 'below_median' : 'watch';
  }

  return {
    societies: rows.sort((a, b) => b.score - a.score),
    medians: {
      collection_efficiency: median(rows.map((row) => row.collection_efficiency)),
      complaint_closure_hours: median(rows.map((row) => row.complaint_closure_hours)),
      water_litres_per_flat: median(rows.map((row) => row.water_litres_per_flat)),
      outstanding_inr: median(rows.map((row) => row.outstanding_inr)),
      score: median(rows.map((row) => row.score)),
    },
    note:
      rows.length < 2
        ? 'Sirf ek society hai, isliye median abhi apna hi number hai. Doosri society judne par comparison asli hoga.'
        : 'Median is computed from live rows, not from an industry average.',
  };
}

/**
 * The version a society admin may see: their own row, the medians, and where they stand. Other
 * societies are reduced to counts so nobody can identify a neighbour's numbers.
 */
export async function benchmarkFor(societyId: string): Promise<{
  own: BenchmarkRow | null;
  medians: Record<string, number>;
  cohort: number;
  standing: { metric: string; you: number; median: number; verdict: string }[];
  note: string;
}> {
  const all = await benchmark();
  const own = all.societies.find((row) => row.society_id === societyId) || null;
  const standing = own
    ? [
        {
          metric: 'Collection efficiency %',
          you: own.collection_efficiency,
          median: all.medians.collection_efficiency,
          verdict: own.collection_efficiency >= all.medians.collection_efficiency ? 'ahead' : 'behind',
        },
        {
          metric: 'Complaint closure hours',
          you: own.complaint_closure_hours,
          median: all.medians.complaint_closure_hours,
          verdict:
            own.complaint_closure_hours && own.complaint_closure_hours <= all.medians.complaint_closure_hours
              ? 'ahead'
              : 'behind',
        },
        {
          metric: 'Water litres per flat',
          you: own.water_litres_per_flat,
          median: all.medians.water_litres_per_flat,
          verdict: own.water_litres_per_flat <= all.medians.water_litres_per_flat ? 'ahead' : 'behind',
        },
        {
          metric: 'Outstanding amount',
          you: own.outstanding_inr,
          median: all.medians.outstanding_inr,
          verdict: own.outstanding_inr <= all.medians.outstanding_inr ? 'ahead' : 'behind',
        },
      ]
    : [];
  return { own, medians: all.medians, cohort: all.societies.length, standing, note: all.note };
}
