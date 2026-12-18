import { useCallback, useEffect, useState } from 'react';
import { Bell, CheckCircle2, Loader2, MessageCircle, Radio, Send, Smartphone, XCircle } from 'lucide-react';

/**
 * Alarm delivery desk.
 *
 * The alarm used to exist only inside the app and the panel feed, so a resident whose phone was in a
 * pocket never saw it. This desk is where a society turns on the three channels that actually reach
 * people in India, tests them, and reads the delivery log so "did the guard get it" has an answer.
 */

const HEADERS = (societyId: string, token: string) => ({
  'Content-Type': 'application/json',
  'x-colony-id': societyId,
  'x-colony-token': token,
});

interface Status {
  fcm: { ready: boolean; project: string; hint: string };
  whatsapp: { ready: boolean; phone_id: string; template: string; hint: string };
  sms: { ready: boolean; sender: string; hint: string };
  quiet: { from: string; to: string };
  devices: number;
  deliveries: { total: number; sent: number; failed: number; last24h: number };
}

interface Delivery {
  id: string;
  channel: string;
  target: string;
  audience: string;
  status: string;
  error: string;
  severity: string;
  created_at: string;
}

export default function NotifyDesk({ societyId, token }: { societyId: string; token: string }) {
  const [status, setStatus] = useState<Status | null>(null);
  const [log, setLog] = useState<Delivery[]>([]);
  const [busy, setBusy] = useState('');
  const [note, setNote] = useState('');
  const [form, setForm] = useState({
    whatsapp_token: '',
    whatsapp_phone_id: '',
    whatsapp_template: '',
    sms_authkey: '',
    sms_sender: '',
    fcm_json: '',
    quiet_from: '22:00',
    quiet_to: '07:00',
  });
  const [testNumber, setTestNumber] = useState('');
  const [bot, setBot] = useState<{ ready: boolean; messages: number; last: Record<string, unknown> | null } | null>(null);
  // Free relay roster: which flats turned phone alerts on, and a test that proves a phone rings.
  const [topics, setTopics] = useState<{ topics: { unit: string; topic: string; active: boolean; sends: number; last_ok_at: string }[]; summary: { total: number; on: number; sends: number } } | null>(null);
  const [topicNote, setTopicNote] = useState('');
  const [topicUnit, setTopicUnit] = useState('');
  const [botPhone, setBotPhone] = useState('');
  const [botText, setBotText] = useState('mera kitna baaki hai');
  const [botReply, setBotReply] = useState('');

  const simulateBot = async () => {
    setBotReply('…');
    try {
      const res = await fetch('/api/whatsapp/simulate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-colony-id': societyId },
        body: JSON.stringify({ phone: botPhone, text: botText }),
      });
      const body = (await res.json()) as { replies?: { body: string; intent: string }[]; error?: string };
      const first = body.replies?.[0];
      setBotReply(first ? `${first.intent.toUpperCase()}\n${first.body}` : body.error || 'Koi reply nahi bana.');
    } catch (err) {
      setBotReply(String((err as Error).message));
    }
  };

  const loadTopics = useCallback(async () => {
    if (!societyId) return;
    try {
      const res = await fetch(`/api/notify/topics?society_id=${encodeURIComponent(societyId)}`, { headers: HEADERS(societyId, token) });
      const json = await res.json();
      setTopics(json?.topics ? json : null);
    } catch {
      setTopics(null);
    }
  }, [societyId, token]);

  const enableTopic = async (unit: string) => {
    if (!unit.trim()) {
      setTopicNote('Flat number likhein.');
      return;
    }
    setTopicNote('On kar rahe…');
    try {
      const res = await fetch('/api/notify/topic', {
        method: 'POST',
        headers: HEADERS(societyId, token),
        body: JSON.stringify({ unit: unit.trim().toUpperCase(), society_id: societyId }),
      });
      const json = await res.json();
      setTopicNote(json?.topic ? `Flat ${json.topic.unit} alerts on. Link: ${json.topic.subscribe_url}` : 'On nahi hua.');
      setTopicUnit('');
      await loadTopics();
    } catch {
      setTopicNote('On nahi hua.');
    }
  };

  const testTopic = async (unit: string) => {
    setTopicNote(`Flat ${unit} ko test bhej rahe…`);
    try {
      const res = await fetch('/api/notify/topic/test', {
        method: 'POST',
        headers: HEADERS(societyId, token),
        body: JSON.stringify({ unit, society_id: societyId }),
      });
      const json = await res.json();
      setTopicNote(json?.ok ? `Flat ${unit}: test alert relay par chala gaya.` : `Flat ${unit}: ${json?.result?.error || 'fail'}`);
    } catch {
      setTopicNote('Test fail.');
    }
  };

  const load = useCallback(async () => {
    if (!societyId) return;
    try {
      const botRes = fetch(`/api/whatsapp/bot?society_id=${encodeURIComponent(societyId)}`).catch(() => null);
      const [statusRes, logRes] = await Promise.all([
        fetch(`/api/notify/status?society_id=${encodeURIComponent(societyId)}`, { headers: HEADERS(societyId, token) }),
        fetch(`/api/notify/log?society_id=${encodeURIComponent(societyId)}`, { headers: HEADERS(societyId, token) }),
      ]);
      const statusJson = await statusRes.json();
      setStatus(statusJson);
      if (statusJson?.quiet) setForm((prev) => ({ ...prev, quiet_from: statusJson.quiet.from, quiet_to: statusJson.quiet.to }));
      const logJson = await logRes.json();
      setLog(Array.isArray(logJson?.deliveries) ? logJson.deliveries : []);
      const botJson = botRes ? await (await botRes)!.json().catch(() => null) : null;
      if (botJson) setBot(botJson);
    } catch {
      /* the panel keeps the last good view */
    }
  }, [societyId, token]);

  useEffect(() => {
    load();
    loadTopics();
  }, [load, loadTopics]);

  const save = async () => {
    setBusy('save');
    setNote('');
    try {
      const payload: Record<string, string> = { quiet_from: form.quiet_from, quiet_to: form.quiet_to };
      // Only send a secret when it was typed, so an empty box never wipes a saved credential.
      for (const key of ['whatsapp_token', 'whatsapp_phone_id', 'whatsapp_template', 'sms_authkey', 'sms_sender', 'fcm_json'] as const) {
        if (form[key].trim()) payload[key] = form[key].trim();
      }
      const res = await fetch('/api/notify/settings', {
        method: 'POST',
        headers: HEADERS(societyId, token),
        body: JSON.stringify(payload),
      });
      const json = await res.json();
      if (!res.ok) throw new Error(json?.error || 'Could not save');
      setStatus(json.status);
      setForm((prev) => ({ ...prev, whatsapp_token: '', sms_authkey: '', fcm_json: '' }));
      setNote('Saved. Send a test to confirm the credentials work.');
    } catch (err) {
      setNote(String((err as Error).message));
    } finally {
      setBusy('');
    }
  };

  const sendTest = async () => {
    setBusy('test');
    setNote('');
    try {
      const res = await fetch('/api/notify/test', {
        method: 'POST',
        headers: HEADERS(societyId, token),
        body: JSON.stringify(testNumber.trim() ? { to: testNumber.trim() } : {}),
      });
      const json = await res.json();
      setNote(String(json?.note || ''));
      await load();
    } catch (err) {
      setNote(String((err as Error).message));
    } finally {
      setBusy('');
    }
  };

  const channels = [
    {
      key: 'whatsapp',
      label: 'WhatsApp Cloud API',
      icon: MessageCircle,
      ready: status?.whatsapp.ready,
      detail: status?.whatsapp.ready ? `Number id ${status.whatsapp.phone_id}` : 'Not connected',
    },
    {
      key: 'fcm',
      label: 'Push (Firebase)',
      icon: Smartphone,
      ready: status?.fcm.ready,
      detail: status?.fcm.ready ? `Project ${status.fcm.project}` : 'Not connected',
    },
    {
      key: 'sms',
      label: 'SMS (MSG91)',
      icon: Radio,
      ready: status?.sms.ready,
      detail: status?.sms.ready ? `Sender ${status.sms.sender}` : 'Not connected',
    },
  ];

  return (
    <div className="space-y-4">
      {/* FREE FIRST. Everything else on this desk costs money or needs a vendor account; this needs
          neither, so it is the channel a colony should switch on today. */}
      <div className="rounded-xl border border-emerald-200 bg-emerald-50/50 p-4">
        <div className="flex flex-wrap items-start justify-between gap-2">
          <div>
            <p className="text-[10px] font-black uppercase tracking-widest text-emerald-700">Free phone alerts (ntfy)</p>
            <p className="mt-0.5 text-[11px] text-slate-600">
              No WhatsApp account, no SMS credits, no Firebase project. A flat turns it on once, subscribes in the free
              ntfy app, and its gate OTPs, alarms and dues reminders arrive as normal phone notifications. Cost: Rs 0.
            </p>
          </div>
          <span className="rounded-full border border-emerald-300 bg-white px-2 py-0.5 text-[10px] font-bold text-emerald-700">
            {topics?.summary.on ?? 0} flats on · {topics?.summary.sends ?? 0} alerts sent
          </span>
        </div>

        <div className="mt-3 flex flex-wrap items-center gap-2">
          <input
            value={topicUnit}
            onChange={(event) => setTopicUnit(event.target.value.toUpperCase())}
            placeholder="Flat (e.g. B-402)"
            className="w-36 rounded-lg border border-slate-300 px-3 py-1.5 text-xs outline-none focus:border-emerald-400"
          />
          <button
            type="button"
            onClick={() => enableTopic(topicUnit)}
            className="rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-bold text-white"
          >
            Alerts on karein
          </button>
          <button type="button" onClick={loadTopics} className="rounded-lg border border-slate-200 px-3 py-1.5 text-xs text-slate-600">
            Refresh
          </button>
        </div>

        {topicNote && <p className="mt-2 text-[11px] text-slate-700">{topicNote}</p>}

        {topics && topics.topics.length > 0 && (
          <div className="mt-3 overflow-x-auto">
            <table className="w-full text-left text-[11px]">
              <thead className="text-[9px] uppercase tracking-wider text-slate-400">
                <tr>
                  <th className="py-1 pr-3">Flat</th>
                  <th className="py-1 pr-3">Topic</th>
                  <th className="py-1 pr-3">Alerts</th>
                  <th className="py-1 pr-3">Last</th>
                  <th className="py-1">Test</th>
                </tr>
              </thead>
              <tbody>
                {topics.topics.slice(0, 12).map((row) => (
                  <tr key={row.topic} className="border-t border-emerald-100">
                    <td className="py-1 pr-3 font-semibold text-slate-700">{row.unit}</td>
                    <td className="py-1 pr-3 font-mono text-[10px] text-slate-500">{row.topic}</td>
                    <td className="py-1 pr-3 text-slate-600">{row.active ? row.sends : 'off'}</td>
                    <td className="py-1 pr-3 text-slate-400">
                      {row.last_ok_at ? new Date(row.last_ok_at).toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit' }) : '-'}
                    </td>
                    <td className="py-1">
                      <button type="button" onClick={() => testTopic(row.unit)} className="rounded border border-emerald-200 px-2 py-0.5 text-[10px] text-emerald-700">
                        Send
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {/* The resident WhatsApp bot: the same ledger, answered on the app the society already uses */}
      <div className="rounded-xl border border-slate-200 bg-white p-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <p className="text-[10px] font-black uppercase tracking-widest text-slate-400">Resident WhatsApp bot</p>
            <p className="mt-0.5 text-[11px] text-slate-500">
              A resident messages the society number and gets their own bill, receipts or complaint list. An unknown
              number is told to contact the committee, never shown anyone&apos;s data.
            </p>
          </div>
          <span
            className={`rounded-full px-2 py-0.5 text-[10px] font-black uppercase ${
              bot?.ready ? 'bg-emerald-50 text-emerald-700' : 'bg-amber-50 text-amber-700'
            }`}
          >
            {bot?.ready ? 'live' : 'needs the WhatsApp channel'}
          </span>
        </div>
        <p className="mt-2 rounded-lg bg-slate-50 px-2.5 py-1.5 font-mono text-[10px] text-slate-600">
          Webhook URL: https://smartaisociety.com/api/whatsapp/webhook · verify token: smartai-society-verify
        </p>
        {bot?.last ? (
          <p className="mt-2 text-[11px] text-slate-500">
            {bot.messages} message(s) so far. Last: <span className="font-semibold text-slate-700">{String(bot.last.intent)}</span> from{' '}
            {String(bot.last.unit || bot.last.wa_from)}
          </p>
        ) : null}
        <div className="mt-3 flex flex-col gap-2 sm:flex-row">
          <input
            value={botPhone}
            onChange={(e) => setBotPhone(e.target.value)}
            placeholder="Resident ka WhatsApp number"
            className="flex-1 rounded-lg border border-slate-200 px-2.5 py-1.5 text-[11px] outline-none focus:border-cyan-400"
          />
          <input
            value={botText}
            onChange={(e) => setBotText(e.target.value)}
            placeholder="mera kitna baaki hai"
            className="flex-1 rounded-lg border border-slate-200 px-2.5 py-1.5 text-[11px] outline-none focus:border-cyan-400"
          />
          <button
            onClick={simulateBot}
            className="rounded-lg bg-slate-900 px-3 py-1.5 text-[11px] font-bold text-white"
          >
            Test reply
          </button>
        </div>
        {botReply ? (
          <p className="mt-2 whitespace-pre-line rounded-lg border border-cyan-100 bg-cyan-50/60 px-2.5 py-2 text-[11px] text-slate-700">
            {botReply}
          </p>
        ) : null}
      </div>
      <div className="grid gap-3 sm:grid-cols-3">
        {channels.map((channel) => {
          const Icon = channel.icon;
          return (
            <div key={channel.key} className="rounded-xl border border-slate-200 bg-white p-3">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2">
                  <Icon className="h-4 w-4 text-slate-500" />
                  <p className="text-xs font-bold text-slate-800">{channel.label}</p>
                </div>
                {channel.ready ? (
                  <CheckCircle2 className="h-4 w-4 text-emerald-500" />
                ) : (
                  <XCircle className="h-4 w-4 text-slate-300" />
                )}
              </div>
              <p className="mt-1 text-[10px] text-slate-500">{channel.detail}</p>
            </div>
          );
        })}
      </div>

      <div className="grid gap-3 lg:grid-cols-2">
        <div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3">
          <p className="text-xs font-bold text-slate-800">WhatsApp</p>
          <input
            value={form.whatsapp_phone_id}
            onChange={(event) => setForm({ ...form, whatsapp_phone_id: event.target.value })}
            placeholder="Phone number id (from Meta)"
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
          />
          <input
            value={form.whatsapp_token}
            onChange={(event) => setForm({ ...form, whatsapp_token: event.target.value })}
            placeholder="Permanent access token (write only)"
            type="password"
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
          />
          <input
            value={form.whatsapp_template}
            onChange={(event) => setForm({ ...form, whatsapp_template: event.target.value })}
            placeholder="Approved template name (optional, for outside the 24h window)"
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
          />
          <p className="text-[10px] text-slate-400">
            WhatsApp only allows free text inside a 24 hour window. A business initiated alarm needs an
            approved template, so put its name above and the alarm uses it.
          </p>
        </div>

        <div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3">
          <p className="text-xs font-bold text-slate-800">SMS and push</p>
          <input
            value={form.sms_authkey}
            onChange={(event) => setForm({ ...form, sms_authkey: event.target.value })}
            placeholder="MSG91 auth key (write only)"
            type="password"
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
          />
          <input
            value={form.sms_sender}
            onChange={(event) => setForm({ ...form, sms_sender: event.target.value })}
            placeholder="Sender id, 6 characters"
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
          />
          <textarea
            value={form.fcm_json}
            onChange={(event) => setForm({ ...form, fcm_json: event.target.value })}
            placeholder="Firebase service account JSON (write only)"
            rows={3}
            className="w-full rounded-lg border border-slate-200 px-2 py-1.5 font-mono text-[10px]"
          />
          <div className="flex items-center gap-2">
            <input
              value={form.quiet_from}
              onChange={(event) => setForm({ ...form, quiet_from: event.target.value })}
              className="w-20 rounded-lg border border-slate-200 px-2 py-1 text-xs"
            />
            <span className="text-[10px] text-slate-400">to</span>
            <input
              value={form.quiet_to}
              onChange={(event) => setForm({ ...form, quiet_to: event.target.value })}
              className="w-20 rounded-lg border border-slate-200 px-2 py-1 text-xs"
            />
            <span className="text-[10px] text-slate-400">quiet hours (IST), CRITICAL always goes out</span>
          </div>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <button
          onClick={save}
          disabled={busy === 'save'}
          className="inline-flex items-center gap-1.5 rounded-lg bg-slate-900 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
        >
          {busy === 'save' ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Bell className="h-3.5 w-3.5" />}
          Save channels
        </button>
        <input
          value={testNumber}
          onChange={(event) => setTestNumber(event.target.value)}
          placeholder="Test number (optional)"
          className="w-40 rounded-lg border border-slate-200 px-2 py-1.5 text-xs"
        />
        <button
          onClick={sendTest}
          disabled={busy === 'test'}
          className="inline-flex items-center gap-1.5 rounded-lg bg-cyan-600 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
        >
          {busy === 'test' ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Send className="h-3.5 w-3.5" />}
          Send test
        </button>
        {note ? <span className="text-[11px] text-slate-600">{note}</span> : null}
      </div>

      <div className="grid gap-3 sm:grid-cols-4">
        {[
          { label: 'Registered devices', value: status?.devices ?? 0 },
          { label: 'Deliveries', value: status?.deliveries.total ?? 0 },
          { label: 'Sent', value: status?.deliveries.sent ?? 0 },
          { label: 'Failed', value: status?.deliveries.failed ?? 0 },
        ].map((card) => (
          <div key={card.label} className="rounded-xl border border-slate-200 bg-slate-50 p-3">
            <p className="text-[10px] uppercase tracking-wide text-slate-500">{card.label}</p>
            <p className="text-lg font-black text-slate-900">{card.value}</p>
          </div>
        ))}
      </div>

      <div className="overflow-hidden rounded-xl border border-slate-200">
        <table className="w-full text-left text-[11px]">
          <thead className="bg-slate-100 text-slate-600">
            <tr>
              <th className="px-2 py-1.5">When</th>
              <th className="px-2 py-1.5">Channel</th>
              <th className="px-2 py-1.5">To</th>
              <th className="px-2 py-1.5">Audience</th>
              <th className="px-2 py-1.5">Status</th>
              <th className="px-2 py-1.5">Reason</th>
            </tr>
          </thead>
          <tbody>
            {log.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-2 py-3 text-center text-slate-400">
                  No delivery attempt yet. Every alarm and notice will be logged here.
                </td>
              </tr>
            ) : (
              log.map((row) => (
                <tr key={row.id} className="border-t border-slate-100">
                  <td className="px-2 py-1.5 text-slate-500">{String(row.created_at).slice(0, 16).replace('T', ' ')}</td>
                  <td className="px-2 py-1.5 font-semibold text-slate-700">{row.channel}</td>
                  <td className="px-2 py-1.5 text-slate-500">{row.target || '—'}</td>
                  <td className="px-2 py-1.5 text-slate-500">{row.audience || '—'}</td>
                  <td className="px-2 py-1.5">
                    <span
                      className={
                        row.status === 'sent'
                          ? 'text-emerald-600 font-semibold'
                          : row.status === 'failed'
                            ? 'text-rose-600 font-semibold'
                            : 'text-slate-400'
                      }
                    >
                      {row.status}
                    </span>
                  </td>
                  <td className="px-2 py-1.5 text-slate-400">{row.error || '—'}</td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
