import { useCallback, useEffect, useState } from 'react';
import { AlertTriangle, CheckCircle2, FileText, KeyRound, Loader2, ShieldCheck, Truck, UserCheck } from 'lucide-react';

/**
 * Tenant paperwork desk.
 *
 * The society's most common argument is the one about a tenant: whose agreement lapsed, whose police
 * verification is old, who moved out with the dues unpaid. This desk is the register that ends the
 * argument, and the gate terminal reads the same rows, so a flat with lapsed paperwork is visible at
 * the barrier and not only in a drawer.
 */

const HEADERS = (societyId: string, token: string) => ({
  'Content-Type': 'application/json',
  'x-colony-id': societyId,
  'x-colony-token': token,
});

interface Summary {
  flats: number;
  tenants: number;
  active_agreements: number;
  expired_agreements: number;
  verifications_valid: number;
  verifications_expired: number;
  nocs_pending: number;
  moves_pending: number;
  expiring_30d: { unit: string; what: string; on: string }[];
}

interface UnitRow {
  unit: string;
  resident_type: string;
  occupant: string;
  is_tenant: boolean;
  agreement: { id: string; tenant: string; start_on: string; end_on: string; state: string; rent_inr: number } | null;
  verification: { id: string; expires_on: string; state: string; ref_no: string } | null;
  flags: string[];
  clear: boolean;
}

interface Noc {
  id: string;
  unit: string;
  kind: string;
  reason: string;
  fee_inr: number;
  status: string;
  created_at: string;
}

export default function TenancyDesk({ societyId, token }: { societyId: string; token: string }) {
  const [summary, setSummary] = useState<Summary | null>(null);
  const [units, setUnits] = useState<UnitRow[]>([]);
  const [nocs, setNocs] = useState<Noc[]>([]);
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [agreement, setAgreement] = useState({ unit: '', tenant_name: '', tenant_phone: '', owner_name: '', start_on: '', end_on: '', rent: '' });
  const [verification, setVerification] = useState({ unit: '', tenant_name: '', police_station: '', ref_no: '', verified_on: '', expires_on: '' });
  const [move, setMove] = useState({ unit: '', kind: 'out', person_name: '', meter_electric: '', meter_water: '' });

  const load = useCallback(async () => {
    if (!societyId || !token) return;
    try {
      const headers = HEADERS(societyId, token);
      const query = `?society_id=${encodeURIComponent(societyId)}`;
      const [summaryRes, unitsRes, nocsRes] = await Promise.all([
        fetch(`/api/tenancy/summary${query}`, { headers }),
        fetch(`/api/tenancy/units${query}`, { headers }),
        fetch(`/api/tenancy/nocs${query}`, { headers }),
      ]);
      setSummary(await summaryRes.json());
      const unitsJson = await unitsRes.json();
      setUnits(Array.isArray(unitsJson?.units) ? unitsJson.units : []);
      const nocsJson = await nocsRes.json();
      setNocs(Array.isArray(nocsJson?.nocs) ? nocsJson.nocs : []);
    } catch {
      /* keep the last good view */
    }
  }, [societyId, token]);

  useEffect(() => {
    load();
  }, [load]);

  const post = async (path: string, body: unknown, tag: string) => {
    setBusy(tag);
    setNote('');
    try {
      const res = await fetch(path, { method: 'POST', headers: HEADERS(societyId, token), body: JSON.stringify(body) });
      const json = await res.json();
      if (!res.ok || json?.ok === false) throw new Error(json?.error || 'That did not go through.');
      setNote(json?.warning || 'Saved.');
      await load();
      return true;
    } catch (err) {
      setNote(String((err as Error).message));
      return false;
    } finally {
      setBusy('');
    }
  };

  const flagLabel: Record<string, string> = {
    NO_AGREEMENT: 'No agreement',
    AGREEMENT_EXPIRED: 'Agreement expired',
    NO_POLICE_VERIFICATION: 'No police verification',
    POLICE_VERIFICATION_INVALID: 'Verification lapsed',
  };

  return (
    <div className="space-y-4">
      <div className="grid gap-2 sm:grid-cols-3 lg:grid-cols-6">
        {[
          { label: 'Flats', value: summary?.flats ?? 0 },
          { label: 'Tenants', value: summary?.tenants ?? 0 },
          { label: 'Agreements live', value: summary?.active_agreements ?? 0 },
          { label: 'Agreements lapsed', value: summary?.expired_agreements ?? 0, bad: (summary?.expired_agreements ?? 0) > 0 },
          { label: 'Verification lapsed', value: summary?.verifications_expired ?? 0, bad: (summary?.verifications_expired ?? 0) > 0 },
          { label: 'NOC pending', value: summary?.nocs_pending ?? 0 },
        ].map((card) => (
          <div key={card.label} className="rounded-xl border border-slate-200 bg-white p-2.5">
            <p className="text-[10px] uppercase tracking-wide text-slate-500">{card.label}</p>
            <p className={`text-lg font-black ${card.bad ? 'text-rose-600' : 'text-slate-900'}`}>{card.value}</p>
          </div>
        ))}
      </div>

      {summary?.expiring_30d?.length ? (
        <div className="rounded-xl border border-amber-200 bg-amber-50 p-3">
          <p className="flex items-center gap-1.5 text-xs font-bold text-amber-800">
            <AlertTriangle className="h-3.5 w-3.5" /> Next 30 days
          </p>
          <p className="mt-1 text-[11px] text-amber-700">
            {summary.expiring_30d.map((row) => `${row.unit} ${row.what} on ${row.on}`).join(' · ')}
          </p>
        </div>
      ) : null}

      <div className="overflow-hidden rounded-xl border border-slate-200">
        <table className="w-full text-left text-[11px]">
          <thead className="bg-slate-100 text-slate-600">
            <tr>
              <th className="px-2 py-1.5">Flat</th>
              <th className="px-2 py-1.5">Occupant</th>
              <th className="px-2 py-1.5">Agreement</th>
              <th className="px-2 py-1.5">Police verification</th>
              <th className="px-2 py-1.5">Status</th>
            </tr>
          </thead>
          <tbody>
            {units.filter((row) => row.is_tenant || row.flags.length > 0).length === 0 ? (
              <tr>
                <td colSpan={5} className="px-2 py-3 text-center text-slate-400">
                  No tenant on the register yet. Add an agreement below and this fills itself.
                </td>
              </tr>
            ) : (
              units
                .filter((row) => row.is_tenant || row.flags.length > 0)
                .map((row) => (
                  <tr key={row.unit} className="border-t border-slate-100">
                    <td className="px-2 py-1.5 font-bold text-slate-800">{row.unit}</td>
                    <td className="px-2 py-1.5 text-slate-600">{row.occupant || '—'}</td>
                    <td className="px-2 py-1.5 text-slate-500">
                      {row.agreement ? `${row.agreement.start_on} → ${row.agreement.end_on} (${row.agreement.state})` : '—'}
                    </td>
                    <td className="px-2 py-1.5 text-slate-500">
                      {row.verification ? `${row.verification.ref_no || 'ref'} · ${row.verification.state} · ${row.verification.expires_on}` : '—'}
                    </td>
                    <td className="px-2 py-1.5">
                      {row.clear ? (
                        <span className="inline-flex items-center gap-1 text-emerald-600 font-semibold">
                          <CheckCircle2 className="h-3 w-3" /> Current
                        </span>
                      ) : (
                        <span className="inline-flex flex-wrap gap-1">
                          {row.flags.map((flag) => (
                            <span key={flag} className="rounded bg-rose-100 px-1.5 py-0.5 text-[10px] font-semibold text-rose-700">
                              {flagLabel[flag] || flag}
                            </span>
                          ))}
                        </span>
                      )}
                    </td>
                  </tr>
                ))
            )}
          </tbody>
        </table>
      </div>

      <div className="grid gap-3 lg:grid-cols-3">
        <div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3">
          <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
            <FileText className="h-3.5 w-3.5" /> Rent agreement
          </p>
          <input value={agreement.unit} onChange={(event) => setAgreement({ ...agreement, unit: event.target.value })} placeholder="Flat" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={agreement.tenant_name} onChange={(event) => setAgreement({ ...agreement, tenant_name: event.target.value })} placeholder="Tenant name" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={agreement.tenant_phone} onChange={(event) => setAgreement({ ...agreement, tenant_phone: event.target.value })} placeholder="Tenant phone" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={agreement.owner_name} onChange={(event) => setAgreement({ ...agreement, owner_name: event.target.value })} placeholder="Owner name" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <div className="flex gap-2">
            <input value={agreement.start_on} onChange={(event) => setAgreement({ ...agreement, start_on: event.target.value })} placeholder="Start YYYY-MM-DD" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
            <input value={agreement.end_on} onChange={(event) => setAgreement({ ...agreement, end_on: event.target.value })} placeholder="End YYYY-MM-DD" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          </div>
          <input value={agreement.rent} onChange={(event) => setAgreement({ ...agreement, rent: event.target.value })} placeholder="Rent per month" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <button
            onClick={() => post('/api/tenancy/agreements', agreement, 'agreement')}
            disabled={busy === 'agreement'}
            className="inline-flex w-full items-center justify-center gap-1.5 rounded-lg bg-slate-900 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
          >
            {busy === 'agreement' ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <KeyRound className="h-3.5 w-3.5" />}
            File agreement
          </button>
        </div>

        <div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3">
          <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
            <ShieldCheck className="h-3.5 w-3.5" /> Police verification
          </p>
          <input value={verification.unit} onChange={(event) => setVerification({ ...verification, unit: event.target.value })} placeholder="Flat" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={verification.tenant_name} onChange={(event) => setVerification({ ...verification, tenant_name: event.target.value })} placeholder="Tenant name" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={verification.police_station} onChange={(event) => setVerification({ ...verification, police_station: event.target.value })} placeholder="Police station" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <input value={verification.ref_no} onChange={(event) => setVerification({ ...verification, ref_no: event.target.value })} placeholder="Reference number" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <div className="flex gap-2">
            <input value={verification.verified_on} onChange={(event) => setVerification({ ...verification, verified_on: event.target.value })} placeholder="Verified on" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
            <input value={verification.expires_on} onChange={(event) => setVerification({ ...verification, expires_on: event.target.value })} placeholder="Valid till" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          </div>
          <button
            onClick={() => post('/api/tenancy/verifications', verification, 'verification')}
            disabled={busy === 'verification'}
            className="inline-flex w-full items-center justify-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
          >
            {busy === 'verification' ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <UserCheck className="h-3.5 w-3.5" />}
            File verification
          </button>
        </div>

        <div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3">
          <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
            <Truck className="h-3.5 w-3.5" /> Move in / out
          </p>
          <input value={move.unit} onChange={(event) => setMove({ ...move, unit: event.target.value })} placeholder="Flat" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <div className="flex gap-2">
            <button
              onClick={() => setMove({ ...move, kind: 'in' })}
              className={`w-1/2 rounded-lg px-2 py-1 text-xs font-semibold ${move.kind === 'in' ? 'bg-slate-900 text-white' : 'bg-slate-100 text-slate-600'}`}
            >
              Move in
            </button>
            <button
              onClick={() => setMove({ ...move, kind: 'out' })}
              className={`w-1/2 rounded-lg px-2 py-1 text-xs font-semibold ${move.kind === 'out' ? 'bg-slate-900 text-white' : 'bg-slate-100 text-slate-600'}`}
            >
              Move out
            </button>
          </div>
          <input value={move.person_name} onChange={(event) => setMove({ ...move, person_name: event.target.value })} placeholder="Who is moving" className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          <div className="flex gap-2">
            <input value={move.meter_electric} onChange={(event) => setMove({ ...move, meter_electric: event.target.value })} placeholder="Electric reading" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
            <input value={move.meter_water} onChange={(event) => setMove({ ...move, meter_water: event.target.value })} placeholder="Water reading" className="w-1/2 rounded-lg border border-slate-200 px-2 py-1.5 text-xs" />
          </div>
          <button
            onClick={() => post('/api/tenancy/moves', move, 'move')}
            disabled={busy === 'move'}
            className="inline-flex w-full items-center justify-center gap-1.5 rounded-lg bg-cyan-600 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
          >
            {busy === 'move' ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Truck className="h-3.5 w-3.5" />}
            Record move
          </button>
        </div>
      </div>

      {nocs.length ? (
        <div className="rounded-xl border border-slate-200 bg-white p-3">
          <p className="text-xs font-bold text-slate-800">NOC requests</p>
          <div className="mt-2 space-y-1.5">
            {nocs.slice(0, 8).map((noc) => (
              <div key={noc.id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-slate-50 px-2 py-1.5">
                <span className="text-[11px] text-slate-700">
                  {noc.unit} · {noc.kind} · {noc.reason || 'no reason given'} {noc.fee_inr ? `· ₹${noc.fee_inr}` : ''}
                </span>
                {noc.status === 'pending' ? (
                  <span className="flex gap-1.5">
                    <button
                      onClick={() => post(`/api/tenancy/nocs/${noc.id}/decide`, { decision: 'approved', decided_by: 'committee' }, `noc-${noc.id}`)}
                      className="rounded bg-emerald-600 px-2 py-0.5 text-[10px] font-semibold text-white"
                    >
                      Approve
                    </button>
                    <button
                      onClick={() => post(`/api/tenancy/nocs/${noc.id}/decide`, { decision: 'rejected', decided_by: 'committee' }, `noc-${noc.id}`)}
                      className="rounded bg-rose-600 px-2 py-0.5 text-[10px] font-semibold text-white"
                    >
                      Reject
                    </button>
                  </span>
                ) : (
                  <span className="text-[10px] font-semibold uppercase text-slate-500">{noc.status}</span>
                )}
              </div>
            ))}
          </div>
        </div>
      ) : null}

      {note ? <p className="text-[11px] text-slate-600">{note}</p> : null}
    </div>
  );
}
