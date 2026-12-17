import React, { useEffect, useMemo, useState } from 'react';
import { AlertTriangle, Radio, ShieldAlert, Siren, Video, VideoOff } from 'lucide-react';

/**
 * The tamper replay that replaces the idle flying drones on the homepage.
 *
 * OWNER 17 Dec: "site pr jaise drone fly kr raha hai uski jagah aisa kro ki ek thief Ninja
 * dress mai bhaag raha hai cctv camera ko dhak raha hai (kapre se chupa raha hai) wall pr
 * chad kr aur phir humera drone usse track kr ke alarm dena sooru kr de raha hai".
 *
 * One 22 second loop: the thief runs to the wall, climbs, throws a cloth over the camera,
 * the camera goes dark, the drone launches, locks a tracking box on him and the alarm goes
 * off. Everything is driven from one clock so the visuals and the timeline never drift.
 */

const CYCLE = 22;

interface Stop {
  t: number;
  x: number;
  y: number;
}

function walk(stops: Stop[], time: number): { x: number; y: number } {
  if (time <= stops[0].t) return { x: stops[0].x, y: stops[0].y };
  for (let i = 1; i < stops.length; i += 1) {
    const prev = stops[i - 1];
    const next = stops[i];
    if (time <= next.t) {
      const span = next.t - prev.t || 1;
      const k = (time - prev.t) / span;
      const eased = k < 0.5 ? 2 * k * k : 1 - ((-2 * k + 2) ** 2) / 2;
      return { x: prev.x + (next.x - prev.x) * eased, y: prev.y + (next.y - prev.y) * eased };
    }
  }
  const last = stops[stops.length - 1];
  return { x: last.x, y: last.y };
}

const THIEF_PATH: Stop[] = [
  { t: 0, x: 5, y: 0 },
  { t: 4.5, x: 45, y: 0 },
  { t: 6.2, x: 48.5, y: 92 },
  { t: 7.6, x: 48.5, y: 150 },
  { t: 9.8, x: 48.5, y: 150 },
  { t: 11.2, x: 50, y: 58 },
  { t: 12.6, x: 54, y: 0 },
  { t: 17.2, x: 92, y: 0 },
  { t: 20.4, x: 104, y: 0 },
  { t: CYCLE, x: 104, y: 0 },
];

const DRONE_PATH: Stop[] = [
  { t: 0, x: 94, y: 352 },
  { t: 12.4, x: 94, y: 352 },
  { t: 13.8, x: 72, y: 296 },
  { t: 15.2, x: 55, y: 262 },
  { t: 16.8, x: 66, y: 258 },
  { t: 18.6, x: 84, y: 256 },
  { t: 20.4, x: 97, y: 286 },
  { t: CYCLE, x: 97, y: 286 },
];

const CAMERA_X = 51;
const CAMERA_Y = 208;

const Ninja: React.FC<{ running: boolean; climbing: boolean }> = ({ running, climbing }) => (
  <svg viewBox="0 0 60 96" className="w-[46px] h-[76px] sm:w-[54px] sm:h-[88px] drop-shadow-[0_10px_18px_rgba(0,0,0,0.55)]">
    <g style={{ transformOrigin: '30px 60px', transform: climbing ? 'rotate(-8deg)' : 'none', transition: 'transform 0.4s' }}>
      {/* scarf tail */}
      <path d="M22 34 C10 30 4 40 2 48 C10 44 16 44 22 46 Z" fill="#111827" opacity="0.9" />
      {/* legs */}
      <g style={{ transformOrigin: '28px 70px', animation: running ? 'ninjaRun 0.42s ease-in-out infinite alternate' : 'none' }}>
        <path d="M26 64 L22 90 L16 90 L22 64 Z" fill="#0b1120" />
        <path d="M32 64 L38 88 L44 88 L36 64 Z" fill="#111827" />
        <path d="M16 90 L24 90 L24 94 L14 94 Z" fill="#1f2937" />
        <path d="M38 88 L46 88 L46 92 L36 92 Z" fill="#1f2937" />
      </g>
      {/* body */}
      <path d="M22 32 L38 32 L40 66 L20 66 Z" fill="#0b1120" />
      <path d="M22 32 L30 32 L30 66 L20 66 Z" fill="#0f172a" />
      {/* chest strap */}
      <path d="M23 38 L37 52 L37 56 L23 42 Z" fill="#1f2937" />
      {/* arms */}
      <path d="M21 34 L12 50 L16 54 L24 40 Z" fill="#0b1120" />
      <path d="M39 34 L48 44 L45 49 L37 40 Z" fill="#0b1120" />
      {/* hood */}
      <path d="M18 12 C18 2 42 2 42 12 L42 30 C42 36 18 36 18 30 Z" fill="#0b1120" />
      <path d="M20 14 C20 6 40 6 40 14 L40 22 C40 27 20 27 20 22 Z" fill="#0f172a" />
      {/* eye slit */}
      <rect x="22" y="16" width="16" height="5" rx="2.5" fill="#e2e8f0" opacity="0.92" />
      <circle cx="27" cy="18.5" r="1.6" fill="#0b1120" />
      <circle cx="33" cy="18.5" r="1.6" fill="#0b1120" />
      {/* mask knot */}
      <path d="M42 22 L50 26 L46 31 L41 27 Z" fill="#111827" />
    </g>
  </svg>
);

const Drone: React.FC = () => (
  <div className="relative w-20 h-14">
    {/* searchlight cone */}
    <div
      className="absolute left-1/2 -bottom-28 -translate-x-1/2 w-28 h-32 origin-top pointer-events-none"
      style={{
        background: 'linear-gradient(to bottom, rgba(248, 250, 252, 0.55), rgba(56, 189, 248, 0.16), transparent)',
        clipPath: 'polygon(44% 0%, 56% 0%, 100% 100%, 0% 100%)',
        animation: 'tamperLight 2.6s ease-in-out infinite',
      }}
    />
    <svg viewBox="0 0 80 56" className="w-20 h-14 relative">
      <g>
        <rect x="18" y="24" width="44" height="5" rx="2.5" fill="#1e293b" />
        <rect x="36" y="10" width="5" height="34" rx="2.5" fill="#1e293b" transform="rotate(28 38 27)" />
        <rect x="36" y="10" width="5" height="34" rx="2.5" fill="#1e293b" transform="rotate(-28 38 27)" />
        <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '20px 16px' }}>
          <rect x="8" y="14" width="24" height="3" rx="1.5" fill="#22d3ee" opacity="0.85" />
        </g>
        <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '60px 16px' }}>
          <rect x="48" y="14" width="24" height="3" rx="1.5" fill="#22d3ee" opacity="0.85" />
        </g>
        <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '20px 38px' }}>
          <rect x="8" y="36" width="24" height="3" rx="1.5" fill="#22d3ee" opacity="0.85" />
        </g>
        <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '60px 38px' }}>
          <rect x="48" y="36" width="24" height="3" rx="1.5" fill="#22d3ee" opacity="0.85" />
        </g>
        <rect x="31" y="20" width="18" height="14" rx="5" fill="#020617" stroke="#334155" />
        <circle cx="40" cy="27" r="4" fill="#0f172a" stroke="#22d3ee" strokeWidth="1.2" />
        <circle cx="40" cy="27" r="1.6" fill="#67e8f9" style={{ animation: 'tamperBlink 1.1s ease-in-out infinite' }} />
        <circle cx="33" cy="21" r="1.8" fill="#ef4444" style={{ animation: 'tamperBlink 0.7s ease-in-out infinite' }} />
        <circle cx="47" cy="21" r="1.8" fill="#10b981" style={{ animation: 'tamperBlink 0.9s ease-in-out infinite' }} />
      </g>
    </svg>
  </div>
);

const Cctv: React.FC<{ covered: boolean }> = ({ covered }) => (
  <div className="relative">
    {/* pole */}
    <div className="absolute left-1/2 -translate-x-1/2 top-6 w-2 h-16 bg-slate-700 rounded" />
    <div className="relative w-16 h-10 rounded-md bg-slate-800 border border-slate-600 shadow-lg flex items-center">
      <div className="absolute left-0 top-1/2 -translate-y-1/2 -translate-x-3 w-3 h-4 bg-slate-700 rounded-l" />
      <div className="ml-2 w-7 h-7 rounded-full bg-slate-950 border border-slate-600 flex items-center justify-center">
        <div className={`w-3 h-3 rounded-full ${covered ? 'bg-slate-700' : 'bg-cyan-400/80'}`} />
      </div>
      <div className={`ml-1 w-2 h-2 rounded-full ${covered ? 'bg-red-500' : 'bg-emerald-400'}`} style={{ animation: covered ? 'tamperBlink 0.8s ease-in-out infinite' : 'none' }} />
    </div>
    {/* the cloth */}
    <div
      className="absolute -left-3 -top-4 w-24 h-24 rounded-b-[26px] origin-top pointer-events-none"
      style={{
        background: 'linear-gradient(160deg, #cbd5e1, #94a3b8 55%, #64748b)',
        boxShadow: '0 14px 24px rgba(0,0,0,0.45)',
        clipPath: 'polygon(6% 0%, 96% 2%, 100% 84%, 62% 96%, 30% 88%, 0% 96%)',
        transform: covered ? 'translateY(0) scaleY(1)' : 'translateY(-26px) scaleY(0.35)',
        opacity: covered ? 1 : 0,
        transition: 'transform 0.55s ease, opacity 0.4s ease',
      }}
    />
  </div>
);

export const CctvTamperDroneScene: React.FC = () => {
  const [clock, setClock] = useState(0);

  useEffect(() => {
    const id = window.setInterval(() => setClock((value) => (value + 0.2) % CYCLE), 200);
    return () => window.clearInterval(id);
  }, []);

  const thief = useMemo(() => walk(THIEF_PATH, clock), [clock]);
  const drone = useMemo(() => walk(DRONE_PATH, clock), [clock]);

  const climbing = clock >= 5.6 && clock <= 11.4;
  const running = clock < 5.6 || clock > 11.4;
  const covered = clock >= 8.0;
  const droneUp = clock >= 12.4;
  const tracking = clock >= 14.6;
  const alarm = clock >= 15.0;

  const steps = [
    { at: 8.0, label: 'CCTV covered', detail: 'Camera 04 goes dark' },
    { at: 12.4, label: 'Drone launched', detail: 'Sortie auto-dispatched' },
    { at: 14.6, label: 'Subject tracked', detail: 'Thermal lock on the runner' },
    { at: 15.0, label: 'Alarm raised', detail: 'Guard cabin + committee' },
  ];

  return (
    <section id="tamper" className="relative overflow-hidden bg-slate-950 py-16 px-4 sm:px-6 border-y border-slate-800">
      <style>{`
        @keyframes ninjaRun { from { transform: rotate(-11deg); } to { transform: rotate(12deg); } }
        @keyframes tamperRotor { 0% { transform: scaleX(1); opacity: .55 } 50% { transform: scaleX(.18); opacity: .95 } 100% { transform: scaleX(1); opacity: .55 } }
        @keyframes tamperBlink { 0%,100% { opacity: .25 } 50% { opacity: 1 } }
        @keyframes tamperLight { 0%,100% { transform: rotate(-9deg) } 50% { transform: rotate(9deg) } }
        @keyframes tamperSiren { 0% { transform: scale(.6); opacity: .75 } 100% { transform: scale(2.2); opacity: 0 } }
        @keyframes tamperVignette { 0%,100% { opacity: .12 } 50% { opacity: .34 } }
        @media (prefers-reduced-motion: reduce) {
          #tamper * { animation: none !important; }
        }
      `}</style>

      <div className="max-w-6xl mx-auto">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div className="max-w-2xl">
            <span className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-red-500/10 border border-red-500/30 text-red-300 text-[11px] font-black uppercase tracking-wider">
              <ShieldAlert className="w-3.5 h-3.5" /> Live tamper response
            </span>
            <h2 className="text-2xl sm:text-4xl font-black text-white tracking-tight mt-3">
              Someone covers a camera.{' '}
              <span className="bg-gradient-to-r from-cyan-400 via-sky-400 to-emerald-400 bg-clip-text text-transparent">
                The drone is already on him.
              </span>
            </h2>
            <p className="text-slate-400 text-sm mt-2 leading-relaxed">
              A thief in a ninja suit climbs the wall and throws a cloth over the CCTV. The moment
              the feed goes dark the sortie launches by itself, locks a tracking box on the runner
              and the siren reaches the guard cabin and the committee.
            </p>
          </div>
          <div className="flex items-center gap-2 rounded-2xl border border-slate-700 bg-slate-900/70 px-4 py-3">
            <Siren className={`w-5 h-5 ${alarm ? 'text-red-400 animate-pulse' : 'text-slate-500'}`} />
            <div>
              <p className="text-[10px] font-black uppercase tracking-wider text-slate-500">Alarm state</p>
              <p className={`text-sm font-black ${alarm ? 'text-red-400' : 'text-slate-300'}`}>
                {alarm ? 'SIREN ON · 110 dB' : covered ? 'TAMPER DETECTED' : 'ALL CLEAR'}
              </p>
            </div>
          </div>
        </div>

        {/* the stage */}
        <div className="relative mt-6 h-[360px] sm:h-[430px] rounded-3xl overflow-hidden border border-slate-700 bg-gradient-to-b from-slate-950 via-slate-900 to-slate-950">
          {/* night sky */}
          <div className="absolute inset-0 bg-[radial-gradient(circle_at_20%_18%,rgba(56,189,248,0.16),transparent_45%),radial-gradient(circle_at_78%_12%,rgba(16,185,129,0.12),transparent_40%)]" />
          {[...Array(22)].map((_, i) => (
            <span
              key={i}
              className="absolute w-1 h-1 rounded-full bg-slate-200/70"
              style={{ left: `${(i * 37) % 98}%`, top: `${(i * 13) % 46}%`, opacity: 0.25 + ((i * 7) % 50) / 100 }}
            />
          ))}

          {/* distant towers */}
          <div className="absolute bottom-[54px] left-0 right-0 h-28 flex items-end gap-1 px-2 opacity-40">
            {[38, 62, 48, 80, 54, 72, 44, 88, 58, 66, 40, 76].map((h, i) => (
              <div key={i} className="flex-1 bg-slate-800 rounded-t-sm" style={{ height: `${h}%` }}>
                <div className="grid grid-cols-3 gap-0.5 p-1">
                  {[...Array(6)].map((_, k) => (
                    <span key={k} className="h-1 rounded-[1px] bg-cyan-300/30" />
                  ))}
                </div>
              </div>
            ))}
          </div>

          {/* the wall */}
          <div className="absolute right-0 top-0 bottom-[54px] w-[46%] bg-gradient-to-br from-slate-800 via-slate-850 to-slate-900 border-l-2 border-slate-700">
            <div className="absolute inset-0 opacity-25" style={{ backgroundImage: 'repeating-linear-gradient(0deg, transparent 0 22px, rgba(148,163,184,0.35) 22px 23px), repeating-linear-gradient(90deg, transparent 0 46px, rgba(148,163,184,0.3) 46px 47px)' }} />
            <div className="absolute inset-x-0 top-0 h-3 bg-slate-700/70" />
          </div>

          {/* ground */}
          <div className="absolute bottom-0 left-0 right-0 h-[54px] bg-gradient-to-b from-slate-800 to-slate-900 border-t border-slate-700">
            <div className="h-full opacity-30" style={{ backgroundImage: 'repeating-linear-gradient(90deg, rgba(148,163,184,0.5) 0 2px, transparent 2px 42px)' }} />
          </div>

          {/* camera on the wall */}
          <div className="absolute" style={{ left: `${CAMERA_X}%`, bottom: `${CAMERA_Y - 40}px` }}>
            <Cctv covered={covered} />
          </div>

          {/* the thief */}
          <div
            className="absolute z-20"
            style={{
              left: `${thief.x}%`,
              bottom: `${54 + thief.y}px`,
              transform: 'translateX(-50%)',
              transition: 'left 0.2s linear, bottom 0.2s linear',
            }}
          >
            <Ninja running={running} climbing={climbing} />
          </div>

          {/* tracking box */}
          {tracking && (
            <div
              className="absolute z-30 pointer-events-none"
              style={{
                left: `${thief.x}%`,
                bottom: `${54 + thief.y - 8}px`,
                transform: 'translateX(-50%)',
                transition: 'left 0.2s linear, bottom 0.2s linear',
              }}
            >
              <div className="relative w-[86px] h-[104px] border-2 border-red-500/90 rounded-md">
                {['-top-1 -left-1', '-top-1 -right-1', '-bottom-1 -left-1', '-bottom-1 -right-1'].map((pos) => (
                  <span key={pos} className={`absolute ${pos} w-3 h-3 border-red-400`} style={{ borderTopWidth: pos.includes('top') ? 2 : 0, borderBottomWidth: pos.includes('bottom') ? 2 : 0, borderLeftWidth: pos.includes('left') ? 2 : 0, borderRightWidth: pos.includes('right') ? 2 : 0 }} />
                ))}
                <span className="absolute -top-6 left-0 whitespace-nowrap text-[9px] font-mono font-bold bg-red-600 text-white px-1.5 py-0.5 rounded">
                  SUBJECT-01 · 98%
                </span>
              </div>
            </div>
          )}

          {/* drone */}
          <div
            className="absolute z-40"
            style={{
              left: `${drone.x}%`,
              bottom: `${drone.y}px`,
              transform: 'translateX(-50%)',
              opacity: droneUp ? 1 : 0,
              transition: 'left 0.2s linear, bottom 0.2s linear, opacity 0.4s ease',
            }}
          >
            <Drone />
            {alarm && (
              <>
                <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-10 h-10 rounded-full border-2 border-red-500/70" style={{ animation: 'tamperSiren 1.6s ease-out infinite' }} />
                <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-10 h-10 rounded-full border-2 border-red-500/50" style={{ animation: 'tamperSiren 1.6s ease-out 0.8s infinite' }} />
              </>
            )}
          </div>

          {/* camera HUD */}
          <div className="absolute top-3 left-3 flex items-center gap-2 rounded-xl bg-slate-950/80 border border-slate-700 px-3 py-2 backdrop-blur-sm">
            {covered ? <VideoOff className="w-4 h-4 text-red-400" /> : <Video className="w-4 h-4 text-emerald-400" />}
            <div>
              <p className="text-[10px] font-mono font-bold text-slate-300">CAM-04 · PERIMETER WALL</p>
              <p className={`text-[10px] font-black ${covered ? 'text-red-400' : 'text-emerald-400'}`}>
                {covered ? 'TAMPERED · FEED LOST' : 'REC · STREAMING'}
              </p>
            </div>
          </div>

          {/* drone HUD */}
          <div className={`absolute top-3 right-3 rounded-xl bg-slate-950/80 border px-3 py-2 backdrop-blur-sm transition-colors ${droneUp ? 'border-cyan-500/60' : 'border-slate-700'}`}>
            <p className="text-[10px] font-mono font-bold text-cyan-300 flex items-center gap-1.5">
              <Radio className="w-3 h-3" /> SENTINEL-01
            </p>
            <p className="text-[10px] font-mono text-slate-400 mt-0.5">
              {droneUp ? (tracking ? 'TRACKING · ALT 32m' : 'DISPATCHED · ALT 32m') : 'STANDBY · DOCK 2'}
            </p>
          </div>

          {/* alarm banner */}
          <div
            className="absolute left-1/2 -translate-x-1/2 bottom-4 z-50 transition-all duration-300"
            style={{ opacity: alarm ? 1 : 0, transform: `translateX(-50%) translateY(${alarm ? 0 : 12}px)` }}
          >
            <div className="flex items-center gap-2 rounded-full bg-red-600 px-4 py-2 shadow-[0_0_30px_rgba(239,68,68,0.55)]">
              <AlertTriangle className="w-4 h-4 text-white" style={{ animation: 'tamperBlink 0.8s ease-in-out infinite' }} />
              <span className="text-[11px] sm:text-xs font-black text-white tracking-wide">
                ALARM RAISED · CCTV TAMPERED · SUBJECT TRACKED · GUARD ALERTED
              </span>
            </div>
          </div>

          {/* red vignette while the alarm is on */}
          {alarm && (
            <div className="absolute inset-0 pointer-events-none" style={{ boxShadow: 'inset 0 0 120px 24px rgba(239,68,68,0.55)', animation: 'tamperVignette 1.4s ease-in-out infinite' }} />
          )}
        </div>

        {/* response timeline */}
        <div className="mt-4 grid grid-cols-2 lg:grid-cols-4 gap-3">
          {steps.map((step, index) => {
            const active = clock >= step.at;
            return (
              <div
                key={step.label}
                className={`rounded-2xl border p-3 transition-all duration-300 ${
                  active ? 'border-red-500/60 bg-red-500/10' : 'border-slate-700 bg-slate-900/60'
                }`}
              >
                <div className="flex items-center gap-2">
                  <span className={`w-6 h-6 rounded-lg flex items-center justify-center text-[10px] font-black ${active ? 'bg-red-600 text-white' : 'bg-slate-800 text-slate-500'}`}>
                    {index + 1}
                  </span>
                  <p className={`text-xs font-black ${active ? 'text-white' : 'text-slate-400'}`}>{step.label}</p>
                </div>
                <p className="text-[10.5px] text-slate-500 mt-1 leading-snug">{step.detail}</p>
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
};
