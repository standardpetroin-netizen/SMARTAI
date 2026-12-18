import { useCallback, useEffect, useState } from 'react';
import { BellRing, Check, Copy, ExternalLink, RefreshCw, Smartphone } from 'lucide-react';

/**
 * Free phone alerts for a flat.
 *
 * OWNER 18 Dec 2026: "iski jagah koi free option batao agar ye free hai tho thik hai". WhatsApp Cloud
 * API, MSG91 and Firebase all need a vendor account. ntfy.sh needs nothing: the flat switches this on,
 * gets a private topic, subscribes once in the free ntfy app, and then gate OTPs, alarms and dues
 * reminders arrive as normal phone notifications at zero cost.
 */

interface Props {
  unit: string;
  societyId?: string;
}

type Topic = {
  topic: string;
  subscribe_url: string;
  app_url: string;
  sends: number;
  last_ok_at: string;
};

export default function PhoneAlertsCard({ unit, societyId }: Props) {
  const [enabled, setEnabled] = useState(false);
  const [topic, setTopic] = useState<Topic | null>(null);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);

  const query = useCallback(() => {
    const params = new URLSearchParams({ unit });
    if (societyId) params.set('society_id', societyId);
    return params.toString();
  }, [unit, societyId]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await fetch(`/api/notify/topic?${query()}`);
      const json = await res.json();
      setEnabled(Boolean(json?.enabled));
      setTopic((json?.topic as Topic) || null);
    } catch {
      setNote('Status load nahi hua.');
    } finally {
      setLoading(false);
    }
  }, [query]);

  useEffect(() => {
    load();
  }, [load]);

  const enable = async () => {
    setBusy(true);
    setNote('');
    try {
      const res = await fetch('/api/notify/topic', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ unit, society_id: societyId }),
      });
      const json = await res.json();
      if (json?.topic) {
        setEnabled(true);
        setTopic(json.topic as Topic);
        setNote('Alerts on. Ab subscribe link kholiye, ntfy app me ek tap.');
      } else {
        setNote('On nahi ho paya.');
      }
    } catch {
      setNote('On nahi ho paya.');
    } finally {
      setBusy(false);
    }
  };

  const test = async () => {
    setBusy(true);
    try {
      const res = await fetch('/api/notify/topic/test', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ unit, society_id: societyId }),
      });
      const json = await res.json();
      setNote(json?.ok ? 'Test alert bhej diya. Phone par aaya to sab set hai.' : 'Test fail: phone par subscribe nahi hua.');
    } catch {
      setNote('Test fail.');
    } finally {
      setBusy(false);
    }
  };

  const off = async () => {
    setBusy(true);
    try {
      await fetch(`/api/notify/topic?${query()}`, { method: 'DELETE' });
      setEnabled(false);
      setNote('Alerts off.');
      await load();
    } finally {
      setBusy(false);
    }
  };

  const copy = (value: string) => {
    navigator.clipboard?.writeText(value).catch(() => undefined);
    setNote('Copy ho gaya.');
  };

  return (
    <div className="space-y-3 rounded-3xl border border-emerald-100 bg-emerald-50/40 p-5">
      <div className="flex items-start justify-between gap-3">
        <div>
          <h4 className="flex items-center gap-2 text-sm font-bold text-slate-800">
            <BellRing className="h-4 w-4 text-emerald-600" />
            Phone alerts (free)
          </h4>
          <p className="mt-0.5 text-[11px] text-slate-500">
            Gate OTP, alarm aur dues reminder seedha phone par. Koi recharge nahi, koi WhatsApp account nahi.
          </p>
        </div>
        <span className="rounded-full border border-emerald-200 bg-white px-2 py-0.5 text-[10px] font-bold text-emerald-700">Rs 0</span>
      </div>

      {loading ? (
        <div className="h-1 w-full animate-pulse rounded bg-emerald-100" />
      ) : !enabled ? (
        <button
          type="button"
          onClick={enable}
          disabled={busy}
          className="inline-flex items-center gap-2 rounded-xl bg-emerald-600 px-4 py-2 text-xs font-bold text-white disabled:opacity-60"
        >
          <Smartphone className="h-3.5 w-3.5" /> Phone alerts on karein
        </button>
      ) : (
        <div className="space-y-2">
          <div className="rounded-xl border border-emerald-200 bg-white p-3">
            <p className="text-[9px] font-bold uppercase tracking-[0.2em] text-emerald-600">Subscribe link</p>
            <a
              href={topic?.subscribe_url || '#'}
              target="_blank"
              rel="noreferrer"
              className="mt-1 flex items-center gap-1 break-all font-mono text-[11px] text-slate-700 underline decoration-emerald-300"
            >
              {topic?.subscribe_url || '-'} <ExternalLink className="h-3 w-3 shrink-0" />
            </a>
            <p className="mt-1 text-[10px] text-slate-500">
              Free ntfy app install karein (Play Store / App Store), phir is link par tap karein.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2 text-[11px]">
            <button type="button" onClick={() => copy(topic?.subscribe_url || '')} className="inline-flex items-center gap-1 rounded-lg border border-slate-200 px-2 py-1 text-slate-600">
              <Copy className="h-3 w-3" /> Link copy
            </button>
            <button type="button" onClick={test} disabled={busy} className="inline-flex items-center gap-1 rounded-lg border border-emerald-200 px-2 py-1 text-emerald-700 disabled:opacity-60">
              <RefreshCw className="h-3 w-3" /> Test bhejo
            </button>
            <button type="button" onClick={off} disabled={busy} className="rounded-lg border border-slate-200 px-2 py-1 text-slate-500 disabled:opacity-60">
              Off
            </button>
            <span className="inline-flex items-center gap-1 text-slate-400">
              <Check className="h-3 w-3" /> {topic?.sends || 0} alerts bheje
            </span>
          </div>
        </div>
      )}

      {note && <p className="text-[11px] text-slate-600">{note}</p>}
    </div>
  );
}
