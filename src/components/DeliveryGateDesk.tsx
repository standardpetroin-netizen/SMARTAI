import { useCallback, useEffect, useState } from 'react';
import { AlertCircle, CheckCircle2, Clock, PackageCheck, Search, ShieldAlert, Truck, UserCheck } from 'lucide-react';

/**
 * The committee's view of the delivery gate.
 *
 * OWNER 18 Dec 2026: the guard sees the delivery boy's photo, the order and the flat, and admits him
 * only on the OTP the resident received. This desk is the same picture for the committee: who is at
 * the barrier, which flat the parcel is for, who was let in and on whose code, who was refused and
 * which delivery boys are blocked. Nothing here shows an OTP: the code belongs to the flat.
 */

interface Props {
  societyId: string;
}

type Pass = {
  id: string;
  unit: string;
  resident_name: string;
  carrier: string;
  order_ref: string;
  item_desc: string;
  permission: string;
  agent_name: string;
  agent_phone: string;
  photo: string;
  has_photo: boolean;
  status: string;
  attempts_left: number;
  otp_expires_at: string;
  gate: string;
  guard_name: string;
  rejection_reason: string;
  created_at: string;
  admitted_at: string;
};

type Agent = {
  id: string;
  agency: string;
  agent_name: string;
  phone: string;
  badge_no: string;
  photo: string;
  has_photo: boolean;
  status: string;
  blocked_reason: string;
  entries_count: number;
};

const STATUS: Record<string, { label: string; className: string }> = {
  AWAITING_OTP: { label: 'OTP ka wait', className: 'bg-amber-100 text-amber-800 border-amber-200' },
  ADMITTED: { label: 'Andar', className: 'bg-emerald-100 text-emerald-800 border-emerald-200' },
  DELIVERED: { label: 'Delivered', className: 'bg-slate-100 text-slate-700 border-slate-200' },
  REJECTED: { label: 'Refused', className: 'bg-rose-100 text-rose-800 border-rose-200' },
  EXPIRED: { label: 'Expired', className: 'bg-rose-100 text-rose-700 border-rose-200' },
};

function Face({ photo, name }: { photo: string; name: string }) {
  const initial = (name || 'D').trim().charAt(0).toUpperCase();
  return (
    <div className="relative h-12 w-12 shrink-0 overflow-hidden rounded-xl border border-slate-200 bg-violet-50">
      {photo?.startsWith('data:image') ? (
        <img src={photo} alt={name} className="h-full w-full object-cover" />
      ) : (
        <div className="flex h-full w-full items-center justify-center text-sm font-semibold text-violet-600">{initial}</div>
      )}
      {!photo?.startsWith('data:image') && (
        <span className="absolute inset-x-0 bottom-0 bg-rose-500/90 text-center text-[7px] font-semibold uppercase tracking-wide text-white">
          no photo
        </span>
      )}
    </div>
  );
}

export default function DeliveryGateDesk({ societyId }: Props) {
  const [passes, setPasses] = useState<Pass[]>([]);
  const [agents, setAgents] = useState<Agent[]>([]);
  const [summary, setSummary] = useState<Record<string, number>>({});
  const [query, setQuery] = useState('');
  const [otp, setOtp] = useState<Record<string, string>>({});
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState('');
  const [loading, setLoading] = useState(true);
  const [searchResult, setSearchResult] = useState<Pass[] | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [queueRes, agentRes] = await Promise.all([
        fetch(`/api/gate/delivery/queue?society_id=${encodeURIComponent(societyId)}`),
        fetch(`/api/gate/agents?society_id=${encodeURIComponent(societyId)}`),
      ]);
      const queue = await queueRes.json();
      const agentJson = await agentRes.json();
      setPasses(Array.isArray(queue?.passes) ? queue.passes : []);
      setSummary((queue?.summary?.today as Record<string, number>) || {});
      setAgents(Array.isArray(agentJson?.agents) ? agentJson.agents : []);
    } catch {
      setNote('Gate desk load nahi ho paya.');
    } finally {
      setLoading(false);
    }
  }, [societyId]);

  useEffect(() => {
    load();
  }, [load]);

  const search = async () => {
    const term = query.trim();
    if (!term) {
      setSearchResult(null);
      return;
    }
    setBusy('search');
    try {
      const res = await fetch(`/api/gate/delivery/lookup?society_id=${encodeURIComponent(societyId)}&q=${encodeURIComponent(term)}`);
      const json = await res.json();
      setSearchResult(Array.isArray(json?.passes) ? json.passes : []);
      if (Array.isArray(json?.agents) && json.agents.length) setAgents(json.agents);
    } catch {
      setNote('Search fail ho gaya.');
    } finally {
      setBusy('');
    }
  };

  const verify = async (pass: Pass) => {
    const code = (otp[pass.id] || '').trim();
    if (code.length !== 4) {
      setNote('4 digit ka OTP daaliye.');
      return;
    }
    setBusy(pass.id);
    setNote('');
    try {
      const res = await fetch(`/api/gate/delivery/${pass.id}/verify?society_id=${encodeURIComponent(societyId)}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ otp: code, guard_name: 'Committee desk' }),
      });
      const json = await res.json();
      setNote(json?.note || (res.ok ? 'OTP sahi. Entry de di gayi.' : 'OTP match nahi hua.'));
      setOtp((prev) => ({ ...prev, [pass.id]: '' }));
      await load();
      if (searchResult) await search();
    } catch {
      setNote('Verify fail ho gaya.');
    } finally {
      setBusy('');
    }
  };

  const reject = async (pass: Pass) => {
    const reason = window.prompt('Refuse karne ki wajah:', 'Resident ne mana kiya');
    if (reason === null) return;
    setBusy(pass.id);
    try {
      await fetch(`/api/gate/delivery/${pass.id}/reject?society_id=${encodeURIComponent(societyId)}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason, guard_name: 'Committee desk' }),
      });
      await load();
      setNote('Delivery refuse ho gayi, log me darj hai.');
    } finally {
      setBusy('');
    }
  };

  const toggleAgent = async (agent: Agent) => {
    const blocked = agent.status === 'BLOCKED';
    let reason = '';
    if (!blocked) {
      const answer = window.prompt('Block karne ki wajah:', 'Misbehaved with a resident');
      if (answer === null) return;
      reason = answer;
    }
    setBusy(agent.id);
    try {
      await fetch(`/api/gate/agents/${agent.id}/status?society_id=${encodeURIComponent(societyId)}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: blocked ? 'ACTIVE' : 'BLOCKED', reason }),
      });
      await load();
      setNote(blocked ? `${agent.agent_name || 'Agent'} unblock ho gaya.` : `${agent.agent_name || 'Agent'} block ho gaya.`);
    } finally {
      setBusy('');
    }
  };

  const list = searchResult ?? passes;

  return (
    <div className="space-y-4">
      <div className="grid gap-3 sm:grid-cols-4">
        {[
          { label: 'Gate par', value: summary.awaiting_otp ?? 0, icon: Clock, tone: 'text-amber-600' },
          { label: 'Andar', value: summary.admitted ?? 0, icon: UserCheck, tone: 'text-emerald-600' },
          { label: 'Refused', value: summary.rejected ?? 0, icon: ShieldAlert, tone: 'text-rose-600' },
          { label: 'Delivered', value: summary.delivered ?? 0, icon: PackageCheck, tone: 'text-slate-600' },
        ].map((card) => (
          <div key={card.label} className="rounded-xl border border-slate-200 bg-white p-3">
            <div className="flex items-center gap-2 text-xs text-slate-500">
              <card.icon className={`h-4 w-4 ${card.tone}`} />
              {card.label}
            </div>
            <div className="mt-1 text-xl font-semibold text-slate-900">{card.value}</div>
          </div>
        ))}
      </div>

      <div className="rounded-xl border border-slate-200 bg-white p-3">
        <div className="flex flex-wrap items-center gap-2">
          <div className="flex flex-1 items-center gap-2 rounded-lg border border-slate-200 px-3 py-2">
            <Search className="h-4 w-4 text-slate-400" />
            <input
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === 'Enter') search();
              }}
              placeholder="Order no, delivery boy ka phone, flat ya naam"
              className="w-full text-sm outline-none"
            />
          </div>
          <button
            type="button"
            onClick={search}
            disabled={busy === 'search'}
            className="rounded-lg bg-slate-900 px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
          >
            {busy === 'search' ? 'Dhoondh rahe...' : 'Dhoondo'}
          </button>
          {searchResult && (
            <button
              type="button"
              onClick={() => {
                setSearchResult(null);
                setQuery('');
              }}
              className="rounded-lg border border-slate-200 px-3 py-2 text-sm text-slate-600"
            >
              Clear
            </button>
          )}
        </div>
        {note && <p className="mt-2 text-xs text-slate-600">{note}</p>}
      </div>

      <div className="rounded-xl border border-slate-200 bg-white">
        <div className="flex items-center justify-between border-b border-slate-100 px-4 py-3">
          <h4 className="flex items-center gap-2 text-sm font-semibold text-slate-800">
            <Truck className="h-4 w-4 text-violet-600" />
            {searchResult ? 'Search result' : 'Aaj gate par'}
          </h4>
          <span className="text-xs text-slate-500">{list.length} passes</span>
        </div>
        {loading ? (
          <p className="px-4 py-6 text-sm text-slate-500">Load ho raha hai...</p>
        ) : list.length === 0 ? (
          <p className="px-4 py-6 text-sm text-slate-500">
            Koi delivery nahi. Delivery boy aaye to order number ya phone se dhoondein.
          </p>
        ) : (
          <ul className="divide-y divide-slate-100">
            {list.map((pass) => {
              const status = STATUS[pass.status] || { label: pass.status, className: 'bg-slate-100 text-slate-700 border-slate-200' };
              return (
                <li key={pass.id} className="flex flex-wrap items-start gap-3 px-4 py-3">
                  <Face photo={pass.photo} name={pass.agent_name || pass.carrier} />
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <p className="text-sm font-semibold text-slate-900">
                        {pass.carrier} · {pass.order_ref || 'no order no'}
                      </p>
                      <span className={`rounded-full border px-2 py-0.5 text-[10px] font-medium ${status.className}`}>{status.label}</span>
                      {!pass.has_photo && (
                        <span className="rounded-full border border-rose-200 bg-rose-50 px-2 py-0.5 text-[10px] text-rose-700">
                          photo nahi
                        </span>
                      )}
                    </div>
                    <p className="text-xs text-slate-600">{pass.item_desc || 'Order details nahi diye'}</p>
                    <p className="mt-0.5 text-xs text-slate-500">
                      Flat {pass.unit} · {pass.resident_name || 'resident'} · {pass.permission}
                      {pass.agent_name ? ` · ${pass.agent_name}` : ''}
                      {pass.agent_phone ? ` (${pass.agent_phone})` : ''}
                    </p>
                    {pass.status === 'AWAITING_OTP' && (
                      <div className="mt-2 flex flex-wrap items-center gap-2">
                        <input
                          value={otp[pass.id] || ''}
                          onChange={(event) =>
                            setOtp((prev) => ({ ...prev, [pass.id]: event.target.value.replace(/[^0-9]/g, '').slice(0, 4) }))
                          }
                          placeholder="OTP"
                          inputMode="numeric"
                          className="w-20 rounded-lg border border-slate-200 px-2 py-1 text-center font-mono text-sm tracking-widest outline-none focus:border-violet-400"
                        />
                        <button
                          type="button"
                          onClick={() => verify(pass)}
                          disabled={busy === pass.id}
                          className="flex items-center gap-1 rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-medium text-white disabled:opacity-60"
                        >
                          <CheckCircle2 className="h-3.5 w-3.5" />
                          Verify & admit
                        </button>
                        <button
                          type="button"
                          onClick={() => reject(pass)}
                          className="flex items-center gap-1 rounded-lg border border-rose-200 px-3 py-1.5 text-xs text-rose-700"
                        >
                          <AlertCircle className="h-3.5 w-3.5" />
                          Refuse
                        </button>
                        <span className="text-[10px] text-slate-400">{pass.attempts_left} koshish baaki</span>
                      </div>
                    )}
                    {pass.status === 'ADMITTED' && (
                      <p className="mt-1 text-[11px] text-emerald-700">
                        Andar {pass.admitted_at ? new Date(pass.admitted_at).toLocaleString('en-IN') : ''} · {pass.guard_name || 'guard'}
                      </p>
                    )}
                    {pass.status === 'REJECTED' && (
                      <p className="mt-1 text-[11px] text-rose-700">Refused: {pass.rejection_reason || 'reason not noted'}</p>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </div>

      <div className="rounded-xl border border-slate-200 bg-white">
        <div className="flex items-center justify-between border-b border-slate-100 px-4 py-3">
          <h4 className="flex items-center gap-2 text-sm font-semibold text-slate-800">
            <UserCheck className="h-4 w-4 text-violet-600" />
            Delivery boys
          </h4>
          <span className="text-xs text-slate-500">{agents.length} enrolled</span>
        </div>
        {agents.length === 0 ? (
          <p className="px-4 py-6 text-sm text-slate-500">
            Roster khali hai. Guard walk-in me photo lete hi yahan record ban jayega.
          </p>
        ) : (
          <ul className="divide-y divide-slate-100">
            {agents.map((agent) => {
              const blocked = agent.status === 'BLOCKED';
              return (
                <li key={agent.id} className="flex items-center gap-3 px-4 py-3">
                  <Face photo={agent.photo} name={agent.agent_name || agent.agency} />
                  <div className="min-w-0 flex-1">
                    <p className="text-sm font-medium text-slate-900">
                      {agent.agent_name || 'Delivery boy'} · {agent.agency}
                    </p>
                    <p className="text-xs text-slate-500">
                      {agent.phone || 'phone nahi'} · {agent.badge_no || 'badge nahi'} · {agent.entries_count || 0} entries
                    </p>
                    {blocked && <p className="text-[11px] text-rose-700">Blocked: {agent.blocked_reason || 'committee decision'}</p>}
                  </div>
                  <button
                    type="button"
                    onClick={() => toggleAgent(agent)}
                    disabled={busy === agent.id}
                    className={`rounded-lg border px-3 py-1.5 text-xs font-medium disabled:opacity-60 ${
                      blocked ? 'border-emerald-200 text-emerald-700' : 'border-rose-200 text-rose-700'
                    }`}
                  >
                    {blocked ? 'Unblock' : 'Block'}
                  </button>
                </li>
              );
            })}
          </ul>
        )}
      </div>
    </div>
  );
}
