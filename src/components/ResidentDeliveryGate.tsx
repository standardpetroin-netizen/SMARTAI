import { useCallback, useEffect, useState } from 'react';
import { CheckCircle2, Copy, Package, RefreshCw, ShieldCheck } from 'lucide-react';

/**
 * The resident's side of the delivery gate, on the website.
 *
 * OWNER 18 Dec 2026: the guard sees the delivery boy's photo, the order and the flat, and admits him
 * only when the OTP the resident received matches. That code has to live where the resident already
 * is, so this card shows it, sends a fresh one when the boy loses it, and closes the pass once the
 * parcel is in hand.
 */

interface Props {
  unit: string;
  societyId?: string;
}

type Pass = {
  id: string;
  carrier: string;
  order_ref: string;
  item_desc: string;
  permission: string;
  agent_name: string;
  photo: string;
  status: string;
  otp: string;
  attempts_left: number;
  rejection_reason: string;
  admitted_at: string;
  created_at: string;
};

const STATUS: Record<string, { label: string; className: string }> = {
  AWAITING_OTP: { label: 'Gate par', className: 'bg-violet-100 text-violet-800 border-violet-200' },
  ADMITTED: { label: 'Andar', className: 'bg-emerald-100 text-emerald-800 border-emerald-200' },
  DELIVERED: { label: 'Delivered', className: 'bg-slate-100 text-slate-700 border-slate-200' },
  REJECTED: { label: 'Refused', className: 'bg-rose-100 text-rose-800 border-rose-200' },
  EXPIRED: { label: 'Expired', className: 'bg-rose-100 text-rose-700 border-rose-200' },
};

export default function ResidentDeliveryGate({ unit, societyId }: Props) {
  const [passes, setPasses] = useState<Pass[]>([]);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    try {
      const query = new URLSearchParams({ unit });
      if (societyId) query.set('society_id', societyId);
      const res = await fetch(`/api/gate/delivery/mine?${query.toString()}`);
      const json = await res.json();
      setPasses(Array.isArray(json?.passes) ? json.passes : []);
    } catch {
      setNote('Delivery passes load nahi ho paye.');
    }
  }, [unit, societyId]);

  useEffect(() => {
    load();
  }, [load]);

  const resend = async (pass: Pass) => {
    setBusy(pass.id);
    try {
      const res = await fetch(`/api/gate/delivery/${pass.id}/resend-otp`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      });
      const json = await res.json();
      if (json?.otp) {
        navigator.clipboard?.writeText(json.otp).catch(() => undefined);
        setNote(`Naya OTP ${json.otp} ban gaya (copy ho gaya). Purana code band.`);
      } else {
        setNote(json?.note || 'Naya OTP nahi ban paya.');
      }
      await load();
    } catch {
      setNote('Naya OTP nahi ban paya.');
    } finally {
      setBusy('');
    }
  };

  const delivered = async (pass: Pass) => {
    setBusy(pass.id);
    try {
      await fetch(`/api/gate/delivery/${pass.id}/delivered`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
      setNote('Parcel mil gaya, pass band.');
      await load();
    } finally {
      setBusy('');
    }
  };

  const copy = (code: string) => {
    navigator.clipboard?.writeText(code).catch(() => undefined);
    setNote(`OTP ${code} copy ho gaya.`);
  };

  if (passes.length === 0 && !note) {
    return (
      <div className="rounded-3xl border border-dashed border-slate-200 bg-slate-50/60 p-5">
        <div className="flex items-center gap-2 text-xs font-semibold text-violet-700">
          <ShieldCheck className="h-4 w-4" /> Delivery gate
        </div>
        <p className="mt-1 text-xs text-slate-500">
          Abhi koi delivery nahi. Pre-approve karte hi gate par guard ko aapka flat, order aur OTP dikhega.
        </p>
      </div>
    );
  }

  return (
    <div className="space-y-3 rounded-3xl border border-violet-100 bg-violet-50/40 p-5">
      <div className="flex items-center justify-between">
        <h4 className="flex items-center gap-2 text-sm font-bold text-slate-800">
          <ShieldCheck className="h-4 w-4 text-violet-600" />
          Delivery gate passes
        </h4>
        <button type="button" onClick={load} className="flex items-center gap-1 text-[11px] text-slate-500">
          <RefreshCw className="h-3 w-3" /> Refresh
        </button>
      </div>

      <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
        {passes.map((pass) => {
          const status = STATUS[pass.status] || { label: pass.status, className: 'bg-slate-100 text-slate-700 border-slate-200' };
          return (
            <div key={pass.id} className="space-y-2 rounded-2xl border border-slate-200 bg-white p-4">
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0">
                  <p className="truncate text-sm font-bold text-slate-900">
                    {pass.carrier} · {pass.order_ref || 'order'}
                  </p>
                  <p className="truncate text-[11px] text-slate-500">{pass.item_desc || 'Parcel'}</p>
                </div>
                <span className={`shrink-0 rounded-full border px-2 py-0.5 text-[10px] font-medium ${status.className}`}>{status.label}</span>
              </div>

              {pass.status === 'AWAITING_OTP' && pass.otp && (
                <div className="rounded-xl border border-violet-200 bg-violet-50 p-3 text-center">
                  <p className="text-[9px] font-bold uppercase tracking-[0.2em] text-violet-600">Gate OTP</p>
                  <p className="font-mono text-2xl font-extrabold tracking-[0.35em] text-slate-900">{pass.otp}</p>
                  <button
                    type="button"
                    onClick={() => copy(pass.otp)}
                    className="mt-1 inline-flex items-center gap-1 text-[10px] text-violet-700"
                  >
                    <Copy className="h-3 w-3" /> Copy code
                  </button>
                  <p className="mt-1 text-[10px] text-slate-500">Yahi code delivery boy ko batayein.</p>
                </div>
              )}

              {pass.status === 'AWAITING_OTP' && (
                <div className="flex items-center justify-between text-[11px] text-slate-500">
                  <span>{pass.attempts_left} koshish baaki</span>
                  <button type="button" onClick={() => resend(pass)} disabled={busy === pass.id} className="text-violet-700 disabled:opacity-60">
                    Naya OTP
                  </button>
                </div>
              )}

              {pass.status === 'ADMITTED' && (
                <div className="flex items-center justify-between gap-2 text-[11px] text-emerald-700">
                  <span className="flex items-center gap-1">
                    <CheckCircle2 className="h-3.5 w-3.5" />
                    Gate se andar{pass.admitted_at ? ` · ${new Date(pass.admitted_at).toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit' })}` : ''}
                  </span>
                  <button type="button" onClick={() => delivered(pass)} disabled={busy === pass.id} className="rounded-lg border border-emerald-200 px-2 py-1 disabled:opacity-60">
                    Mil gaya
                  </button>
                </div>
              )}

              {pass.status === 'REJECTED' && (
                <p className="text-[11px] text-rose-700">Guard ne entry nahi di: {pass.rejection_reason || 'reason not noted'}</p>
              )}

              {pass.status === 'EXPIRED' && (
                <div className="flex items-center justify-between text-[11px] text-rose-700">
                  <span>OTP expire ho gaya.</span>
                  <button type="button" onClick={() => resend(pass)} disabled={busy === pass.id} className="text-rose-700 disabled:opacity-60">
                    Naya OTP
                  </button>
                </div>
              )}

              <p className="flex items-center gap-1 text-[10px] text-slate-400">
                <Package className="h-3 w-3" /> {pass.permission} · {pass.agent_name || 'delivery boy'}
              </p>
            </div>
          );
        })}
      </div>

      {note && <p className="text-[11px] text-slate-600">{note}</p>}
    </div>
  );
}
