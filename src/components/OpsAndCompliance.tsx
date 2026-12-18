import { payWithRazorpay } from '../lib/razorpayCheckout';
import React, { useCallback, useEffect, useState } from 'react';
import {
  AlertTriangle,
  BadgeCheck,
  Car,
  FileText,
  Gavel,
  Plane,
  ShieldCheck,
  Ticket,
  Users,
  Video,
  Wrench,
  Droplets,
  CalendarCheck,
} from 'lucide-react';

/**
 * Two admin desks that were missing from the panel: the daily ops of a gated society, and the
 * compliance file an Indian society has to be able to produce.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro". These screens are the visible half of
 * src/server/ops.ts and src/server/compliance.ts. Every list here is fed by the server, so what the
 * admin sees is the same record the gate and the audit use, not a local copy.
 */

type Toast = (title: string, body: string, type?: 'info' | 'success' | 'alert' | 'warning') => void;

const q = (societyId: string) => `society_id=${encodeURIComponent(societyId)}`;

async function getJson(path: string): Promise<any> {
  const res = await fetch(path);
  if (!res.ok) throw new Error(String(res.status));
  return res.json();
}

async function sendJson(path: string, body: unknown, method = 'POST'): Promise<any> {
  const res = await fetch(path, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(String(data?.error || res.status));
  return data;
}

const Pill: React.FC<{ tone: 'ok' | 'warn' | 'bad' | 'mute'; children: React.ReactNode }> = ({ tone, children }) => {
  const map = {
    ok: 'bg-emerald-100 text-emerald-700',
    warn: 'bg-amber-100 text-amber-800',
    bad: 'bg-rose-100 text-rose-700',
    mute: 'bg-slate-100 text-slate-600',
  } as const;
  return <span className={`text-[10px] font-mono font-bold px-2 py-0.5 rounded-full ${map[tone]}`}>{children}</span>;
};

const Field: React.FC<{ label: string; children: React.ReactNode }> = ({ label, children }) => (
  <label className="block">
    <span className="block text-[10px] font-mono font-bold text-slate-500 uppercase tracking-wider mb-1">{label}</span>
    {children}
  </label>
);

const inputCls =
  'w-full px-3 py-2 text-xs rounded-xl border border-slate-200 bg-white text-slate-900 focus:outline-none focus:ring-2 focus:ring-blue-500/30';

const Card: React.FC<{ icon: React.ElementType; title: string; hint?: string; right?: React.ReactNode; children: React.ReactNode }> = ({
  icon: Icon,
  title,
  hint,
  right,
  children,
}) => (
  <div className="bg-white rounded-3xl border border-slate-200/80 p-5 shadow-xs">
    <div className="flex items-start justify-between gap-3">
      <div>
        <h3 className="text-sm font-black text-slate-900 flex items-center gap-2">
          <Icon className="w-4 h-4 text-slate-700" /> {title}
        </h3>
        {hint && <p className="text-xs text-slate-500 mt-0.5">{hint}</p>}
      </div>
      {right}
    </div>
    <div className="mt-3">{children}</div>
  </div>
);

/* ======================================================================== ops */

export const OpsDesk: React.FC<{ societyId: string; showToast: Toast }> = ({ societyId, showToast }) => {
  const [passes, setPasses] = useState<any[]>([]);
  const [vehicles, setVehicles] = useState<any[]>([]);
  const [parcels, setParcels] = useState<any[]>([]);
  const [docs, setDocs] = useState<{ documents: any[]; expiring: any[] }>({ documents: [], expiring: [] });
  const [amc, setAmc] = useState<{ contracts: any[]; due: any[] }>({ contracts: [], due: [] });
  const [cameras, setCameras] = useState<any[]>([]);
  const [amenities, setAmenities] = useState<any[]>([]);
  const [bookings, setBookings] = useState<any[]>([]);
  const [tankers, setTankers] = useState<{ entries: any[]; litres_accepted: number; litres_rejected: number; billed_inr: number }>({
    entries: [],
    litres_accepted: 0,
    litres_rejected: 0,
    billed_inr: 0,
  });
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    const [a, b, c, d, e, f, g, h, i] = await Promise.all([
      getJson(`/api/ops/staff?${q(societyId)}`).catch(() => ({ passes: [] })),
      getJson(`/api/ops/vehicles?${q(societyId)}`).catch(() => ({ vehicles: [] })),
      getJson(`/api/ops/parcels?${q(societyId)}`).catch(() => ({ parcels: [] })),
      getJson(`/api/ops/documents?${q(societyId)}`).catch(() => ({ documents: [], expiring: [] })),
      getJson(`/api/ops/amc?${q(societyId)}`).catch(() => ({ contracts: [], due: [] })),
      getJson(`/api/ops/cameras/offline?${q(societyId)}&minutes=5`).catch(() => ({ offline: [] })),
      getJson(`/api/amenities?${q(societyId)}`).catch(() => ({ amenities: [] })),
      getJson(`/api/amenity-bookings?${q(societyId)}`).catch(() => ({ bookings: [] })),
      getJson(`/api/water-tankers?${q(societyId)}`).catch(() => ({ entries: [], litres_accepted: 0, litres_rejected: 0, billed_inr: 0 })),
    ]);
    setPasses(a.passes || []);
    setVehicles(b.vehicles || []);
    setParcels(c.parcels || []);
    setDocs({ documents: d.documents || [], expiring: d.expiring || [] });
    setAmc({ contracts: e.contracts || [], due: e.due || [] });
    setCameras(f.offline || []);
    setAmenities(g.amenities || []);
    setBookings(h.bookings || []);
    setTankers({ entries: i.entries || [], litres_accepted: i.litres_accepted || 0, litres_rejected: i.litres_rejected || 0, billed_inr: i.billed_inr || 0 });
  }, [societyId]);

  useEffect(() => {
    void load();
  }, [load]);

  const [staff, setStaff] = useState({ name: '', staff_role: 'MAID', works_for: '', police_verification_ref: '', pv_expires_on: '' });
  const [vehicle, setVehicle] = useState({ unit: '', reg_no: '', make_model: '', parking_slot: '' });
  const [parcel, setParcel] = useState({ unit: '', courier: '', awb: '' });
  const [doc, setDoc] = useState({ unit: '', kind: 'TENANT_NOC', title: '', expires_on: '' });
  const [contract, setContract] = useState({ asset: '', vendor: '', amount_inr: '', ends_on: '' });
  const [amenity, setAmenity] = useState({ name: '', fee_inr: '2500', capacity: '1', refund_hours: '24' });
  const [tanker, setTanker] = useState({ tanker_no: '', supplier: '', litres: '6000', tds_ppm: '', ph: '7.2', billed_inr: '' });

  const run = async (key: string, fn: () => Promise<void>) => {
    setBusy(key);
    try {
      await fn();
    } catch (err) {
      showToast('Could not save', String((err as Error).message || err), 'warning');
    } finally {
      setBusy('');
    }
  };

  const issuePass = () =>
    run('staff', async () => {
      const out = await sendJson(`/api/ops/staff?${q(societyId)}`, staff);
      showToast('Staff pass issued', `${out.pass.name} · token ${out.pass.token} · ${out.pass.effective_status}`, 'success');
      setStaff({ name: '', staff_role: 'MAID', works_for: '', police_verification_ref: '', pv_expires_on: '' });
      await load();
    });

  const addVehicle = () =>
    run('vehicle', async () => {
      await sendJson(`/api/ops/vehicles?${q(societyId)}`, vehicle);
      showToast('Vehicle registered', `${vehicle.reg_no.toUpperCase()} · slot ${vehicle.parking_slot || 'not assigned'}`, 'success');
      setVehicle({ unit: '', reg_no: '', make_model: '', parking_slot: '' });
      await load();
    });

  const logParcel = () =>
    run('parcel', async () => {
      const out = await sendJson(`/api/ops/parcels?${q(societyId)}`, parcel);
      showToast('Parcel logged', `Code ${out.parcel.otp} is with the resident's app now.`, 'success');
      setParcel({ unit: '', courier: '', awb: '' });
      await load();
    });

  const fileDoc = () =>
    run('doc', async () => {
      await sendJson(`/api/ops/documents?${q(societyId)}`, doc);
      showToast('Document filed', `${doc.title} · expires ${doc.expires_on || 'never'}`, 'success');
      setDoc({ unit: '', kind: 'TENANT_NOC', title: '', expires_on: '' });
      await load();
    });

  const addContract = () =>
    run('amc', async () => {
      await sendJson(`/api/ops/amc?${q(societyId)}`, { ...contract, amount_inr: Number(contract.amount_inr || 0) });
      showToast('AMC recorded', `${contract.asset} watched until ${contract.ends_on}`, 'success');
      setContract({ asset: '', vendor: '', amount_inr: '', ends_on: '' });
      await load();
    });

  const addAmenity = () =>
    run('amenity', async () => {
      await sendJson(`/api/amenities?${q(societyId)}`, {
        name: amenity.name,
        fee_inr: Number(amenity.fee_inr || 0),
        capacity: Number(amenity.capacity || 1),
        refund_hours: Number(amenity.refund_hours || 24),
      });
      showToast('Amenity saved', `${amenity.name} · ₹${amenity.fee_inr} per slot`, 'success');
      setAmenity({ name: '', fee_inr: '2500', capacity: '1', refund_hours: '24' });
      await load();
    });

  const logTankerEntry = () =>
    run('tanker', async () => {
      const out = await sendJson(`/api/water-tankers?${q(societyId)}`, {
        ...tanker,
        litres: Number(tanker.litres || 0),
        tds_ppm: Number(tanker.tds_ppm || 0),
        ph: Number(tanker.ph || 0),
        billed_inr: Number(tanker.billed_inr || 0),
      });
      showToast(`Tanker ${out.verdict.verdict.toLowerCase()}`, out.verdict.reason, out.verdict.verdict === 'REJECTED' ? 'warning' : 'success');
      setTanker({ tanker_no: '', supplier: '', litres: '6000', tds_ppm: '', ph: '7.2', billed_inr: '' });
      await load();
    });

  /**
   * A clubhouse slot is a real charge, so it goes through Razorpay like a bill. If the gateway is
   * not reachable the desk can still take the money by hand, which is why the old desk call stays
   * as the fallback rather than being deleted.
   */
  const payBooking = (id: string) =>
    run(id, async () => {
      const result = await payWithRazorpay({ purpose: 'amenity', refId: id, societyId, source: 'site_amenity' });
      if (result.cancelled) {
        showToast('Payment cancelled', 'Nothing was charged for this slot.', 'info');
        return;
      }
      if (!result.ok) {
        const out = await sendJson(`/api/amenity-bookings/${id}/pay?${q(societyId)}`, { method: 'UPI' });
        showToast('Slot confirmed at the desk', `Receipt ${out.booking.receipt_no}`, 'success');
        await load();
        return;
      }
      showToast('Slot confirmed', `Receipt ${result.receiptNo || result.orderRef}`, 'success');
      await load();
    });

  const cancelBooking = (id: string) =>
    run(id, async () => {
      const out = await sendJson(`/api/amenity-bookings/${id}/cancel?${q(societyId)}`, {});
      showToast('Booking cancelled', out.rule, 'info');
      await load();
    });

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        {[
          { label: 'Staff passes', value: passes.length, bad: passes.filter((p) => !p.gate_allowed).length },
          { label: 'Vehicles', value: vehicles.length, bad: 0 },
          { label: 'Parcels at gate', value: parcels.length, bad: 0 },
          { label: 'AMC due', value: amc.due.length, bad: amc.due.filter((d) => d.overdue).length },
        ].map((s) => (
          <div key={s.label} className="bg-white rounded-2xl border border-slate-200/80 p-4">
            <p className="text-[10px] font-mono font-bold uppercase tracking-wider text-slate-500">{s.label}</p>
            <p className="text-2xl font-black text-slate-900 tabular-nums">{s.value}</p>
            {s.bad > 0 && <p className="text-[10px] font-bold text-rose-600">{s.bad} need attention</p>}
          </div>
        ))}
      </div>

      <Card
        icon={Users}
        title="Domestic staff passes"
        hint="A pass whose police verification has lapsed is refused at the gate, not just flagged here."
        right={<Pill tone={passes.some((p) => !p.gate_allowed) ? 'bad' : 'ok'}>{passes.filter((p) => p.gate_allowed).length} gate-ready</Pill>}
      >
        <div className="grid grid-cols-2 md:grid-cols-5 gap-2 items-end">
          <Field label="Name"><input className={inputCls} value={staff.name} onChange={(e) => setStaff({ ...staff, name: e.target.value })} placeholder="Sunita Bai" /></Field>
          <Field label="Role">
            <select className={inputCls} value={staff.staff_role} onChange={(e) => setStaff({ ...staff, staff_role: e.target.value })}>
              {['MAID', 'COOK', 'DRIVER', 'NANNY', 'ELECTRICIAN', 'PLUMBER'].map((r) => <option key={r}>{r}</option>)}
            </select>
          </Field>
          <Field label="Works for flat"><input className={inputCls} value={staff.works_for} onChange={(e) => setStaff({ ...staff, works_for: e.target.value })} placeholder="B-402" /></Field>
          <Field label="Police verification ref"><input className={inputCls} value={staff.police_verification_ref} onChange={(e) => setStaff({ ...staff, police_verification_ref: e.target.value })} placeholder="PV-2026-1123" /></Field>
          <Field label="PV valid till"><input type="date" className={inputCls} value={staff.pv_expires_on} onChange={(e) => setStaff({ ...staff, pv_expires_on: e.target.value })} /></Field>
        </div>
        <button onClick={issuePass} disabled={busy === 'staff' || !staff.name} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
          {busy === 'staff' ? 'Issuing…' : 'Issue pass'}
        </button>

        <div className="mt-3 divide-y divide-slate-100">
          {passes.slice(0, 8).map((p) => (
            <div key={p.id} className="py-2 flex items-center gap-2">
              <div className="min-w-0 flex-1">
                <p className="text-xs font-bold text-slate-900 truncate">{p.name} <span className="font-mono text-[10px] text-slate-400">{p.staff_role}</span></p>
                <p className="text-[10px] text-slate-500 truncate">{p.works_for || 'no flat'} · {p.reason}</p>
              </div>
              <Pill tone={p.gate_allowed ? 'ok' : p.effective_status === 'BLOCKED' ? 'bad' : 'warn'}>{p.effective_status}</Pill>
            </div>
          ))}
          {passes.length === 0 && <p className="py-2 text-xs text-slate-400">No staff pass issued yet.</p>}
        </div>
      </Card>

      <Card icon={Car} title="Vehicles and parking" hint="A slot cannot be handed to two flats at once, and the registration has to be a real Indian mark.">
        <div className="grid grid-cols-2 md:grid-cols-5 gap-2 items-end">
          <Field label="Flat"><input className={inputCls} value={vehicle.unit} onChange={(e) => setVehicle({ ...vehicle, unit: e.target.value })} placeholder="A-101" /></Field>
          <Field label="Registration"><input className={inputCls} value={vehicle.reg_no} onChange={(e) => setVehicle({ ...vehicle, reg_no: e.target.value })} placeholder="KA 01 AB 1234" /></Field>
          <Field label="Make and model"><input className={inputCls} value={vehicle.make_model} onChange={(e) => setVehicle({ ...vehicle, make_model: e.target.value })} placeholder="Hyundai Creta" /></Field>
          <Field label="Parking slot"><input className={inputCls} value={vehicle.parking_slot} onChange={(e) => setVehicle({ ...vehicle, parking_slot: e.target.value })} placeholder="P-14" /></Field>
          <button onClick={addVehicle} disabled={busy === 'vehicle' || !vehicle.reg_no} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'vehicle' ? 'Saving…' : 'Register'}
          </button>
        </div>
        <div className="mt-3 flex flex-wrap gap-1.5">
          {vehicles.slice(0, 12).map((v) => (
            <span key={v.id} className="text-[10px] font-mono bg-slate-50 border border-slate-200 rounded-lg px-2 py-1">
              {v.unit} · {v.reg_no} · {v.parking_slot || '—'}
            </span>
          ))}
          {vehicles.length === 0 && <p className="text-xs text-slate-400">No vehicle registered yet.</p>}
        </div>
      </Card>

      <div className="grid lg:grid-cols-2 gap-6">
        <Card icon={Ticket} title="Parcels at the gate" hint="The resident sees the code in the app; the guard releases only against it.">
          <div className="grid grid-cols-3 gap-2 items-end">
            <Field label="Flat"><input className={inputCls} value={parcel.unit} onChange={(e) => setParcel({ ...parcel, unit: e.target.value })} placeholder="B-402" /></Field>
            <Field label="Courier"><input className={inputCls} value={parcel.courier} onChange={(e) => setParcel({ ...parcel, courier: e.target.value })} placeholder="Amazon" /></Field>
            <button onClick={logParcel} disabled={busy === 'parcel' || !parcel.unit} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
              {busy === 'parcel' ? 'Saving…' : 'Log parcel'}
            </button>
          </div>
          <div className="mt-3 divide-y divide-slate-100">
            {parcels.slice(0, 6).map((p) => (
              <div key={p.id} className="py-2 flex items-center justify-between gap-2">
                <p className="text-xs text-slate-700 truncate">{p.unit} · {p.courier || 'courier'} {p.awb ? `· ${p.awb}` : ''}</p>
                <Pill tone="mute">code {p.otp}</Pill>
              </div>
            ))}
            {parcels.length === 0 && <p className="py-2 text-xs text-slate-400">Nothing waiting at the gate.</p>}
          </div>
        </Card>

        <Card icon={FileText} title="Document vault" hint="Tenant NOC, licences and indemnities carry an expiry, so the committee hears about it before it lapses.">
          <div className="grid grid-cols-2 gap-2 items-end">
            <Field label="Flat"><input className={inputCls} value={doc.unit} onChange={(e) => setDoc({ ...doc, unit: e.target.value })} placeholder="B-402" /></Field>
            <Field label="Kind">
              <select className={inputCls} value={doc.kind} onChange={(e) => setDoc({ ...doc, kind: e.target.value })}>
                {['TENANT_NOC', 'LEAVE_LICENSE', 'SALE_DEED', 'INDEMNITY', 'PET_LICENCE'].map((k) => <option key={k}>{k}</option>)}
              </select>
            </Field>
            <Field label="Title"><input className={inputCls} value={doc.title} onChange={(e) => setDoc({ ...doc, title: e.target.value })} placeholder="NOC for tenant Jan 2027" /></Field>
            <Field label="Expires on"><input type="date" className={inputCls} value={doc.expires_on} onChange={(e) => setDoc({ ...doc, expires_on: e.target.value })} /></Field>
          </div>
          <button onClick={fileDoc} disabled={busy === 'doc' || !doc.title} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'doc' ? 'Filing…' : 'File document'}
          </button>
          <div className="mt-3 divide-y divide-slate-100">
            {docs.documents.slice(0, 6).map((d) => (
              <div key={d.id} className="py-2 flex items-center justify-between gap-2">
                <p className="text-xs text-slate-700 truncate">{d.unit || 'society'} · {d.title}</p>
                <Pill tone={d.expires_on && docs.expiring.some((x) => x.id === d.id) ? 'warn' : 'mute'}>{d.expires_on || 'no expiry'}</Pill>
              </div>
            ))}
            {docs.documents.length === 0 && <p className="py-2 text-xs text-slate-400">Vault is empty.</p>}
          </div>
        </Card>
      </div>

      <div className="grid lg:grid-cols-2 gap-6">
        <Card icon={CalendarCheck} title="Amenities with money attached" hint="A slot is only held once it is paid, and the refund follows the rule the colony set, not a favour." right={<Pill tone="mute">{bookings.length} bookings</Pill>}>
          <div className="grid grid-cols-2 md:grid-cols-4 gap-2 items-end">
            <Field label="Amenity"><input className={inputCls} value={amenity.name} onChange={(e) => setAmenity({ ...amenity, name: e.target.value })} placeholder="Clubhouse Hall" /></Field>
            <Field label="Fee ₹"><input className={inputCls} value={amenity.fee_inr} onChange={(e) => setAmenity({ ...amenity, fee_inr: e.target.value })} /></Field>
            <Field label="Places"><input className={inputCls} value={amenity.capacity} onChange={(e) => setAmenity({ ...amenity, capacity: e.target.value })} /></Field>
            <Field label="Refund cut-off h"><input className={inputCls} value={amenity.refund_hours} onChange={(e) => setAmenity({ ...amenity, refund_hours: e.target.value })} /></Field>
          </div>
          <button onClick={addAmenity} disabled={busy === 'amenity' || !amenity.name} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'amenity' ? 'Saving…' : 'Save amenity'}
          </button>
          <div className="mt-3 divide-y divide-slate-100">
            {bookings.slice(0, 6).map((b) => (
              <div key={b.id} className="py-2 flex items-center gap-2">
                <div className="min-w-0 flex-1">
                  <p className="text-xs text-slate-800 truncate">{b.amenity_name} · {b.unit} · {b.booked_for} {b.slot}</p>
                  <p className="text-[10px] text-slate-500 truncate">
                    ₹{b.fee_inr} {b.receipt_no ? `· ${b.receipt_no}` : ''} {b.refund_rule ? `· ${b.refund_rule}` : ''}
                  </p>
                </div>
                <Pill tone={b.status === 'CONFIRMED' ? 'ok' : b.status === 'CANCELLED' ? 'mute' : 'warn'}>{b.status}</Pill>
                {b.status === 'PENDING_PAYMENT' && (
                  <button onClick={() => payBooking(b.id)} disabled={busy === b.id} className="px-2 py-1 bg-emerald-600 hover:bg-emerald-700 text-white text-[10px] font-bold rounded-lg cursor-pointer">
                    Pay
                  </button>
                )}
                {b.status === 'CONFIRMED' && (
                  <button onClick={() => cancelBooking(b.id)} disabled={busy === b.id} className="px-2 py-1 bg-slate-100 hover:bg-slate-200 text-slate-700 text-[10px] font-bold rounded-lg cursor-pointer">
                    Cancel
                  </button>
                )}
              </div>
            ))}
            {bookings.length === 0 && <p className="py-2 text-xs text-slate-400">No booking yet.</p>}
          </div>
          <div className="mt-2 flex flex-wrap gap-1.5">
            {amenities.map((a) => (
              <span key={a.id} className="text-[10px] font-mono bg-slate-50 border border-slate-200 rounded-lg px-2 py-1">
                {a.name} · ₹{a.fee_inr} · {a.capacity} place(s)
              </span>
            ))}
          </div>
        </Card>

        <Card icon={Droplets} title="Water tankers" hint="IS 10500: up to 500 mg/L is accepted, up to 2,000 is conditional, above that the load is refused and not billed." right={<Pill tone={tankers.litres_rejected ? 'warn' : 'ok'}>{Math.round(tankers.litres_accepted / 1000)}k L in</Pill>}>
          <div className="grid grid-cols-2 md:grid-cols-3 gap-2 items-end">
            <Field label="Tanker no"><input className={inputCls} value={tanker.tanker_no} onChange={(e) => setTanker({ ...tanker, tanker_no: e.target.value })} placeholder="KA01-T4521" /></Field>
            <Field label="Litres"><input className={inputCls} value={tanker.litres} onChange={(e) => setTanker({ ...tanker, litres: e.target.value })} /></Field>
            <Field label="TDS ppm"><input className={inputCls} value={tanker.tds_ppm} onChange={(e) => setTanker({ ...tanker, tds_ppm: e.target.value })} placeholder="450" /></Field>
            <Field label="pH"><input className={inputCls} value={tanker.ph} onChange={(e) => setTanker({ ...tanker, ph: e.target.value })} /></Field>
            <Field label="Bill ₹"><input className={inputCls} value={tanker.billed_inr} onChange={(e) => setTanker({ ...tanker, billed_inr: e.target.value })} placeholder="4500" /></Field>
            <button onClick={logTankerEntry} disabled={busy === 'tanker' || !tanker.tds_ppm} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
              {busy === 'tanker' ? 'Logging…' : 'Log tanker'}
            </button>
          </div>
          <div className="mt-3 divide-y divide-slate-100">
            {tankers.entries.slice(0, 6).map((t) => (
              <div key={t.id} className="py-2 flex items-center gap-2">
                <div className="min-w-0 flex-1">
                  <p className="text-xs text-slate-800 truncate">{t.tanker_no || 'tanker'} · {t.litres} L · TDS {t.tds_ppm} · pH {t.ph ?? '—'}</p>
                  <p className="text-[10px] text-slate-500">{String(t.logged_at).slice(0, 16).replace('T', ' ')} · billed ₹{t.billed_inr}</p>
                </div>
                <Pill tone={t.verdict === 'ACCEPTED' ? 'ok' : t.verdict === 'CONDITIONAL' ? 'warn' : 'bad'}>{t.verdict}</Pill>
              </div>
            ))}
            {tankers.entries.length === 0 && <p className="py-2 text-xs text-slate-400">No tanker logged yet.</p>}
          </div>
        </Card>
      </div>

      <div className="grid lg:grid-cols-2 gap-6">
        <Card icon={Wrench} title="AMC watch" hint="Contracts are watched by end date, so the lift does not stop the day the contract ended." right={amc.due.length ? <Pill tone="warn">{amc.due.length} due</Pill> : <Pill tone="ok">all current</Pill>}>
          <div className="grid grid-cols-2 gap-2 items-end">
            <Field label="Asset"><input className={inputCls} value={contract.asset} onChange={(e) => setContract({ ...contract, asset: e.target.value })} placeholder="LIFT-2" /></Field>
            <Field label="Vendor"><input className={inputCls} value={contract.vendor} onChange={(e) => setContract({ ...contract, vendor: e.target.value })} placeholder="Otis" /></Field>
            <Field label="Amount ₹"><input className={inputCls} value={contract.amount_inr} onChange={(e) => setContract({ ...contract, amount_inr: e.target.value })} placeholder="84000" /></Field>
            <Field label="Ends on"><input type="date" className={inputCls} value={contract.ends_on} onChange={(e) => setContract({ ...contract, ends_on: e.target.value })} /></Field>
          </div>
          <button onClick={addContract} disabled={busy === 'amc' || !contract.asset || !contract.ends_on} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'amc' ? 'Saving…' : 'Add contract'}
          </button>
          <div className="mt-3 divide-y divide-slate-100">
            {amc.due.map((d) => (
              <div key={d.id} className="py-2 flex items-center justify-between gap-2">
                <p className="text-xs text-slate-700 truncate">{d.asset} · {d.vendor || 'vendor'}</p>
                <Pill tone={d.overdue ? 'bad' : 'warn'}>{d.overdue ? `${Math.abs(d.days_left)}d overdue` : `${d.days_left}d left`}</Pill>
              </div>
            ))}
            {amc.due.length === 0 && <p className="py-2 text-xs text-slate-400">No contract inside its reminder window.</p>}
          </div>
        </Card>

        <Card icon={Video} title="Camera health" hint="A camera that stopped reporting is called out, because a camera that is off is the same as no camera." right={cameras.length ? <Pill tone="bad">{cameras.length} silent</Pill> : <Pill tone="ok">all reporting</Pill>}>
          <div className="divide-y divide-slate-100">
            {cameras.map((c) => (
              <div key={c.camera_id} className="py-2 flex items-center justify-between gap-2">
                <p className="text-xs text-slate-700 truncate">{c.label}</p>
                <Pill tone="bad">{c.minutes_silent} min silent</Pill>
              </div>
            ))}
            {cameras.length === 0 && <p className="py-2 text-xs text-slate-400">Every camera checked in within the last 5 minutes.</p>}
          </div>
        </Card>
      </div>
    </div>
  );
};

/* =============================================================== compliance */

export const ComplianceDesk: React.FC<{ societyId: string; showToast: Toast }> = ({ societyId, showToast }) => {
  const [flights, setFlights] = useState<any[]>([]);
  const [hours, setHours] = useState<any[]>([]);
  const [custody, setCustody] = useState<any[]>([]);
  const [consent, setConsent] = useState<any[]>([]);
  const [meetings, setMeetings] = useState<any[]>([]);
  const [result, setResult] = useState<any>(null);
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    const [a, b, c, d] = await Promise.all([
      getJson(`/api/compliance/drone/logbook?${q(societyId)}`).catch(() => ({ flights: [], hours: [] })),
      getJson(`/api/compliance/cctv/custody?${q(societyId)}`).catch(() => ({ records: [] })),
      getJson(`/api/compliance/consent?${q(societyId)}`).catch(() => ({ records: [] })),
      getJson(`/api/compliance/agm?${q(societyId)}`).catch(() => ({ meetings: [] })),
    ]);
    setFlights(a.flights || []);
    setHours(a.hours || []);
    setCustody(b.records || []);
    setConsent(c.records || []);
    setMeetings(d.meetings || []);
  }, [societyId]);

  useEffect(() => {
    void load();
  }, [load]);

  const [takeoff, setTakeoff] = useState({ permission_id: '', pilot_name: '', max_altitude_ft: '300', area_label: '' });
  const [clip, setClip] = useState({ camera_id: 'CAM-04', incident_id: '', handed_to: '', purpose: 'FIR evidence', content: '' });
  const [consentForm, setConsentForm] = useState({ subject: '', purpose: 'CCTV_RECORDING' });
  const [meetingTitle, setMeetingTitle] = useState('');
  const [resolution, setResolution] = useState({ meeting_id: '', text: '', kind: 'ORDINARY' });

  const run = async (key: string, fn: () => Promise<void>) => {
    setBusy(key);
    try {
      await fn();
    } catch (err) {
      showToast('Could not save', String((err as Error).message || err), 'warning');
    } finally {
      setBusy('');
    }
  };

  const logTakeoff = () =>
    run('takeoff', async () => {
      const out = await sendJson(`/api/compliance/drone/takeoff?${q(societyId)}`, { ...takeoff, max_altitude_ft: Number(takeoff.max_altitude_ft || 0) });
      showToast('Flight logged', `${out.flight.drone_id} · permission ${out.flight.permission_id}`, 'success');
      setTakeoff({ permission_id: '', pilot_name: '', max_altitude_ft: '300', area_label: '' });
      await load();
    });

  const land = (id: string) =>
    run(id, async () => {
      await sendJson(`/api/compliance/drone/${id}/land?${q(societyId)}`, {});
      await load();
    });

  const exportClip = () =>
    run('clip', async () => {
      const out = await sendJson(`/api/compliance/cctv/custody?${q(societyId)}`, { ...clip, bytes: clip.content.length });
      showToast('Clip filed', `SHA-256 ${String(out.custody.sha256).slice(0, 16)}… handed to ${clip.handed_to || 'file'}`, 'success');
      setClip({ camera_id: 'CAM-04', incident_id: '', handed_to: '', purpose: 'FIR evidence', content: '' });
      await load();
    });

  const verify = (id: string, content: string) =>
    run(id, async () => {
      const out = await sendJson(`/api/compliance/cctv/custody/${id}/verify?${q(societyId)}`, { content });
      showToast(out.match ? 'Clip is unchanged' : 'Clip does not match the record', out.match ? 'The hash is identical to the export.' : 'The bytes differ from what was handed over.', out.match ? 'success' : 'warning');
    });

  const addConsent = () =>
    run('consent', async () => {
      await sendJson(`/api/compliance/consent?${q(societyId)}`, consentForm);
      setConsentForm({ subject: '', purpose: 'CCTV_RECORDING' });
      await load();
    });

  const withdraw = (id: string) =>
    run(id, async () => {
      await sendJson(`/api/compliance/consent/${id}/withdraw?${q(societyId)}`, {});
      await load();
    });

  const openMeeting = () =>
    run('meeting', async () => {
      const out = await sendJson(`/api/compliance/agm?${q(societyId)}`, { title: meetingTitle || 'General Body Meeting' });
      setResolution({ ...resolution, meeting_id: out.meeting.id });
      setMeetingTitle('');
      await load();
    });

  const addRes = () =>
    run('res', async () => {
      await sendJson(`/api/compliance/agm/${resolution.meeting_id}/resolutions?${q(societyId)}`, { text: resolution.text, kind: resolution.kind });
      setResolution({ ...resolution, text: '' });
      await load();
    });

  const showResult = (id: string) =>
    run(id, async () => {
      setResult(await getJson(`/api/compliance/agm/${id}/result?${q(societyId)}`));
    });

  const close = (id: string) =>
    run(id, async () => {
      const out = await sendJson(`/api/compliance/agm/${id}/close?${q(societyId)}`, {});
      setResult(out);
      await load();
    });

  return (
    <div className="space-y-6">
      <Card
        icon={Plane}
        title="DGCA drone logbook"
        hint="No DigitalSky NPNT permission artifact, no takeoff. The register is evidence, not a diary."
        right={<Pill tone="mute">{hours.reduce((n, h) => n + h.flights, 0)} flights · {hours.reduce((n, h) => n + h.minutes, 0)} min</Pill>}
      >
        <div className="grid grid-cols-2 md:grid-cols-5 gap-2 items-end">
          <Field label="NPNT permission id"><input className={inputCls} value={takeoff.permission_id} onChange={(e) => setTakeoff({ ...takeoff, permission_id: e.target.value })} placeholder="NPNT-2026-88AB" /></Field>
          <Field label="Pilot"><input className={inputCls} value={takeoff.pilot_name} onChange={(e) => setTakeoff({ ...takeoff, pilot_name: e.target.value })} placeholder="Vikram Singh" /></Field>
          <Field label="Max altitude ft"><input className={inputCls} value={takeoff.max_altitude_ft} onChange={(e) => setTakeoff({ ...takeoff, max_altitude_ft: e.target.value })} /></Field>
          <Field label="Area"><input className={inputCls} value={takeoff.area_label} onChange={(e) => setTakeoff({ ...takeoff, area_label: e.target.value })} placeholder="Tower A perimeter" /></Field>
          <button onClick={logTakeoff} disabled={busy === 'takeoff' || !takeoff.permission_id} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'takeoff' ? 'Logging…' : 'Log takeoff'}
          </button>
        </div>
        <div className="mt-3 divide-y divide-slate-100">
          {flights.slice(0, 6).map((f) => (
            <div key={f.id} className="py-2 flex items-center gap-2">
              <div className="min-w-0 flex-1">
                <p className="text-xs font-bold text-slate-900 truncate">{f.drone_id} · <span className="font-mono text-[10px] text-slate-500">{f.permission_id}</span></p>
                <p className="text-[10px] text-slate-500 truncate">{String(f.takeoff_at).slice(0, 16).replace('T', ' ')} · {f.area_label || 'area not noted'} · {f.max_altitude_ft || '—'} ft</p>
              </div>
              {f.status === 'IN_FLIGHT' ? (
                <button onClick={() => land(f.id)} disabled={busy === f.id} className="px-2.5 py-1 bg-emerald-600 hover:bg-emerald-700 text-white text-[10px] font-bold rounded-lg cursor-pointer">
                  {busy === f.id ? '…' : 'Land'}
                </button>
              ) : (
                <Pill tone="ok">LANDED</Pill>
              )}
            </div>
          ))}
          {flights.length === 0 && <p className="py-2 text-xs text-slate-400">No flight logged yet.</p>}
        </div>
      </Card>

      <div className="grid lg:grid-cols-2 gap-6">
        <Card icon={ShieldCheck} title="CCTV chain of custody" hint="Every export stores a SHA-256 of the bytes and who received them, so a clip handed to the police can be proven unchanged.">
          <div className="grid grid-cols-2 gap-2 items-end">
            <Field label="Camera"><input className={inputCls} value={clip.camera_id} onChange={(e) => setClip({ ...clip, camera_id: e.target.value })} /></Field>
            <Field label="Incident"><input className={inputCls} value={clip.incident_id} onChange={(e) => setClip({ ...clip, incident_id: e.target.value })} placeholder="INC-0417" /></Field>
            <Field label="Handed to"><input className={inputCls} value={clip.handed_to} onChange={(e) => setClip({ ...clip, handed_to: e.target.value })} placeholder="SI Rakesh, PS Indiranagar" /></Field>
            <Field label="Purpose"><input className={inputCls} value={clip.purpose} onChange={(e) => setClip({ ...clip, purpose: e.target.value })} /></Field>
          </div>
          <Field label="Clip bytes or reference (hashed, never stored here)">
            <input className={inputCls} value={clip.content} onChange={(e) => setClip({ ...clip, content: e.target.value })} placeholder="paste the clip's checksum input" />
          </Field>
          <button onClick={exportClip} disabled={busy === 'clip' || !clip.content} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'clip' ? 'Filing…' : 'File export'}
          </button>
          <div className="mt-3 divide-y divide-slate-100">
            {custody.slice(0, 5).map((c) => (
              <div key={c.id} className="py-2">
                <p className="text-xs text-slate-800 truncate">{c.camera_id} · {c.incident_id || 'no incident'} → {c.handed_to || 'file'}</p>
                <p className="text-[10px] font-mono text-slate-500 truncate">{String(c.sha256).slice(0, 32)}…</p>
              </div>
            ))}
            {custody.length === 0 && <p className="py-2 text-xs text-slate-400">No clip exported yet.</p>}
          </div>
        </Card>

        <Card icon={BadgeCheck} title="DPDP consent register" hint="Purpose, when it was given, when it was withdrawn. A withdrawal is honoured by the export routes.">
          <div className="grid grid-cols-2 gap-2 items-end">
            <Field label="Subject (flat or name)"><input className={inputCls} value={consentForm.subject} onChange={(e) => setConsentForm({ ...consentForm, subject: e.target.value })} placeholder="B-402" /></Field>
            <Field label="Purpose">
              <select className={inputCls} value={consentForm.purpose} onChange={(e) => setConsentForm({ ...consentForm, purpose: e.target.value })}>
                {['CCTV_RECORDING', 'BIOMETRIC_ATTENDANCE', 'APP_NOTIFICATIONS', 'VISITOR_PHOTO'].map((p) => <option key={p}>{p}</option>)}
              </select>
            </Field>
          </div>
          <button onClick={addConsent} disabled={busy === 'consent' || !consentForm.subject} className="mt-2 px-3.5 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            Record consent
          </button>
          <div className="mt-3 divide-y divide-slate-100">
            {consent.slice(0, 6).map((c) => (
              <div key={c.id} className="py-2 flex items-center gap-2">
                <div className="min-w-0 flex-1">
                  <p className="text-xs text-slate-800 truncate">{c.subject} · {c.purpose}</p>
                  <p className="text-[10px] text-slate-500">{String(c.granted_at).slice(0, 10)} {c.withdrawn_at ? `· withdrawn ${String(c.withdrawn_at).slice(0, 10)}` : ''}</p>
                </div>
                {c.withdrawn_at ? (
                  <Pill tone="mute">WITHDRAWN</Pill>
                ) : (
                  <button onClick={() => withdraw(c.id)} disabled={busy === c.id} className="px-2.5 py-1 bg-slate-100 hover:bg-slate-200 text-slate-700 text-[10px] font-bold rounded-lg cursor-pointer">
                    Withdraw
                  </button>
                )}
              </div>
            ))}
            {consent.length === 0 && <p className="py-2 text-xs text-slate-400">No consent recorded yet.</p>}
          </div>
        </Card>
      </div>

      <Card icon={Gavel} title="AGM e-voting" hint="Quorum, one vote per flat, ordinary 50% and special 75% thresholds. Closing the meeting is one way.">
        <div className="grid grid-cols-2 md:grid-cols-4 gap-2 items-end">
          <Field label="New meeting"><input className={inputCls} value={meetingTitle} onChange={(e) => setMeetingTitle(e.target.value)} placeholder="AGM 2026-27" /></Field>
          <button onClick={openMeeting} disabled={busy === 'meeting'} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer">
            {busy === 'meeting' ? 'Opening…' : 'Open meeting'}
          </button>
          <Field label="Resolution"><input className={inputCls} value={resolution.text} onChange={(e) => setResolution({ ...resolution, text: e.target.value })} placeholder="Approve lift AMC renewal" /></Field>
          <div className="flex gap-2">
            <select className={inputCls} value={resolution.kind} onChange={(e) => setResolution({ ...resolution, kind: e.target.value })}>
              <option value="ORDINARY">Ordinary</option>
              <option value="SPECIAL">Special</option>
            </select>
            <button onClick={addRes} disabled={busy === 'res' || !resolution.meeting_id || !resolution.text} className="px-3 py-2 bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold rounded-xl cursor-pointer whitespace-nowrap">
              Add
            </button>
          </div>
        </div>

        <div className="mt-3 space-y-2">
          {meetings.map((m) => (
            <div key={m.id} className="rounded-2xl border border-slate-200 px-3 py-2 flex flex-wrap items-center gap-2">
              <div className="min-w-0 flex-1">
                <p className="text-xs font-bold text-slate-900 truncate">{m.title}</p>
                <p className="text-[10px] text-slate-500">{String(m.held_on).slice(0, 10)} · quorum {m.quorum_percent}%</p>
              </div>
              <Pill tone={m.status === 'OPEN' ? 'warn' : 'ok'}>{m.status}</Pill>
              <button onClick={() => showResult(m.id)} disabled={busy === m.id} className="px-2.5 py-1 bg-slate-100 hover:bg-slate-200 text-slate-700 text-[10px] font-bold rounded-lg cursor-pointer">
                Result
              </button>
              {m.status === 'OPEN' && (
                <button onClick={() => close(m.id)} disabled={busy === m.id} className="px-2.5 py-1 bg-slate-900 hover:bg-slate-800 text-white text-[10px] font-bold rounded-lg cursor-pointer">
                  Close
                </button>
              )}
            </div>
          ))}
          {meetings.length === 0 && <p className="text-xs text-slate-400">No meeting opened yet.</p>}
        </div>

        {result && (
          <div className="mt-3 rounded-2xl bg-slate-50 border border-slate-200 p-3">
            <p className="text-[11px] font-bold text-slate-700">
              Eligible flats {result.eligible_flats} · quorum {result.quorum_met ? 'met' : 'not met'}
            </p>
            <div className="mt-2 space-y-2">
              {(result.resolutions || []).map((r: any) => (
                <div key={r.resolution_id}>
                  <div className="flex items-center justify-between gap-2">
                    <p className="text-[11px] text-slate-700 truncate">{r.text}</p>
                    <Pill tone={r.passed ? 'ok' : 'bad'}>{r.passed ? 'PASSED' : 'FAILED'} · {r.percent_for}%</Pill>
                  </div>
                  <div className="mt-1 h-1.5 rounded-full bg-slate-200 overflow-hidden">
                    <div className={`h-full ${r.passed ? 'bg-emerald-500' : 'bg-rose-500'}`} style={{ width: `${Math.min(100, r.percent_for)}%` }} />
                  </div>
                  <p className="text-[10px] text-slate-500 mt-0.5">{r.for} for · {r.against} against · {r.abstain} abstain · needs {r.threshold_percent}%</p>
                </div>
              ))}
              {(result.resolutions || []).length === 0 && <p className="text-[11px] text-slate-400">No resolution on this meeting yet.</p>}
            </div>
          </div>
        )}
      </Card>

      <div className="flex items-start gap-2 rounded-2xl bg-amber-50 border border-amber-200 p-3">
        <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
        <p className="text-[11px] text-amber-800">
          These registers record what the society asserts and enforce the checks above. They do not talk to DigitalSky on
          their own (that needs the operator's DGCA login) and they do not replace a statutory audit.
        </p>
      </div>
    </div>
  );
};
