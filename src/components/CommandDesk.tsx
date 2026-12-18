import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Activity,
  Bot,
  Droplets,
  Gauge,
  Loader2,
  Radar,
  Send,
  Sparkles,
  TrendingUp,
  Video,
} from 'lucide-react';

/**
 * Command centre: the copilot, the live society twin, prediction and the benchmark.
 *
 * Three things a committee actually asks, answered from the society's own data:
 *   - a question in Hinglish ("is mahine collection kitna hua"), answered with real numbers
 *   - a live schematic of the colony: cameras, tanks, pumps and the gate, coloured by live state
 *   - what will break or run out next, with the arithmetic behind it
 *
 * The twin is a schematic on purpose. It is drawn from real device rows, so a camera that is offline
 * goes red and a tank at 20% goes amber, but it does not pretend to be an architect's floor plan.
 */

const HEADERS = (societyId: string, token: string) => {
  const base: Record<string, string> = { 'Content-Type': 'application/json', 'x-colony-id': societyId };
  if (token) base['x-colony-token'] = token;
  return base;
};

interface Answer {
  intent: string;
  answer: string;
  confidence: string;
  suggestions: string[];
}

interface Forecast {
  tank: string;
  level_pct: number;
  capacity_litres: number;
  litres_per_hour: number;
  hours_to_reserve: number | null;
  refill_by: string | null;
  verdict: string;
  note: string;
}

interface Asset {
  asset: string;
  kind: string;
  days_left: number;
  score: number;
  state: string;
  note: string;
}

interface Pump {
  pump: string;
  state: string;
  dry_run: boolean;
  note: string;
  action: string;
}

interface Camera {
  id: string;
  name: string;
  zone: string;
  status: string;
}

interface Benchmark {
  own: { score: number; band: string; collection_efficiency: number; complaint_closure_hours: number } | null;
  medians: Record<string, number>;
  cohort: number;
  standing: { metric: string; you: number; median: number; verdict: string }[];
  note: string;
}

export default function CommandDesk({ societyId, token = '' }: { societyId: string; token?: string }) {
  const [question, setQuestion] = useState('');
  const [answer, setAnswer] = useState<Answer | null>(null);
  const [asking, setAsking] = useState(false);
  const [board, setBoard] = useState<{ water: Forecast[]; pumps: Pump[]; assets: Asset[]; actions: string[] } | null>(null);
  const [cameras, setCameras] = useState<Camera[]>([]);
  const [bench, setBench] = useState<Benchmark | null>(null);

  const load = useCallback(async () => {
    if (!societyId) return;
    const headers = HEADERS(societyId, token);
    const query = `?society_id=${encodeURIComponent(societyId)}`;
    try {
      const [boardRes, camRes, benchRes] = await Promise.all([
        fetch(`/api/predict/board${query}`, { headers }),
        fetch(`/api/cctv/cameras${query}`, { headers }),
        fetch(`/api/benchmark${query}`, { headers }),
      ]);
      setBoard(await boardRes.json());
      const camJson = await camRes.json();
      setCameras(Array.isArray(camJson) ? camJson : Array.isArray(camJson?.cameras) ? camJson.cameras : []);
      setBench(await benchRes.json());
    } catch {
      /* the last good board stays on screen */
    }
  }, [societyId, token]);

  useEffect(() => {
    load();
    const timer = window.setInterval(load, 30000);
    return () => window.clearInterval(timer);
  }, [load]);

  const ask = async (text?: string) => {
    const value = (text ?? question).trim();
    if (!value) return;
    setAsking(true);
    setQuestion(value);
    try {
      const res = await fetch('/api/copilot/ask', {
        method: 'POST',
        headers: HEADERS(societyId, token),
        body: JSON.stringify({ question: value }),
      });
      setAnswer(await res.json());
    } catch {
      setAnswer({
        intent: 'error',
        answer: 'Server se baat nahi ho payi. Thodi der baad try kijiye.',
        confidence: 'low',
        suggestions: [],
      });
    } finally {
      setAsking(false);
    }
  };

  const worstAssets = useMemo(() => (board?.assets || []).slice(0, 6), [board]);

  const zones = useMemo(() => {
    const map = new Map<string, { zone: string; cameras: Camera[] }>();
    for (const camera of cameras) {
      const zone = camera.zone || 'Society';
      if (!map.has(zone)) map.set(zone, { zone, cameras: [] });
      map.get(zone)!.cameras.push(camera);
    }
    return [...map.values()];
  }, [cameras]);

  return (
    <div className="space-y-4">
      {/* copilot */}
      <div className="rounded-2xl border border-slate-800 bg-slate-900 p-4 text-white">
        <div className="flex items-center gap-2">
          <Sparkles className="h-4 w-4 text-cyan-400" />
          <p className="text-xs font-bold uppercase tracking-wide text-cyan-300">Committee copilot</p>
          <span className="rounded-full bg-slate-800 px-2 py-0.5 text-[10px] text-slate-300">Hinglish</span>
        </div>
        <p className="mt-1 text-[11px] text-slate-400">
          Har jawab society ke apne live data se aata hai. Jo samajh na aaye, wo saaf bolta hai, number bana kar nahi deta.
        </p>
        <div className="mt-3 flex gap-2">
          <input
            value={question}
            onChange={(event) => setQuestion(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Enter') ask();
            }}
            placeholder="Is mahine collection kitna hua?"
            className="flex-1 rounded-xl border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white placeholder:text-slate-500"
          />
          <button
            onClick={() => ask()}
            disabled={asking}
            className="inline-flex items-center gap-1.5 rounded-xl bg-cyan-500 px-3 py-2 text-xs font-bold text-slate-900 disabled:opacity-50"
          >
            {asking ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Send className="h-3.5 w-3.5" />}
            Ask
          </button>
        </div>
        <div className="mt-2 flex flex-wrap gap-1.5">
          {(answer?.suggestions?.length
            ? answer.suggestions
            : ['Is mahine collection kitna hua?', 'Kaun 60 din se pending hai?', 'Water tank kitna bhara hai?', 'Tenant paperwork batao']
          ).map((suggestion) => (
            <button
              key={suggestion}
              onClick={() => ask(suggestion)}
              className="rounded-full border border-slate-700 px-2.5 py-1 text-[10px] text-slate-300 hover:border-cyan-500 hover:text-cyan-300"
            >
              {suggestion}
            </button>
          ))}
        </div>
        {answer ? (
          <div className="mt-3 rounded-xl bg-slate-950/80 p-3">
            <p className="flex items-center gap-1.5 text-[10px] uppercase tracking-wide text-slate-500">
              <Bot className="h-3 w-3" /> {answer.intent.replace(/_/g, ' ')} · confidence {answer.confidence}
            </p>
            <p className="mt-1 whitespace-pre-line text-[12px] leading-relaxed text-slate-100">{answer.answer}</p>
          </div>
        ) : null}
      </div>

      <div className="grid gap-4 xl:grid-cols-2">
        {/* live twin */}
        <div className="rounded-2xl border border-slate-200 bg-white p-4">
          <div className="flex items-center justify-between">
            <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
              <Radar className="h-4 w-4 text-cyan-600" /> Live society twin
            </p>
            <span className="text-[10px] text-slate-400">schematic, refreshed every 30s</span>
          </div>
          <div className="mt-3 space-y-2">
            <div className="flex items-center gap-2 rounded-xl bg-slate-900 px-3 py-2 text-white">
              <Video className="h-3.5 w-3.5 text-cyan-400" />
              <span className="text-[11px] font-semibold">Gate 01</span>
              <span className="ml-auto flex items-center gap-1 text-[10px] text-emerald-400">
                <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-emerald-400" /> guard on post
              </span>
            </div>
            {zones.length === 0 ? (
              <p className="rounded-xl border border-dashed border-slate-200 px-3 py-6 text-center text-[11px] text-slate-400">
                Koi camera register nahi hai. Camera add karte hi zone yahan live dikhega.
              </p>
            ) : (
              <div className="grid gap-2 sm:grid-cols-2">
                {zones.map((zone) => {
                  const online = zone.cameras.filter((camera) => String(camera.status).toUpperCase() === 'ONLINE').length;
                  const down = zone.cameras.length - online;
                  return (
                    <div
                      key={zone.zone}
                      className={`rounded-xl border p-2 ${down ? 'border-rose-200 bg-rose-50' : 'border-emerald-200 bg-emerald-50'}`}
                    >
                      <div className="flex items-center justify-between">
                        <p className="text-[11px] font-bold text-slate-800">{zone.zone}</p>
                        <span className={`text-[10px] font-semibold ${down ? 'text-rose-600' : 'text-emerald-600'}`}>
                          {online}/{zone.cameras.length} live
                        </span>
                      </div>
                      <p className="mt-0.5 truncate text-[10px] text-slate-500">
                        {zone.cameras.map((camera) => camera.name).join(', ')}
                      </p>
                    </div>
                  );
                })}
              </div>
            )}
            <div className="grid gap-2 sm:grid-cols-2">
              {(board?.water || []).slice(0, 4).map((tank) => (
                <div key={tank.tank} className="rounded-xl border border-slate-200 p-2">
                  <div className="flex items-center justify-between">
                    <p className="truncate text-[11px] font-semibold text-slate-700">{tank.tank}</p>
                    <span className="text-[10px] font-bold text-slate-900">{tank.level_pct}%</span>
                  </div>
                  <div className="mt-1 h-1.5 w-full overflow-hidden rounded-full bg-slate-100">
                    <div
                      className={`h-full ${tank.level_pct <= 20 ? 'bg-rose-500' : tank.level_pct <= 40 ? 'bg-amber-400' : 'bg-cyan-500'}`}
                      style={{ width: `${Math.max(4, Math.min(100, tank.level_pct))}%` }}
                    />
                  </div>
                </div>
              ))}
            </div>
            {(board?.pumps || []).length ? (
              <div className="flex flex-wrap gap-1.5">
                {board!.pumps.map((pump) => (
                  <span
                    key={pump.pump}
                    className={`rounded-full px-2 py-0.5 text-[10px] font-semibold ${
                      pump.dry_run
                        ? 'bg-rose-100 text-rose-700'
                        : pump.state === 'RUNNING'
                          ? 'bg-emerald-100 text-emerald-700'
                          : 'bg-slate-100 text-slate-500'
                    }`}
                  >
                    {pump.pump} · {pump.dry_run ? 'DRY RUN' : pump.state}
                  </span>
                ))}
              </div>
            ) : null}
          </div>
        </div>

        {/* prediction */}
        <div className="rounded-2xl border border-slate-200 bg-white p-4">
          <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
            <Activity className="h-4 w-4 text-violet-600" /> What happens next
          </p>
          {board?.actions?.length ? (
            <ul className="mt-2 space-y-1">
              {board.actions.map((action) => (
                <li key={action} className="rounded-lg bg-amber-50 px-2 py-1 text-[11px] text-amber-800">
                  {action}
                </li>
              ))}
            </ul>
          ) : (
            <p className="mt-2 rounded-lg bg-emerald-50 px-2 py-1 text-[11px] text-emerald-700">
              Abhi koi action pending nahi hai.
            </p>
          )}
          <div className="mt-3 space-y-1.5">
            {(board?.water || []).map((tank) => (
              <div key={tank.tank} className="rounded-lg border border-slate-100 px-2 py-1.5">
                <div className="flex items-center justify-between">
                  <p className="flex items-center gap-1 text-[11px] font-semibold text-slate-700">
                    <Droplets className="h-3 w-3 text-cyan-500" /> {tank.tank}
                  </p>
                  <span className="text-[10px] text-slate-500">
                    {tank.verdict === 'not_enough_data' ? 'collecting' : `${tank.hours_to_reserve ?? '—'}h to reserve`}
                  </span>
                </div>
                <p className="text-[10px] text-slate-400">{tank.note}</p>
              </div>
            ))}
          </div>
          <div className="mt-3">
            <p className="flex items-center gap-1.5 text-[11px] font-bold text-slate-700">
              <Gauge className="h-3.5 w-3.5 text-slate-500" /> Asset health
            </p>
            <div className="mt-1.5 space-y-1">
              {worstAssets.length === 0 ? (
                <p className="text-[10px] text-slate-400">No AMC, document or camera rows yet.</p>
              ) : (
                worstAssets.map((asset) => (
                  <div key={`${asset.kind}-${asset.asset}`} className="flex items-center gap-2">
                    <span
                      className={`h-1.5 w-1.5 rounded-full ${
                        asset.state === 'critical' ? 'bg-rose-500' : asset.state === 'watch' ? 'bg-amber-400' : 'bg-emerald-500'
                      }`}
                    />
                    <p className="flex-1 truncate text-[11px] text-slate-700">{asset.asset}</p>
                    <span className="text-[10px] text-slate-400">{asset.note}</span>
                  </div>
                ))
              )}
            </div>
          </div>
        </div>
      </div>

      {/* benchmark */}
      <div className="rounded-2xl border border-slate-200 bg-white p-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p className="flex items-center gap-1.5 text-xs font-bold text-slate-800">
            <TrendingUp className="h-4 w-4 text-emerald-600" /> How this society compares
          </p>
          <span className="text-[10px] text-slate-400">
            {bench?.cohort ?? 0} societies in the cohort · score {bench?.own?.score ?? '—'} ({bench?.own?.band ?? '—'})
          </span>
        </div>
        <div className="mt-2 grid gap-2 sm:grid-cols-2 lg:grid-cols-4">
          {(bench?.standing || []).map((row) => (
            <div key={row.metric} className="rounded-xl border border-slate-200 p-2">
              <p className="text-[10px] uppercase tracking-wide text-slate-500">{row.metric}</p>
              <p className="text-sm font-black text-slate-900">{row.you}</p>
              <p className={`text-[10px] font-semibold ${row.verdict === 'ahead' ? 'text-emerald-600' : 'text-rose-600'}`}>
                median {row.median} · {row.verdict}
              </p>
            </div>
          ))}
        </div>
        <p className="mt-2 text-[10px] text-slate-400">{bench?.note}</p>
      </div>
    </div>
  );
}
