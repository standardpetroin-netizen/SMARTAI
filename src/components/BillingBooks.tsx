import React, { useCallback, useEffect, useState } from 'react';
import {
  Receipt,
  Play,
  Clock,
  Landmark,
  Wallet,
  Upload,
  Search,
  Users,
  ShieldCheck,
  Download,
  RefreshCw,
  DatabaseBackup,
  AlertTriangle,
  CheckCircle2,
  FileSpreadsheet,
  ArrowRight,
} from 'lucide-react';

/**
 * Billing run, the money desk and the society's books.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro" after the gap list. This is the half of the
 * ledger that was missing: the monthly maintenance bill is generated for every flat instead of
 * typed by hand, a late fee becomes its own payable line, cash and cheque taken at the desk are
 * receipted, a bank statement is matched back to flats, a 400 flat colony is enrolled from one CSV,
 * and every admin write plus a verified SQL backup is visible on this screen.
 */

interface Props {
  societyId: string;
  showToast?: (message: string, type?: 'success' | 'error' | 'info') => void;
}

type Settings = {
  rate_per_sqft: number;
  default_area_sqft: number;
  fixed_maintenance: number;
  late_fee_percent: number;
  grace_days: number;
  billing_day: number;
};

type Report = {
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
};

type RunOut = {
  period: string;
  created: number;
  skipped: number;
  total_billed: number;
  flats: number;
  due_date: string;
};

type LedgerBill = {
  id: string;
  label: string;
  reference: string;
  amount: number;
  due_date: string;
  status: string;
  days_overdue: number;
};

type Ledger = {
  unit: string;
  resident: { name: string; phone: string; block: string; area: number } | null;
  bills: LedgerBill[];
  receipts: { receipt_no: string; amount: number; method: string; paid_at: string; bill_type: string }[];
  billed: number;
  collected: number;
  outstanding: number;
  days_overdue: number;
};

type Unmatched = {
  id: string;
  amount: number;
  narration: string;
  reference: string;
  paid_on: string;
  method: string;
};

type ImportRow = {
  unit: string;
  name: string;
  role: string;
  status: string;
  reason?: string;
  login_id?: string;
  pin?: string;
};

type AuditRow = {
  id: string;
  method: string;
  path: string;
  summary: string;
  at: string;
};

const inr = (n: number): string => `₹${Number(n || 0).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;
const thisMonth = (): string => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
};

export const BillingBooks: React.FC<Props> = ({ societyId, showToast }) => {
  const [gst, setGst] = useState<{ gstin: string; rate: number; sac: string; place_of_supply: string; registered: boolean } | null>(null);
  const [gstForm, setGstForm] = useState({ gstin: '', rate: '18', sac: '999722', place_of_supply: '' });
  const [gstPeriod, setGstPeriod] = useState('');

  useEffect(() => {
    let alive = true;
    (async () => {
      try {
        const res = await fetch(`/api/gst/settings?society_id=${encodeURIComponent(societyId)}`);
        if (!res.ok) return;
        const body = await res.json();
        if (!alive || !body?.settings) return;
        setGst(body.settings);
        setGstForm({
          gstin: body.settings.gstin || '',
          rate: String(body.settings.rate ?? 18),
          sac: body.settings.sac || '999722',
          place_of_supply: body.settings.place_of_supply || '',
        });
      } catch {
        /* the card simply stays in its empty state */
      }
    })();
    return () => {
      alive = false;
    };
  }, [societyId]);

  const saveGst = async () => {
    try {
      const res = await fetch('/api/gst/settings', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ ...gstForm, rate: Number(gstForm.rate) }),
      });
      const body = await res.json();
      if (!res.ok) throw new Error(body?.error || 'Could not save');
      setGst(body.settings);
      showToast?.(body.settings.registered ? 'GST is on: invoices now carry the tax split.' : 'Saved. Without a GSTIN no tax is charged.', 'success');
    } catch (err) {
      showToast?.(String((err as Error).message), 'error');
    }
  };

  const stampGst = async () => {
    if (!gstPeriod.trim()) {
      showToast?.('Billing period likhiye, jaise 2026-12', 'info');
      return;
    }
    try {
      const res = await fetch('/api/gst/stamp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ period: gstPeriod.trim() }),
      });
      const body = await res.json();
      if (!res.ok) throw new Error(body?.error || 'Could not stamp');
      showToast?.(
        body.registered
          ? `${body.stamped} invoice(s) stamped with ${body.rate}% GST.`
          : `${body.stamped} invoice(s) checked, but the society has no GSTIN so no tax was added.`,
        'success'
      );
    } catch (err) {
      showToast?.(String((err as Error).message), 'error');
    }
  };

  const [settings, setSettings] = useState<Settings | null>(null);
  const [report, setReport] = useState<Report | null>(null);
  const [period, setPeriod] = useState<string>(thisMonth());
  const [busy, setBusy] = useState<string>('');
  const [lastRun, setLastRun] = useState<RunOut | null>(null);
  const [lateFee, setLateFee] = useState<{ applied: number; total_fee: number; as_of: string } | null>(null);
  const [asOf, setAsOf] = useState<string>(new Date().toISOString().slice(0, 10));
  const [ledgerUnit, setLedgerUnit] = useState<string>('');
  const [ledger, setLedger] = useState<Ledger | null>(null);
  const [desk, setDesk] = useState({ unit: '', amount: '', method: 'Cash', reference: '', note: '' });
  const [deskResult, setDeskResult] = useState<{ status: string; receipt_no: string; leftover: number } | null>(null);
  const [statement, setStatement] = useState<string>('');
  const [statementResult, setStatementResult] = useState<{ parsed: number; matched: number; unmatched: number } | null>(null);
  const [unmatched, setUnmatched] = useState<Unmatched[]>([]);
  const [matchUnit, setMatchUnit] = useState<Record<string, string>>({});
  const [csv, setCsv] = useState<string>('unit,block,name,role,phone,email,parking,area\n');
  const [issued, setIssued] = useState<ImportRow[]>([]);
  const [audit, setAudit] = useState<AuditRow[]>([]);
  const [backup, setBackup] = useState<{ file: string; tables: number; inserts: number; ok: boolean } | null>(null);

  const call = useCallback(
    async <T,>(path: string, init?: RequestInit): Promise<T | null> => {
      try {
        const sep = path.includes('?') ? '&' : '?';
        const res = await fetch(`${path}${sep}society_id=${encodeURIComponent(societyId)}`, {
          ...init,
          headers: { 'Content-Type': 'application/json', ...(init?.headers || {}) },
        });
        const data = await res.json();
        if (!res.ok) {
          showToast?.(String(data?.error || 'Request failed'), 'error');
          return null;
        }
        return data as T;
      } catch (err) {
        showToast?.(String(err), 'error');
        return null;
      }
    },
    [societyId, showToast]
  );

  const loadBase = useCallback(async () => {
    const [s, r, u, a] = await Promise.all([
      call<Settings>('/api/books/settings'),
      call<Report>(`/api/books/report?period=${encodeURIComponent(period)}`),
      call<Unmatched[]>('/api/books/unmatched'),
      call<AuditRow[]>('/api/books/audit?limit=12'),
    ]);
    if (s) setSettings(s);
    if (r) setReport(r);
    if (u) setUnmatched(u);
    if (a) setAudit(a);
  }, [call, period]);

  useEffect(() => {
    void loadBase();
  }, [loadBase]);

  const saveSettings = async () => {
    if (!settings) return;
    setBusy('settings');
    const out = await call<{ success: boolean }>('/api/books/settings', {
      method: 'PUT',
      body: JSON.stringify(settings),
    });
    setBusy('');
    if (out) showToast?.('Billing rules saved', 'success');
  };

  const previewRun = async () => {
    setBusy('preview');
    const out = await call<RunOut>(`/api/books/preview?period=${encodeURIComponent(period)}`);
    setBusy('');
    if (out) {
      setLastRun(out);
      showToast?.(`${out.created} bills ready, ${out.skipped} already there`, 'info');
    }
  };

  const runMonth = async () => {
    setBusy('run');
    const out = await call<RunOut>('/api/books/run', { method: 'POST', body: JSON.stringify({ period }) });
    setBusy('');
    if (out) {
      setLastRun(out);
      showToast?.(`${out.created} maintenance bills for ${out.period} · ${inr(out.total_billed)}`, 'success');
      void loadBase();
    }
  };

  const applyLate = async () => {
    setBusy('late');
    const out = await call<{ applied: number; total_fee: number; as_of: string }>('/api/books/late-fees', {
      method: 'POST',
      body: JSON.stringify({ as_of: asOf }),
    });
    setBusy('');
    if (out) {
      setLateFee(out);
      showToast?.(`Late fee on ${out.applied} flats · ${inr(out.total_fee)}`, 'success');
      void loadBase();
    }
  };

  const openLedger = async () => {
    if (!ledgerUnit.trim()) return;
    setBusy('ledger');
    const out = await call<Ledger>(`/api/books/ledger?unit=${encodeURIComponent(ledgerUnit.trim())}`);
    setBusy('');
    setLedger(out);
  };

  const captureDesk = async () => {
    const amount = Number(desk.amount);
    if (!desk.unit.trim() || !(amount > 0)) {
      showToast?.('Flat number and a positive amount are needed', 'error');
      return;
    }
    setBusy('desk');
    const out = await call<{ status: string; receipt_no: string; leftover: number }>('/api/books/offline-payment', {
      method: 'POST',
      body: JSON.stringify({
        unit: desk.unit.trim(),
        amount,
        method: desk.method,
        reference: desk.reference,
        note: desk.note,
      }),
    });
    setBusy('');
    if (out) {
      setDeskResult(out);
      setDesk({ unit: '', amount: '', method: desk.method, reference: '', note: '' });
      showToast?.(out.status === 'MATCHED' ? `Receipted · ${out.receipt_no}` : 'Saved, waiting to be matched', 'success');
      void loadBase();
    }
  };

  const importStatement = async () => {
    if (!statement.trim()) {
      showToast?.('Paste the statement lines first', 'error');
      return;
    }
    setBusy('statement');
    const out = await call<{ parsed: number; matched: number; unmatched: number }>('/api/books/statement', {
      method: 'POST',
      body: JSON.stringify({ text: statement }),
    });
    setBusy('');
    if (out) {
      setStatementResult(out);
      setStatement('');
      showToast?.(`${out.matched} of ${out.parsed} credits matched to flats`, 'success');
      void loadBase();
    }
  };

  const matchOne = async (id: string) => {
    const unit = (matchUnit[id] || '').trim();
    if (!unit) {
      showToast?.('Type the flat this money belongs to', 'error');
      return;
    }
    setBusy(id);
    const out = await call<{ success: boolean }>(`/api/books/unmatched/${id}/match`, {
      method: 'POST',
      body: JSON.stringify({ unit }),
    });
    setBusy('');
    if (out) {
      showToast?.(`Matched to ${unit} and receipted`, 'success');
      void loadBase();
    }
  };

  const importCsv = async () => {
    if (!csv.trim()) return;
    setBusy('csv');
    const out = await call<{ created: number; skipped: number; rows: ImportRow[] }>('/api/books/import-residents', {
      method: 'POST',
      body: JSON.stringify({ csv }),
    });
    setBusy('');
    if (out) {
      setIssued(out.rows);
      showToast?.(`${out.created} enrolled, ${out.skipped} skipped`, 'success');
    }
  };

  const downloadCredentials = () => {
    const lines = ['Unit,Name,Role,Login ID,PIN'];
    issued
      .filter((r) => r.status === 'created')
      .forEach((r) => lines.push([r.unit, r.name, r.role, r.login_id || '', r.pin || ''].join(',')));
    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'smartaisociety-issued-ids.csv';
    a.click();
    URL.revokeObjectURL(url);
  };

  const takeBackup = async () => {
    setBusy('backup');
    const made = await call<{ backup: { file: string; tables: number; inserts: number } }>('/api/books/backup', {
      method: 'POST',
    });
    const verified = await call<{ file: string; tables: number; inserts: number; ok: boolean }>('/api/books/backup/verify');
    setBusy('');
    if (made && verified) {
      setBackup({ file: verified.file, tables: verified.tables, inserts: verified.inserts, ok: verified.ok });
      showToast?.(verified.ok ? 'Backup taken and read back' : 'Backup could not be verified', verified.ok ? 'success' : 'error');
    }
  };

  const downloadDues = () => {
    window.open(`/api/books/dues.csv?society_id=${encodeURIComponent(societyId)}`, '_blank');
  };

  const card = 'bg-white rounded-3xl border border-slate-200/80 p-5 shadow-xs';
  const label = 'text-[10px] font-mono uppercase tracking-wider text-slate-500';
  const input =
    'w-full px-3 py-2 text-xs rounded-xl border border-slate-200 bg-white text-slate-900 focus:outline-none focus:ring-2 focus:ring-emerald-500/30';
  const primary =
    'px-3.5 py-2 bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white text-xs font-bold rounded-xl flex items-center gap-1.5 cursor-pointer';
  const ghost =
    'px-3 py-2 bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-bold rounded-xl flex items-center gap-1.5 cursor-pointer';

  return (
    <div className="space-y-5">
      {/* GST and the accountant's exports */}
      <div className={`${card} !p-4`}>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <p className="text-sm font-black text-slate-900">GST and accountant exports</p>
            <p className="text-[11px] text-slate-500">
              {gst?.registered
                ? `Registered: ${gst.gstin} · ${gst.rate}% · SAC ${gst.sac}`
                : 'Not registered. Add the society GSTIN to charge GST on maintenance, otherwise bills stay untaxed.'}
            </p>
          </div>
          <div className="flex gap-1.5">
            <a
              href={`/api/gst/gstr1.csv?period=${encodeURIComponent(gstPeriod)}&society_id=${encodeURIComponent(societyId)}`}
              className="rounded-lg bg-slate-900 px-2.5 py-1.5 text-[10px] font-bold text-white"
            >
              GSTR-1 CSV
            </a>
            <a
              href={`/api/gst/tally.csv?society_id=${encodeURIComponent(societyId)}`}
              className="rounded-lg bg-emerald-600 px-2.5 py-1.5 text-[10px] font-bold text-white"
            >
              Tally daybook
            </a>
          </div>
        </div>
        <div className="mt-2 grid gap-1.5 sm:grid-cols-2 lg:grid-cols-5">
          <input
            value={gstForm.gstin}
            onChange={(event) => setGstForm({ ...gstForm, gstin: event.target.value.toUpperCase() })}
            placeholder="GSTIN"
            className="rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
          />
          <input
            value={gstForm.rate}
            onChange={(event) => setGstForm({ ...gstForm, rate: event.target.value })}
            placeholder="Rate %"
            className="rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
          />
          <input
            value={gstForm.sac}
            onChange={(event) => setGstForm({ ...gstForm, sac: event.target.value })}
            placeholder="SAC"
            className="rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
          />
          <input
            value={gstForm.place_of_supply}
            onChange={(event) => setGstForm({ ...gstForm, place_of_supply: event.target.value })}
            placeholder="Place of supply"
            className="rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
          />
          <button onClick={saveGst} className="rounded-lg bg-slate-900 px-2 py-1.5 text-[11px] font-bold text-white">
            Save GST
          </button>
        </div>
        <div className="mt-1.5 flex flex-wrap items-center gap-1.5">
          <input
            value={gstPeriod}
            onChange={(event) => setGstPeriod(event.target.value)}
            placeholder="Period for stamping, e.g. 2026-12"
            className="w-56 rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
          />
          <button onClick={stampGst} className="rounded-lg bg-cyan-600 px-2.5 py-1.5 text-[10px] font-bold text-white">
            Stamp tax on that month
          </button>
          <span className="text-[10px] text-slate-400">
            Tax is split out of the total, so a bill never changes amount, it only shows its CGST and SGST.
          </span>
        </div>
      </div>

      {/* KPI strip */}
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-3">
        {[
          { k: 'Billed', v: inr(report?.billed || 0), s: `${report?.bills || 0} bills`, c: 'text-slate-900' },
          { k: 'Collected', v: inr(report?.collected || 0), s: `${report?.paid_bills || 0} paid`, c: 'text-emerald-600' },
          { k: 'Outstanding', v: inr(report?.outstanding || 0), s: `${report?.defaulters || 0} flats`, c: 'text-rose-600' },
          { k: 'Collection rate', v: `${report?.collection_rate || 0}%`, s: `period ${report?.period || '-'}`, c: 'text-slate-900' },
          { k: 'Flats on the books', v: `${report?.flats || 0}`, s: 'active residents', c: 'text-slate-900' },
        ].map((kpi) => (
          <div key={kpi.k} className={`${card} !p-4`}>
            <p className={label}>{kpi.k}</p>
            <p className={`text-xl font-black mt-1 ${kpi.c}`}>{kpi.v}</p>
            <p className="text-[10px] text-slate-400 mt-0.5">{kpi.s}</p>
          </div>
        ))}
      </div>

      <div className="grid lg:grid-cols-2 gap-5">
        {/* Monthly run */}
        <div className={card}>
          <div className="flex items-start justify-between gap-3">
            <div>
              <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
                <Play className="w-4 h-4 text-emerald-600" /> Monthly maintenance run
              </h3>
              <p className="text-xs text-slate-500 mt-0.5">
                One bill per occupied flat, generated from the rate below. Running the same month twice adds nothing.
              </p>
            </div>
          </div>
          <div className="mt-4 grid grid-cols-2 gap-3">
            <div>
              <p className={label}>Period</p>
              <input className={input} value={period} onChange={(e) => setPeriod(e.target.value)} placeholder="2026-12" />
            </div>
            <div>
              <p className={label}>Due date</p>
              <input className={`${input} bg-slate-50`} value={lastRun?.due_date || '-'} readOnly />
            </div>
          </div>
          <div className="mt-3 flex flex-wrap items-center gap-2">
            <button className={ghost} onClick={previewRun} disabled={busy === 'preview'}>
              <Search className="w-3.5 h-3.5" /> Preview
            </button>
            <button className={primary} onClick={runMonth} disabled={busy === 'run'}>
              <Receipt className="w-3.5 h-3.5" /> {busy === 'run' ? 'Generating…' : 'Generate bills'}
            </button>
            <button className={ghost} onClick={downloadDues}>
              <FileSpreadsheet className="w-3.5 h-3.5" /> Dues CSV
            </button>
          </div>
          {lastRun && (
            <p className="mt-3 text-xs text-slate-600 bg-emerald-50 border border-emerald-100 rounded-xl px-3 py-2">
              {lastRun.period}: <b>{lastRun.created}</b> new bills, <b>{lastRun.skipped}</b> already there,{' '}
              <b>{inr(lastRun.total_billed)}</b> billed across {lastRun.flats} flats.
            </p>
          )}

          <div className="mt-4 pt-4 border-t border-slate-100 grid grid-cols-2 gap-3">
            {settings &&
              (
                [
                  ['rate_per_sqft', 'Rate / sqft'],
                  ['fixed_maintenance', 'Fixed maintenance'],
                  ['late_fee_percent', 'Late fee % / month'],
                  ['grace_days', 'Grace days'],
                  ['billing_day', 'Billing day'],
                  ['default_area_sqft', 'Default area (sqft)'],
                ] as const
              ).map(([key, text]) => (
                <div key={key}>
                  <p className={label}>{text}</p>
                  <input
                    className={input}
                    type="number"
                    value={String(settings[key])}
                    onChange={(e) => setSettings({ ...settings, [key]: Number(e.target.value) })}
                  />
                </div>
              ))}
          </div>
          <button className={`${primary} mt-3`} onClick={saveSettings} disabled={busy === 'settings'}>
            <CheckCircle2 className="w-3.5 h-3.5" /> Save billing rules
          </button>
        </div>

        {/* Late fee + ageing */}
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <Clock className="w-4 h-4 text-amber-500" /> Late fee on defaulters
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">
            After the grace days, an overdue maintenance bill earns a fee as its own payable line, so the resident can pay
            it and get a receipt. Never applied twice for the same month.
          </p>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div>
              <p className={label}>Calculate as on</p>
              <input className={input} type="date" value={asOf} onChange={(e) => setAsOf(e.target.value)} />
            </div>
            <div className="flex items-end">
              <button className={primary} onClick={applyLate} disabled={busy === 'late'}>
                <Clock className="w-3.5 h-3.5" /> {busy === 'late' ? 'Applying…' : 'Apply late fee'}
              </button>
            </div>
          </div>
          {lateFee && (
            <p className="mt-3 text-xs text-slate-600 bg-amber-50 border border-amber-100 rounded-xl px-3 py-2">
              {lateFee.applied} flats charged <b>{inr(lateFee.total_fee)}</b> as on {lateFee.as_of}.
            </p>
          )}
          <div className="mt-4">
            <p className={label}>Ageing of dues</p>
            <div className="mt-2 space-y-1.5">
              {(report?.ageing || []).map((b) => (
                <div key={b.bucket} className="flex items-center gap-2">
                  <span className="text-[10px] font-mono text-slate-500 w-20">{b.bucket}</span>
                  <div className="flex-1 h-2 rounded-full bg-slate-100 overflow-hidden">
                    <div
                      className="h-full bg-amber-400"
                      style={{
                        width: `${Math.min(
                          100,
                          (b.amount / Math.max(1, ...(report?.ageing || []).map((x) => x.amount))) * 100
                        )}%`,
                      }}
                    />
                  </div>
                  <span className="text-[10px] font-bold text-slate-700 w-20 text-right">{inr(b.amount)}</span>
                </div>
              ))}
            </div>
          </div>
          {(report?.top_defaulters?.length || 0) > 0 && (
            <div className="mt-3">
              <p className={label}>Biggest dues</p>
              <div className="mt-1 divide-y divide-slate-100">
                {(report?.top_defaulters || []).slice(0, 4).map((d) => (
                  <div key={d.unit} className="flex items-center justify-between py-1.5 text-xs">
                    <span className="font-bold text-slate-800">
                      {d.unit} <span className="font-normal text-slate-400">{d.name}</span>
                    </span>
                    <span className="text-rose-600 font-bold">
                      {inr(d.amount)} <span className="text-[10px] font-mono text-slate-400">{d.days_overdue}d</span>
                    </span>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </div>

      <div className="grid lg:grid-cols-2 gap-5">
        {/* Money at the desk */}
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <Wallet className="w-4 h-4 text-emerald-600" /> Cash / cheque at the desk
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">
            Money that did not come through the app. It settles that flat's oldest pending bills and mints a receipt in
            the same call; anything left over is kept as unallocated credit, not lost.
          </p>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div>
              <p className={label}>Flat</p>
              <input className={input} value={desk.unit} onChange={(e) => setDesk({ ...desk, unit: e.target.value })} placeholder="B-402" />
            </div>
            <div>
              <p className={label}>Amount</p>
              <input className={input} type="number" value={desk.amount} onChange={(e) => setDesk({ ...desk, amount: e.target.value })} placeholder="2500" />
            </div>
            <div>
              <p className={label}>Method</p>
              <select className={input} value={desk.method} onChange={(e) => setDesk({ ...desk, method: e.target.value })}>
                {['Cash', 'Cheque', 'UPI', 'NEFT', 'Card'].map((m) => (
                  <option key={m}>{m}</option>
                ))}
              </select>
            </div>
            <div>
              <p className={label}>Reference</p>
              <input className={input} value={desk.reference} onChange={(e) => setDesk({ ...desk, reference: e.target.value })} placeholder="cheque no / UTR" />
            </div>
          </div>
          <button className={`${primary} mt-3`} onClick={captureDesk} disabled={busy === 'desk'}>
            <Receipt className="w-3.5 h-3.5" /> {busy === 'desk' ? 'Receipting…' : 'Record and receipt'}
          </button>
          {deskResult && (
            <p className="mt-3 text-xs text-slate-600 bg-emerald-50 border border-emerald-100 rounded-xl px-3 py-2">
              {deskResult.status === 'MATCHED' ? 'Receipts minted: ' : 'Saved without a matching bill. '}
              <b className="font-mono">{deskResult.receipt_no || '-'}</b>
              {deskResult.leftover > 0 && <> · {inr(deskResult.leftover)} kept as credit</>}
            </p>
          )}
        </div>

        {/* Ledger */}
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <Landmark className="w-4 h-4 text-slate-700" /> Flat ledger
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">Every bill and every receipt of one flat, with the balance.</p>
          <div className="mt-3 flex gap-2">
            <input className={input} value={ledgerUnit} onChange={(e) => setLedgerUnit(e.target.value)} placeholder="Flat, e.g. B-402" />
            <button className={ghost} onClick={openLedger} disabled={busy === 'ledger'}>
              <Search className="w-3.5 h-3.5" /> Open
            </button>
          </div>
          {ledger && (
            <div className="mt-3">
              <div className="flex items-center justify-between text-xs">
                <span className="font-bold text-slate-900">
                  {ledger.unit} {ledger.resident?.name && <span className="font-normal text-slate-400">· {ledger.resident.name}</span>}
                </span>
                <span className={ledger.outstanding > 0 ? 'text-rose-600 font-bold' : 'text-emerald-600 font-bold'}>
                  {ledger.outstanding > 0 ? `${inr(ledger.outstanding)} due` : 'Clear'}
                </span>
              </div>
              <div className="mt-2 max-h-52 overflow-y-auto divide-y divide-slate-100">
                {ledger.bills.map((b) => (
                  <div key={b.id} className="flex items-center justify-between py-1.5 text-[11px]">
                    <span className="text-slate-700">
                      {b.label} <span className="font-mono text-slate-400">{b.reference}</span>
                    </span>
                    <span className="flex items-center gap-2">
                      <span className="font-bold text-slate-800">{inr(b.amount)}</span>
                      <span
                        className={`px-1.5 py-0.5 rounded-md text-[9px] font-bold ${
                          b.status.toLowerCase() === 'paid' ? 'bg-emerald-50 text-emerald-700' : 'bg-rose-50 text-rose-600'
                        }`}
                      >
                        {b.status}
                      </span>
                    </span>
                  </div>
                ))}
                {ledger.bills.length === 0 && <p className="py-2 text-[11px] text-slate-400">No bills on this flat yet.</p>}
              </div>
              {ledger.receipts.length > 0 && (
                <p className="mt-2 text-[10px] font-mono text-slate-400">
                  {ledger.receipts.length} receipts · last {ledger.receipts[0].receipt_no}
                </p>
              )}
            </div>
          )}
        </div>
      </div>

      <div className="grid lg:grid-cols-2 gap-5">
        {/* Statement reconciliation */}
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <Upload className="w-4 h-4 text-sky-600" /> Bank / UPI statement match
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">
            Paste credit lines. Each one is tried against the pending bills by exact amount, then by the flat written in
            the narration. Whatever cannot be proven waits in the queue below.
          </p>
          <textarea
            className={`${input} mt-3 h-24 font-mono`}
            value={statement}
            onChange={(e) => setStatement(e.target.value)}
            placeholder={'01/12/2026  UPI/CR/412345678901 B-402 MAINTENANCE 2500.00'}
          />
          <button className={`${primary} mt-2`} onClick={importStatement} disabled={busy === 'statement'}>
            <ArrowRight className="w-3.5 h-3.5" /> {busy === 'statement' ? 'Matching…' : 'Import and match'}
          </button>
          {statementResult && (
            <p className="mt-2 text-xs text-slate-600">
              {statementResult.parsed} lines · {statementResult.matched} matched · {statementResult.unmatched} waiting
            </p>
          )}
          <div className="mt-3">
            <p className={label}>Unmatched money ({unmatched.length})</p>
            <div className="mt-1 space-y-2">
              {unmatched.slice(0, 5).map((u) => (
                <div key={u.id} className="flex items-center gap-2 bg-amber-50/60 border border-amber-100 rounded-xl px-2.5 py-2">
                  <AlertTriangle className="w-3.5 h-3.5 text-amber-500 shrink-0" />
                  <div className="min-w-0 flex-1">
                    <p className="text-[11px] font-bold text-slate-800">
                      {inr(u.amount)} <span className="font-normal text-slate-500">{u.paid_on}</span>
                    </p>
                    <p className="text-[10px] text-slate-500 truncate">{u.narration || u.reference}</p>
                  </div>
                  <input
                    className="w-20 px-2 py-1 text-[11px] rounded-lg border border-slate-200"
                    placeholder="flat"
                    value={matchUnit[u.id] || ''}
                    onChange={(e) => setMatchUnit({ ...matchUnit, [u.id]: e.target.value })}
                  />
                  <button className="px-2 py-1 bg-slate-900 text-white text-[10px] font-bold rounded-lg cursor-pointer" onClick={() => matchOne(u.id)}>
                    Match
                  </button>
                </div>
              ))}
              {unmatched.length === 0 && <p className="text-[11px] text-slate-400">Nothing waiting. Every credit is accounted for.</p>}
            </div>
          </div>
        </div>

        {/* Bulk enrolment */}
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <Users className="w-4 h-4 text-violet-600" /> Bulk enrolment from CSV
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">
            A 400 flat colony cannot be typed one at a time. Each row becomes a resident with their own login ID and PIN;
            a duplicate flat is skipped, never overwritten.
          </p>
          <textarea
            className={`${input} mt-3 h-28 font-mono`}
            value={csv}
            onChange={(e) => setCsv(e.target.value)}
          />
          <div className="mt-2 flex gap-2">
            <button className={primary} onClick={importCsv} disabled={busy === 'csv'}>
              <Users className="w-3.5 h-3.5" /> {busy === 'csv' ? 'Enrolling…' : 'Enrol these rows'}
            </button>
            {issued.length > 0 && (
              <button className={ghost} onClick={downloadCredentials}>
                <Download className="w-3.5 h-3.5" /> Issued IDs CSV
              </button>
            )}
          </div>
          {issued.length > 0 && (
            <div className="mt-3 max-h-40 overflow-y-auto divide-y divide-slate-100">
              {issued.map((r, i) => (
                <div key={`${r.unit}-${i}`} className="flex items-center justify-between py-1.5 text-[11px]">
                  <span className="font-bold text-slate-800">
                    {r.unit} <span className="font-normal text-slate-400">{r.name}</span>
                  </span>
                  {r.status === 'created' ? (
                    <span className="font-mono text-emerald-700">
                      {r.login_id} · {r.pin}
                    </span>
                  ) : (
                    <span className="text-slate-400">{r.reason}</span>
                  )}
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      {/* Audit + backup */}
      <div className="grid lg:grid-cols-2 gap-5">
        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <ShieldCheck className="w-4 h-4 text-slate-700" /> Who changed what
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">Every admin write on the colony, newest first.</p>
          <div className="mt-2 max-h-56 overflow-y-auto divide-y divide-slate-100">
            {audit.map((a) => (
              <div key={a.id} className="py-1.5">
                <p className="text-[11px] text-slate-700">
                  <span className="font-mono text-[10px] text-slate-400">{a.method}</span> {a.path}
                </p>
                <p className="text-[10px] text-slate-400 truncate">
                  {a.summary || '-'} · {String(a.at).slice(0, 19).replace('T', ' ')}
                </p>
              </div>
            ))}
            {audit.length === 0 && <p className="text-[11px] text-slate-400">No writes yet.</p>}
          </div>
        </div>

        <div className={card}>
          <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
            <DatabaseBackup className="w-4 h-4 text-slate-700" /> Backup and restore proof
          </h3>
          <p className="text-xs text-slate-500 mt-0.5">
            Takes a full SQL dump and reads it back, so "backup taken" is a measured fact and not a promise.
          </p>
          <div className="mt-3 flex gap-2">
            <button className={primary} onClick={takeBackup} disabled={busy === 'backup'}>
              <RefreshCw className={`w-3.5 h-3.5 ${busy === 'backup' ? 'animate-spin' : ''}`} /> Backup and verify
            </button>
            <button className={ghost} onClick={() => void loadBase()}>
              <RefreshCw className="w-3.5 h-3.5" /> Refresh
            </button>
          </div>
          {backup && (
            <div className="mt-3 text-xs bg-slate-50 border border-slate-200 rounded-xl px-3 py-2">
              <p className={backup.ok ? 'text-emerald-700 font-bold' : 'text-rose-600 font-bold'}>
                {backup.ok ? 'Verified' : 'Not verified'} · {backup.tables} tables · {backup.inserts} inserts
              </p>
              <p className="font-mono text-[10px] text-slate-500 mt-0.5 truncate">{backup.file}</p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
