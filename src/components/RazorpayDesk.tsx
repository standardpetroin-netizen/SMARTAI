import React, { useCallback, useEffect, useState } from 'react';
import { CreditCard, IndianRupee, KeyRound, Landmark, RefreshCw, ShieldCheck, Wallet } from 'lucide-react';

import { INSTALLATION_FEE, PER_USER_MONTHLY, inr } from '../data/hardwarePricing';

/**
 * The Razorpay desk.
 *
 * OWNER 18 Dec 2026: "integrate Razorpay now to whole system... on main site society will pay us
 * and in the app tenant or owner will pay housing tax, gas bill, electricity bill and maintenance
 * to society". Two accounts are involved and this card keeps them straight:
 *
 *  - SMARTAI account: the society pays the installation fee and the monthly per-resident charge.
 *  - Society account: the colony may paste its OWN Razorpay keys, and then every resident payment
 *    lands directly in the colony's bank account instead of ours.
 *
 * Secrets are write-only: the panel shows the key id and whether a secret is stored, never the
 * secret itself, because the read route cannot return it.
 */

type Status = {
  platform: { configured: boolean; key_id: string; mode: string; webhook: boolean };
  webhook?: { events: number; last: { event: string; handled: string; signature_ok: boolean; created_at: string } | null };
  society: { key_id: string; enabled: boolean; configured: boolean };
  plan: { installation_fee: number; per_user_monthly: number };
  subscription: { status?: string; flats?: number; renews_on?: string; active?: boolean } | null;
  held_for_society: { orders: number; amount_inr: number };
};

type Order = {
  id: string;
  purpose: string;
  label: string;
  amount_paise: number;
  status: string;
  unit: string;
  key_owner: string;
  receipt_no: string | null;
  created_at: string;
};

interface Props {
  societyId: string;
  /** The panel's toast is (title, body, type); this desk only needs a message and a tone. */
  showToast: (message: string, type?: 'info' | 'success' | 'error' | 'warning') => void;
}

const purposeLabel: Record<string, string> = {
  platform_plan: 'Plan (society pays SMARTAI)',
  bill: 'Bill paid by a flat',
  amenity: 'Amenity booking',
};

export const RazorpayDesk: React.FC<Props> = ({ societyId, showToast }) => {
  const [status, setStatus] = useState<Status | null>(null);
  const [orders, setOrders] = useState<Order[]>([]);
  const [busy, setBusy] = useState(false);
  const [platformForm, setPlatformForm] = useState({ key_id: '', key_secret: '', webhook_secret: '' });
  const [societyForm, setSocietyForm] = useState({ key_id: '', key_secret: '', enabled: false });
  const [recurring, setRecurring] = useState<any>(null);
  const [settlement, setSettlement] = useState<any>(null);
  const [refundFor, setRefundFor] = useState('');
  const [refundReason, setRefundReason] = useState('');

  const load = useCallback(async () => {
    try {
      const [statusRes, ordersRes, recurringRes, settlementRes] = await Promise.all([
        fetch(`/api/payments/razorpay/status?society_id=${encodeURIComponent(societyId)}`),
        fetch(`/api/payments/razorpay/orders?society_id=${encodeURIComponent(societyId)}`),
        fetch(`/api/payments/recurring?society_id=${encodeURIComponent(societyId)}`),
        fetch(`/api/payments/settlement?society_id=${encodeURIComponent(societyId)}`),
      ]);
      if (recurringRes.ok) setRecurring(await recurringRes.json());
      if (settlementRes.ok) setSettlement(await settlementRes.json());
      if (statusRes.ok) {
        const body: Status = await statusRes.json();
        setStatus(body);
        setPlatformForm((prev) => ({ ...prev, key_id: prev.key_id || body.platform.key_id || '' }));
        setSocietyForm({
          key_id: body.society.key_id || '',
          key_secret: '',
          enabled: Boolean(body.society.enabled),
        });
      }
      if (ordersRes.ok) {
        const body = await ordersRes.json();
        setOrders(Array.isArray(body.orders) ? body.orders : []);
      }
    } catch {
      showToast('Could not load the payment desk.', 'warning');
    }
  }, [societyId, showToast]);

  useEffect(() => {
    void load();
  }, [load]);

  const savePlatform = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const res = await fetch('/api/payments/razorpay/settings', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify(platformForm),
      });
      const body = await res.json();
      if (!res.ok) {
        showToast(body?.message || body?.error || 'Could not save the keys.', 'error');
      } else {
        showToast(body.configured ? 'SMARTAI keys saved: payments are live.' : 'Saved, but the key id and secret are needed together.', 'success');
        await load();
      }
    } finally {
      setBusy(false);
    }
  };

  const saveSociety = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const res = await fetch('/api/payments/razorpay/society-keys', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify(societyForm),
      });
      const body = await res.json();
      if (!res.ok) {
        showToast(body?.message || body?.error || 'Could not save the colony keys.', 'error');
      } else {
        showToast(
          body.enabled && body.configured
            ? 'Colony account saved: resident payments land in the colony account.'
            : 'Colony account saved. Switch it on to collect into the colony account.',
          'success'
        );
        await load();
      }
    } finally {
      setBusy(false);
    }
  };

  const platform = status?.platform;
  const society = status?.society;

  const startMandate = async () => {
    setBusy(true);
    try {
      const res = await fetch('/api/payments/recurring/mandate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({}),
      });
      const body = await res.json();
      if (!res.ok) showToast(body?.error || 'Could not start the mandate.', 'error');
      else showToast(body.note || 'Mandate created. Open the link to authorise it.', 'success');
      await load();
    } finally {
      setBusy(false);
    }
  };

  const cancelMandate = async () => {
    setBusy(true);
    try {
      const res = await fetch('/api/payments/recurring/cancel', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({}),
      });
      const body = await res.json();
      if (!res.ok) showToast(body?.error || 'Could not cancel the mandate.', 'error');
      else showToast('Mandate cancelled. The monthly fee stops charging.', 'success');
      await load();
    } finally {
      setBusy(false);
    }
  };

  const linkAccount = async (accountId: string) => {
    setBusy(true);
    try {
      const res = await fetch('/api/payments/payouts/account', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ rzp_account_id: accountId }),
      });
      const body = await res.json();
      if (!res.ok) showToast(body?.error || 'Could not save the account.', 'error');
      else showToast('Route account linked. Transfers can run now.', 'success');
      await load();
    } finally {
      setBusy(false);
    }
  };

  const transfer = async (orderRef: string) => {
    setBusy(true);
    try {
      const res = await fetch('/api/payments/payouts/transfer', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ order_ref: orderRef }),
      });
      const body = await res.json();
      if (!res.ok) showToast(body?.error || 'The transfer did not go through.', 'error');
      else showToast(body.already ? 'That payment was already transferred.' : 'Money moved to the society account.', 'success');
      await load();
    } finally {
      setBusy(false);
    }
  };

  const refund = async () => {
    if (!refundFor) return showToast('Pick a paid order to refund.', 'warning');
    setBusy(true);
    try {
      const res = await fetch('/api/payments/refunds', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ order_ref: refundFor, reason: refundReason }),
      });
      const body = await res.json();
      if (!res.ok) showToast(body?.error || 'Razorpay refused the refund.', 'error');
      else showToast(body.note || 'Refunded.', 'success');
      setRefundFor('');
      setRefundReason('');
      await load();
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-6">
      <div className="bg-gradient-to-r from-slate-900 via-blue-950 to-slate-900 rounded-3xl p-6 text-white">
        <div className="flex items-center gap-2 text-[11px] font-black uppercase tracking-[0.2em] text-cyan-300">
          <CreditCard className="w-4 h-4" /> Razorpay
        </div>
        <h2 className="text-xl font-black mt-1">Money in, from the site and the app</h2>
        <p className="text-xs text-blue-200 mt-1 max-w-2xl">
          Residents pay maintenance, housing tax, electricity, water, gas, FASTag, challan and clubhouse slots
          through Razorpay in the app and on the site. The society pays SMARTAI for the installation and the
          monthly per-resident plan through the same gateway.
        </p>
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3 mt-4">
          {[
            {
              label: 'Gateway',
              value: platform?.configured ? (platform.mode === 'live' ? 'Live' : platform.mode === 'test' ? 'Test keys' : 'Set') : 'Not set',
              bad: !platform?.configured,
            },
            { label: 'Colony account', value: society?.enabled && society?.configured ? 'Own account' : 'Platform account', bad: false },
            {
              label: 'Plan',
              value: status ? `${inr(status.plan.installation_fee)} + ${inr(status.plan.per_user_monthly)}/user` : '—',
              bad: false,
            },
            {
              label: 'Held for the colony',
              value: status ? inr(status.held_for_society.amount_inr) : '—',
              bad: Boolean(status && status.held_for_society.amount_inr > 0),
            },
          ].map((tile) => (
            <div key={tile.label} className="bg-white/10 border border-white/15 rounded-2xl px-3 py-2.5">
              <p className="text-[10px] uppercase tracking-wider text-blue-200">{tile.label}</p>
              <p className={`text-sm font-black mt-0.5 ${tile.bad ? 'text-amber-300' : 'text-white'}`}>{tile.value}</p>
            </div>
          ))}
        </div>
        {status?.subscription?.active && (
          <p className="mt-3 text-[11px] text-emerald-300 flex items-center gap-1.5">
            <ShieldCheck className="w-3.5 h-3.5" />
            Plan active for {status.subscription.flats} resident users, renews {status.subscription.renews_on}.
          </p>
        )}
      </div>

      <div className="grid md:grid-cols-2 gap-4">
        {/* SMARTAI account: the society pays us */}
        <form onSubmit={savePlatform} className="bg-white rounded-3xl border border-slate-200 p-5 space-y-3">
          <div className="flex items-center gap-2">
            <Landmark className="w-4 h-4 text-blue-700" />
            <h3 className="text-sm font-black text-slate-900">SMARTAI account</h3>
          </div>
          <p className="text-[11px] text-slate-500">
            Used when a society pays the installation fee and the monthly plan. The secret is stored on the server
            and never shown again.
          </p>
          <label className="block">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">Key id</span>
            <input
              value={platformForm.key_id}
              onChange={(e) => setPlatformForm({ ...platformForm, key_id: e.target.value })}
              placeholder="rzp_live_..."
              className="mt-1 w-full px-3 py-2 rounded-xl border border-slate-200 font-mono text-xs focus:outline-none focus:ring-2 focus:ring-blue-600"
            />
          </label>
          <label className="block">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">Key secret</span>
            <input
              value={platformForm.key_secret}
              onChange={(e) => setPlatformForm({ ...platformForm, key_secret: e.target.value })}
              placeholder={platform?.configured ? 'Stored — type to replace' : 'key secret'}
              className="mt-1 w-full px-3 py-2 rounded-xl border border-slate-200 font-mono text-xs focus:outline-none focus:ring-2 focus:ring-blue-600"
            />
          </label>
          <label className="block">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">Webhook secret (optional)</span>
            <input
              value={platformForm.webhook_secret}
              onChange={(e) => setPlatformForm({ ...platformForm, webhook_secret: e.target.value })}
              placeholder="paste the secret from the Razorpay dashboard"
              className="mt-1 w-full px-3 py-2 rounded-xl border border-slate-200 font-mono text-xs focus:outline-none focus:ring-2 focus:ring-blue-600"
            />
          </label>
          <div className="rounded-xl bg-slate-50 border border-slate-200 px-3 py-2 space-y-1">
            <p className="text-[10px] text-slate-500">
              Webhook URL in the Razorpay dashboard:{' '}
              <span className="font-mono text-slate-700">https://smartaisociety.com/</span> or{' '}
              <span className="font-mono text-slate-700">/api/payments/razorpay/webhook</span>. Both are accepted.
            </p>
            {status?.webhook?.last ? (
              <p className="text-[10px] text-emerald-700 font-semibold">
                Last webhook: {status.webhook.last.event} · {status.webhook.last.handled} ·{' '}
                {String(status.webhook.last.created_at).slice(0, 16).replace('T', ' ')} ·{' '}
                {status.webhook.last.signature_ok ? 'signed' : 'unsigned, confirmed with Razorpay'}
                {' '}({status.webhook.events} total)
              </p>
            ) : (
              <p className="text-[10px] text-slate-400">
                No webhook has reached us yet. A payment is still confirmed when the app asks about the order, and the
                webhook secret is optional: every event is checked with Razorpay before any bill is marked paid.
              </p>
            )}
          </div>
          <button
            type="submit"
            disabled={busy}
            className="w-full py-2.5 bg-blue-600 hover:bg-blue-700 disabled:opacity-60 text-white text-xs font-black rounded-xl flex items-center justify-center gap-2"
          >
            <KeyRound className="w-3.5 h-3.5" /> Save SMARTAI keys
          </button>
        </form>

        {/* Recurring mandate and settlement */}
        <div className="grid gap-4 lg:grid-cols-2">
          <div className="rounded-2xl border border-slate-200 bg-white p-4">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-black text-slate-900">Monthly mandate</h3>
              <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-bold uppercase text-slate-600">
                {recurring?.mandate?.status || 'none'}
              </span>
            </div>
            <p className="mt-1 text-[11px] text-slate-500">
              ₹{recurring?.quote?.monthly_inr ?? 0} per month for {recurring?.quote?.flats ?? 0} resident users. A UPI
              Autopay mandate charges it by itself, so nobody has to raise an order every month.
            </p>
            <div className="mt-2 grid grid-cols-3 gap-2 text-center">
              <div className="rounded-lg bg-slate-50 p-1.5">
                <p className="text-[9px] uppercase text-slate-500">Collected</p>
                <p className="text-xs font-black text-slate-900">₹{recurring?.collected_inr ?? 0}</p>
              </div>
              <div className="rounded-lg bg-slate-50 p-1.5">
                <p className="text-[9px] uppercase text-slate-500">Cycles</p>
                <p className="text-xs font-black text-slate-900">{recurring?.cycles ?? 0}</p>
              </div>
              <div className="rounded-lg bg-slate-50 p-1.5">
                <p className="text-[9px] uppercase text-slate-500">Next</p>
                <p className="text-xs font-black text-slate-900">{recurring?.next_charge_on || '—'}</p>
              </div>
            </div>
            {recurring?.mandate?.short_url ? (
              <a
                href={recurring.mandate.short_url}
                target="_blank"
                rel="noreferrer"
                className="mt-2 block truncate rounded-lg bg-cyan-50 px-2 py-1.5 text-[10px] font-semibold text-cyan-700 underline"
              >
                Authorise link: {recurring.mandate.short_url}
              </a>
            ) : null}
            {recurring?.attention ? <p className="mt-2 text-[10px] text-amber-700">{recurring.attention}</p> : null}
            <div className="mt-2 flex gap-2">
              <button
                onClick={startMandate}
                disabled={busy}
                className="rounded-lg bg-slate-900 px-3 py-1.5 text-[11px] font-bold text-white disabled:opacity-50"
              >
                Create mandate
              </button>
              <button
                onClick={cancelMandate}
                disabled={busy || !recurring?.mandate?.exists}
                className="rounded-lg bg-slate-100 px-3 py-1.5 text-[11px] font-bold text-slate-700 disabled:opacity-40"
              >
                Cancel
              </button>
            </div>
          </div>

          <div className="rounded-2xl border border-slate-200 bg-white p-4">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-black text-slate-900">Society money</h3>
              <span className="text-[10px] text-slate-400">
                {settlement?.account?.linked ? `linked ${settlement.account.rzp_account_id}` : 'no Route account'}
              </span>
            </div>
            <div className="mt-2 grid grid-cols-3 gap-2 text-center">
              <div className="rounded-lg bg-amber-50 p-1.5">
                <p className="text-[9px] uppercase text-amber-700">Held with us</p>
                <p className="text-xs font-black text-amber-800">₹{settlement?.held_inr ?? 0}</p>
              </div>
              <div className="rounded-lg bg-emerald-50 p-1.5">
                <p className="text-[9px] uppercase text-emerald-700">Transferred</p>
                <p className="text-xs font-black text-emerald-800">₹{settlement?.transferred_inr ?? 0}</p>
              </div>
              <div className="rounded-lg bg-slate-50 p-1.5">
                <p className="text-[9px] uppercase text-slate-500">Refunded</p>
                <p className="text-xs font-black text-slate-900">₹{settlement?.refunded_inr ?? 0}</p>
              </div>
            </div>
            <div className="mt-2 flex gap-1.5">
              <input
                placeholder="acc_ linked account id"
                onKeyDown={(event) => {
                  if (event.key === 'Enter') linkAccount((event.target as HTMLInputElement).value.trim());
                }}
                className="flex-1 rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
              />
              <button
                onClick={() => {
                  const input = document.querySelector<HTMLInputElement>('input[placeholder="acc_ linked account id"]');
                  if (input) linkAccount(input.value.trim());
                }}
                className="rounded-lg bg-slate-900 px-2 py-1.5 text-[10px] font-bold text-white"
              >
                Link
              </button>
            </div>
            <p className="mt-1 text-[10px] text-slate-400">
              With a linked account every captured resident payment can be transferred to the society's own bank. Without
              one the amount stays in the held column above.
            </p>
            {settlement?.held_orders ? (
              <button
                onClick={() => {
                  const paid = orders.find((order) => order.status === 'paid' && order.key_owner === 'platform');
                  if (paid) transfer(paid.id);
                  else showToast('No paid platform order to transfer.', 'warning');
                }}
                className="mt-2 rounded-lg bg-emerald-600 px-3 py-1.5 text-[11px] font-bold text-white"
              >
                Transfer the latest held payment
              </button>
            ) : null}
            <div className="mt-2 space-y-1.5">
              <select
                value={refundFor}
                onChange={(event) => setRefundFor(event.target.value)}
                className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
              >
                <option value="">Refund a paid order…</option>
                {orders
                  .filter((order) => order.status === 'paid')
                  .slice(0, 20)
                  .map((order) => (
                    <option key={order.id} value={order.id}>
                      {order.label} · {inr(order.amount_paise / 100)} · {order.id}
                    </option>
                  ))}
              </select>
              <div className="flex gap-1.5">
                <input
                  value={refundReason}
                  onChange={(event) => setRefundReason(event.target.value)}
                  placeholder="Reason"
                  className="flex-1 rounded-lg border border-slate-200 px-2 py-1.5 text-[11px]"
                />
                <button onClick={refund} disabled={busy} className="rounded-lg bg-rose-600 px-3 py-1.5 text-[11px] font-bold text-white disabled:opacity-50">
                  Refund
                </button>
              </div>
              <p className="text-[10px] text-slate-400">
                A full refund puts the bill back to payable, so the ledger never shows money that has gone back.
              </p>
            </div>
          </div>
        </div>

        {/* The colony's own account */}
        <form onSubmit={saveSociety} className="bg-white rounded-3xl border border-slate-200 p-5 space-y-3">
          <div className="flex items-center gap-2">
            <Wallet className="w-4 h-4 text-emerald-700" />
            <h3 className="text-sm font-black text-slate-900">Colony's own account</h3>
          </div>
          <p className="text-[11px] text-slate-500">
            Paste the society's Razorpay keys and resident payments go straight into the society's bank account. Left
            off, they collect on the SMARTAI account and the amount owed to the colony is tracked above.
          </p>
          <label className="block">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">Key id</span>
            <input
              value={societyForm.key_id}
              onChange={(e) => setSocietyForm({ ...societyForm, key_id: e.target.value })}
              placeholder="rzp_live_..."
              className="mt-1 w-full px-3 py-2 rounded-xl border border-slate-200 font-mono text-xs focus:outline-none focus:ring-2 focus:ring-emerald-600"
            />
          </label>
          <label className="block">
            <span className="text-[10px] font-bold uppercase tracking-wider text-slate-400">Key secret</span>
            <input
              value={societyForm.key_secret}
              onChange={(e) => setSocietyForm({ ...societyForm, key_secret: e.target.value })}
              placeholder={society?.configured ? 'Stored — type to replace' : 'key secret'}
              className="mt-1 w-full px-3 py-2 rounded-xl border border-slate-200 font-mono text-xs focus:outline-none focus:ring-2 focus:ring-emerald-600"
            />
          </label>
          <label className="flex items-center gap-2 text-xs text-slate-700">
            <input
              type="checkbox"
              checked={societyForm.enabled}
              onChange={(e) => setSocietyForm({ ...societyForm, enabled: e.target.checked })}
              className="w-4 h-4 rounded border-slate-300"
            />
            Collect resident payments into the colony account
          </label>
          <button
            type="submit"
            disabled={busy}
            className="w-full py-2.5 bg-emerald-600 hover:bg-emerald-700 disabled:opacity-60 text-white text-xs font-black rounded-xl flex items-center justify-center gap-2"
          >
            <IndianRupee className="w-3.5 h-3.5" /> Save colony account
          </button>
        </form>
      </div>

      <div className="bg-white rounded-3xl border border-slate-200 p-5">
        <div className="flex items-center justify-between mb-3">
          <h3 className="text-sm font-black text-slate-900">Payment log</h3>
          <button
            onClick={() => void load()}
            className="text-[11px] font-bold text-blue-700 flex items-center gap-1 hover:underline"
          >
            <RefreshCw className="w-3 h-3" /> Refresh
          </button>
        </div>
        {orders.length === 0 ? (
          <p className="text-xs text-slate-500">No Razorpay payment has been started for this colony yet.</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-xs">
              <thead>
                <tr className="text-left text-[10px] uppercase tracking-wider text-slate-400">
                  <th className="py-2">When</th>
                  <th className="py-2">What</th>
                  <th className="py-2">Flat</th>
                  <th className="py-2 text-right">Amount</th>
                  <th className="py-2">Status</th>
                  <th className="py-2">Receipt</th>
                </tr>
              </thead>
              <tbody>
                {orders.map((order) => (
                  <tr key={order.id} className="border-t border-slate-100">
                    <td className="py-2 text-slate-500 font-mono text-[10px]">
                      {String(order.created_at || '').slice(0, 16).replace('T', ' ')}
                    </td>
                    <td className="py-2 text-slate-700">
                      <span className="font-semibold">{purposeLabel[order.purpose] || order.purpose}</span>
                      <span className="block text-[10px] text-slate-400">{order.label}</span>
                    </td>
                    <td className="py-2 font-mono text-slate-600">{order.unit || '—'}</td>
                    <td className="py-2 text-right font-mono font-bold text-slate-900">{inr(order.amount_paise / 100)}</td>
                    <td className="py-2">
                      <span
                        className={`px-2 py-0.5 rounded-full text-[10px] font-black uppercase ${
                          order.status === 'paid'
                            ? 'bg-emerald-50 text-emerald-700'
                            : order.status === 'failed'
                            ? 'bg-rose-50 text-rose-700'
                            : 'bg-amber-50 text-amber-700'
                        }`}
                      >
                        {order.status}
                      </span>
                    </td>
                    <td className="py-2 font-mono text-[10px] text-slate-500">{order.receipt_no || '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};

export default RazorpayDesk;
