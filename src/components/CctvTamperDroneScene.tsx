import React, { useEffect, useMemo, useState } from 'react';
import { AlertTriangle, Bell, Camera, CheckCircle2, FileVideo, Radio, ShieldAlert, Siren } from 'lucide-react';

/**
 * The tamper replay on the homepage.
 *
 * OWNER 17 Dec: "site pr jaise drone fly kr raha hai uski jagah aisa kro ki ek thief Ninja dress
 * mai bhaag raha hai cctv camera ko dhak raha hai (kapre se chupa raha hai) wall pr chad kr aur
 * phir humera drone usse track kr ke alarm dena sooru kr de raha hai" and then "real building
 * rkho bhai real society dikhe ... ninza tho gayab hi ho gaya background se, make it real so
 * user understand from this video itself why they need our software".
 *
 * So the backdrop is a real society at night, the thief is lit and framed so he never disappears
 * into the dark, and the strip under the film says what the society actually got out of it.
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

/** y is height above the pavement in stage pixels. */
const THIEF_PATH: Stop[] = [
  { t: 0, x: 4, y: 0 },
  { t: 4.2, x: 50, y: 0 },
  { t: 5.6, x: 51.8, y: 34 },
  { t: 7.0, x: 51.8, y: 72 },
  { t: 9.6, x: 51.8, y: 72 },
  { t: 10.8, x: 53.5, y: 34 },
  { t: 12.0, x: 60, y: 0 },
  { t: 17.0, x: 94, y: 0 },
  { t: 20.2, x: 106, y: 0 },
  { t: CYCLE, x: 106, y: 0 },
];

const DRONE_PATH: Stop[] = [
  { t: 0, x: 92, y: 372 },
  { t: 12.2, x: 92, y: 372 },
  { t: 13.6, x: 74, y: 316 },
  { t: 15.0, x: 58, y: 286 },
  { t: 16.8, x: 68, y: 282 },
  { t: 18.6, x: 86, y: 280 },
  { t: 20.2, x: 99, y: 306 },
  { t: CYCLE, x: 99, y: 306 },
];

const POLE_X = 58;
const PAVEMENT = 88;

/** A real-looking security camera on a pole: sunshield, IR ring, bracket, live LED. */
const CctvCamera: React.FC<{ covered: boolean }> = ({ covered }) => (
  <div className="relative w-[74px] h-[54px]">
    <div className="absolute left-2 top-1 w-[52px] h-[26px] rounded-[7px] bg-gradient-to-b from-slate-300 to-slate-500 shadow-[0_6px_14px_rgba(0,0,0,0.55)] border border-slate-400/70">
      <div className="absolute inset-x-0 top-0 h-2 rounded-t-[7px] bg-gradient-to-b from-white/70 to-transparent" />
      <div className="absolute right-1.5 top-1/2 -translate-y-1/2 w-6 h-6 rounded-full bg-slate-900 border-2 border-slate-700 flex items-center justify-center">
        <div className={`w-3 h-3 rounded-full ${covered ? 'bg-slate-800' : 'bg-sky-300'}`} />
        {!covered && <div className="absolute w-3 h-3 rounded-full bg-sky-200/80 blur-[3px]" />}
      </div>
      <div className={`absolute left-2 top-1.5 w-1.5 h-1.5 rounded-full ${covered ? 'bg-red-500' : 'bg-emerald-400'}`} />
    </div>
    <div className="absolute left-7 top-[26px] w-2 h-3 bg-slate-500" />
    <div className="absolute left-3 top-[36px] w-9 h-[3px] rounded bg-slate-600" />
    {/* IR glow on the wall */}
    {!covered && <div className="absolute right-0 top-2 w-16 h-10 rounded-full bg-sky-300/15 blur-md" />}
    {/* the cloth the thief throws over it */}
    <div
      className="absolute -left-2 -top-5 w-[86px] h-[74px] origin-top"
      style={{
        background: 'linear-gradient(150deg, #e2e8f0 0%, #cbd5e1 38%, #94a3b8 72%, #64748b 100%)',
        boxShadow: '0 18px 26px rgba(0,0,0,0.55)',
        clipPath: 'polygon(8% 0%, 94% 3%, 100% 74%, 72% 92%, 44% 80%, 18% 96%, 0% 78%)',
        transform: covered ? 'translateY(0) scaleY(1)' : 'translateY(-34px) scaleY(0.28)',
        opacity: covered ? 1 : 0,
        transition: 'transform 0.55s ease, opacity 0.4s ease',
      }}
    >
      <div className="absolute inset-0 opacity-30" style={{ backgroundImage: 'repeating-linear-gradient(115deg, transparent 0 7px, rgba(71,85,105,0.5) 7px 9px)' }} />
    </div>
  </div>
);

/**
 * The thief, as a real photograph rather than a drawing.
 *
 * OWNER 17 Dec: "ninza cartoonist lg raha hai ninja ko v real human bnao". Three photoreal poses
 * were shot on a green screen and cut out here: running, climbing and reaching up to cover the
 * camera. The figure is mirrored for the direction of travel and gets a soft ground shadow.
 */
type ThiefPose = 'run' | 'climb' | 'cover';

const THIEF_SPRITE: Record<ThiefPose, string> = {
  run: '/thief-run.png',
  climb: '/thief-climb.png',
  cover: '/thief-cover.png',
};

const Ninja: React.FC<{ pose: ThiefPose; mirror: boolean }> = ({ pose, mirror }) => (
  <div style={{ animation: pose === 'run' ? 'thiefStride 0.34s ease-in-out infinite alternate' : 'none' }}>
    <img
      src={THIEF_SPRITE[pose]}
      alt="Intruder"
      draggable={false}
      className="select-none h-[112px] sm:h-[138px] w-auto drop-shadow-[0_14px_18px_rgba(0,0,0,0.8)]"
      style={{
        transform: `scaleX(${mirror ? -1 : 1})`,
        filter: 'brightness(1.14) contrast(1.06) saturate(0.96)',
      }}
    />
  </div>
);

const Drone: React.FC = () => (
  <div className="relative w-24 h-16">
    <div
      className="absolute left-1/2 -bottom-32 -translate-x-1/2 w-32 h-36 origin-top pointer-events-none"
      style={{
        background: 'linear-gradient(to bottom, rgba(248, 250, 252, 0.6), rgba(56, 189, 248, 0.18), transparent)',
        clipPath: 'polygon(43% 0%, 57% 0%, 100% 100%, 0% 100%)',
        animation: 'tamperLight 2.6s ease-in-out infinite',
      }}
    />
    <svg viewBox="0 0 96 64" className="w-24 h-16 relative drop-shadow-[0_10px_16px_rgba(0,0,0,0.6)]">
      <rect x="20" y="28" width="56" height="6" rx="3" fill="#1e293b" stroke="#334155" />
      <rect x="44" y="10" width="6" height="42" rx="3" fill="#1e293b" transform="rotate(26 47 31)" />
      <rect x="44" y="10" width="6" height="42" rx="3" fill="#1e293b" transform="rotate(-26 47 31)" />
      <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '24px 18px' }}>
        <rect x="8" y="16" width="32" height="3.5" rx="1.75" fill="#22d3ee" opacity="0.9" />
      </g>
      <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '72px 18px' }}>
        <rect x="56" y="16" width="32" height="3.5" rx="1.75" fill="#22d3ee" opacity="0.9" />
      </g>
      <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '24px 44px' }}>
        <rect x="8" y="42" width="32" height="3.5" rx="1.75" fill="#22d3ee" opacity="0.9" />
      </g>
      <g style={{ animation: 'tamperRotor 0.09s linear infinite', transformOrigin: '72px 44px' }}>
        <rect x="56" y="42" width="32" height="3.5" rx="1.75" fill="#22d3ee" opacity="0.9" />
      </g>
      <rect x="37" y="23" width="22" height="17" rx="6" fill="#020617" stroke="#475569" />
      <circle cx="48" cy="31" r="5" fill="#0f172a" stroke="#22d3ee" strokeWidth="1.4" />
      <circle cx="48" cy="31" r="2" fill="#67e8f9" style={{ animation: 'tamperBlink 1.1s ease-in-out infinite' }} />
      <circle cx="39" cy="24" r="2.2" fill="#ef4444" style={{ animation: 'tamperBlink 0.7s ease-in-out infinite' }} />
      <circle cx="57" cy="24" r="2.2" fill="#10b981" style={{ animation: 'tamperBlink 0.9s ease-in-out infinite' }} />
    </svg>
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

  const climbing = clock >= 5.2 && clock <= 12.1;
  const covering = clock >= 6.9 && clock <= 9.9;
  const pose: ThiefPose = covering ? 'cover' : climbing ? 'climb' : 'run';
  const covered = clock >= 7.8;
  const droneUp = clock >= 12.2;
  const tracking = clock >= 14.4;
  const alarm = clock >= 14.8;

  const steps = [
    { at: 7.8, label: 'CCTV covered', detail: 'Camera 04 goes dark at 02:14' },
    { at: 12.2, label: 'Drone launched', detail: 'Sortie airborne in 4 seconds' },
    { at: 14.4, label: 'Subject tracked', detail: 'Thermal lock on the runner' },
    { at: 14.8, label: 'Alarm raised', detail: 'Guard cabin, committee, siren' },
  ];

  const outcomes = [
    { icon: Camera, title: 'A covered camera is not a blind spot', body: 'The tamper is detected the second the feed dies, and the drone is already above the wall.' },
    { icon: FileVideo, title: 'Evidence, not guesswork', body: 'The tracking clip and the still frame land in the incident file, so the FIR has proof.' },
    { icon: Bell, title: 'The alarm reaches people', body: 'Guard cabin siren, committee phones and the guard on patrol, not a message in a group.' },
  ];

  return (
    <section id="tamper" className="relative overflow-hidden bg-slate-950 py-16 px-4 sm:px-6 border-y border-slate-800">
      <style>{`
        @keyframes thiefStride { from { transform: translateY(0) } to { transform: translateY(-3px) } }
        @keyframes tamperRotor { 0% { transform: scaleX(1); opacity: .55 } 50% { transform: scaleX(.18); opacity: .95 } 100% { transform: scaleX(1); opacity: .55 } }
        @keyframes tamperBlink { 0%,100% { opacity: .25 } 50% { opacity: 1 } }
        @keyframes tamperLight { 0%,100% { transform: rotate(-9deg) } 50% { transform: rotate(9deg) } }
        @keyframes tamperSiren { 0% { transform: scale(.6); opacity: .75 } 100% { transform: scale(2.2); opacity: 0 } }
        @keyframes tamperVignette { 0%,100% { opacity: .1 } 50% { opacity: .3 } }
        @media (prefers-reduced-motion: reduce) { #tamper * { animation: none !important; } }
      `}</style>

      <div className="max-w-6xl mx-auto">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div className="max-w-2xl">
            <span className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-red-500/10 border border-red-500/30 text-red-300 text-[11px] font-black uppercase tracking-wider">
              <ShieldAlert className="w-3.5 h-3.5" /> Tonight, in a real society
            </span>
            <h2 className="text-2xl sm:text-4xl font-black text-white tracking-tight mt-3">
              He covered the camera.{' '}
              <span className="bg-gradient-to-r from-cyan-400 via-sky-400 to-emerald-400 bg-clip-text text-transparent">
                The drone still filmed him.
              </span>
            </h2>
            <p className="text-slate-400 text-sm mt-2 leading-relaxed">
              A thief in a ninja suit climbs the compound wall at the camera pole and throws a cloth over the CCTV.
              The feed dies, the sortie launches by itself, locks on the runner and the siren
              reaches the guard cabin before he is over the wall.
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

        {/* the film */}
        <div className="relative mt-6 h-[380px] sm:h-[460px] rounded-3xl overflow-hidden border border-slate-700 shadow-[0_30px_80px_rgba(0,0,0,0.55)]">
          {/* real society at night */}
          <img
            src="/society-night.jpg"
            alt="Society at night"
            className="absolute inset-0 w-full h-full object-cover"
            style={{ filter: 'brightness(1.32) saturate(1.06) contrast(1.04)' }}
          />
          {/* warm lamp glow behind the action so the runner is never lost in the dark */}
          <div className="absolute inset-0" style={{ background: 'radial-gradient(ellipse 46% 62% at 58% 62%, rgba(255,214,170,0.28), transparent 70%)' }} />
          <div className="absolute inset-0 bg-gradient-to-t from-slate-950/70 via-transparent to-slate-950/45" />

          {/* the pole the camera sits on */}
          <div
            className="absolute w-[7px] rounded-t-sm bg-gradient-to-b from-slate-400 via-slate-500 to-slate-600 shadow-[0_0_12px_rgba(0,0,0,0.5)]"
            style={{ left: `${POLE_X}%`, bottom: `${PAVEMENT - 4}px`, height: `${330 - PAVEMENT}px`, transform: 'translateX(-50%)' }}
          />
          <div
            className="absolute w-[26px] h-[6px] rounded bg-slate-700"
            style={{ left: `${POLE_X}%`, bottom: `${PAVEMENT - 10}px`, transform: 'translateX(-50%)' }}
          />

          {/* camera head */}
          <div className="absolute z-20" style={{ left: `${POLE_X - 4}%`, bottom: '292px' }}>
            <CctvCamera covered={covered} />
          </div>

          {/* ground shadow under the runner */}
          <div
            className="absolute z-10 rounded-full bg-black/55 blur-[6px]"
            style={{
              left: `${thief.x}%`,
              bottom: `${PAVEMENT - 6}px`,
              width: '58px',
              height: '12px',
              transform: 'translateX(-50%)',
              transition: 'left 0.2s linear',
              opacity: thief.y > 20 ? 0.2 : 0.65,
            }}
          />

          {/* the thief */}
          <div
            className="absolute z-30"
            style={{
              left: `${thief.x}%`,
              bottom: `${PAVEMENT + thief.y}px`,
              transform: 'translateX(-50%)',
              transition: 'left 0.2s linear, bottom 0.2s linear',
            }}
          >
            <Ninja pose={pose} mirror={pose === 'run'} />
          </div>

          {/* tracking box */}
          {tracking && (
            <div
              className="absolute z-40 pointer-events-none"
              style={{
                left: `${thief.x}%`,
                bottom: `${PAVEMENT + thief.y - 6}px`,
                transform: 'translateX(-50%)',
                transition: 'left 0.2s linear, bottom 0.2s linear',
              }}
            >
              <div className="relative w-[108px] h-[152px] border-2 border-red-500 rounded-md shadow-[0_0_18px_rgba(239,68,68,0.55)]">
                {['-top-1 -left-1', '-top-1 -right-1', '-bottom-1 -left-1', '-bottom-1 -right-1'].map((pos) => (
                  <span
                    key={pos}
                    className={`absolute ${pos} w-4 h-4 border-red-400`}
                    style={{
                      borderTopWidth: pos.includes('top') ? 3 : 0,
                      borderBottomWidth: pos.includes('bottom') ? 3 : 0,
                      borderLeftWidth: pos.includes('left') ? 3 : 0,
                      borderRightWidth: pos.includes('right') ? 3 : 0,
                    }}
                  />
                ))}
                <span className="absolute -top-7 left-0 whitespace-nowrap text-[10px] font-mono font-black bg-red-600 text-white px-2 py-0.5 rounded shadow">
                  SUBJECT-01 · 98%
                </span>
              </div>
            </div>
          )}

          {/* drone */}
          <div
            className="absolute z-50"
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
                <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-12 h-12 rounded-full border-2 border-red-500/70" style={{ animation: 'tamperSiren 1.6s ease-out infinite' }} />
                <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-12 h-12 rounded-full border-2 border-red-500/50" style={{ animation: 'tamperSiren 1.6s ease-out 0.8s infinite' }} />
              </>
            )}
          </div>

          {/* camera HUD */}
          <div className="absolute top-3 left-3 flex items-center gap-2 rounded-xl bg-slate-950/80 border border-slate-700 px-3 py-2 backdrop-blur-sm">
            <Camera className={`w-4 h-4 ${covered ? 'text-red-400' : 'text-emerald-400'}`} />
            <div>
              <p className="text-[10px] font-mono font-bold text-slate-300">CAM-04 · COMPOUND WALL</p>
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

          {/* evidence chip once the clip is in the file */}
          {tracking && (
            <div className="absolute top-16 right-3 rounded-lg bg-emerald-500/15 border border-emerald-400/50 px-2.5 py-1.5 backdrop-blur-sm">
              <p className="text-[9.5px] font-mono font-bold text-emerald-300 flex items-center gap-1">
                <CheckCircle2 className="w-3 h-3" /> CLIP SAVED · INC-0417
              </p>
            </div>
          )}

          {/* alarm banner */}
          <div
            className="absolute left-1/2 -translate-x-1/2 bottom-4 z-50 transition-all duration-300"
            style={{ opacity: alarm ? 1 : 0, transform: `translateX(-50%) translateY(${alarm ? 0 : 12}px)` }}
          >
            <div className="flex items-center gap-2 rounded-full bg-red-600 px-4 py-2 shadow-[0_0_30px_rgba(239,68,68,0.55)]">
              <AlertTriangle className="w-4 h-4 text-white" style={{ animation: 'tamperBlink 0.8s ease-in-out infinite' }} />
              <span className="text-[10.5px] sm:text-xs font-black text-white tracking-wide">
                ALARM RAISED · CCTV TAMPERED · SUBJECT TRACKED · GUARD ALERTED
              </span>
            </div>
          </div>

          {alarm && (
            <div className="absolute inset-0 pointer-events-none" style={{ boxShadow: 'inset 0 0 130px 26px rgba(239,68,68,0.5)', animation: 'tamperVignette 1.4s ease-in-out infinite' }} />
          )}
        </div>

        {/* response timeline */}
        <div className="mt-4 grid grid-cols-2 lg:grid-cols-4 gap-3">
          {steps.map((step, index) => {
            const active = clock >= step.at;
            return (
              <div
                key={step.label}
                className={`rounded-2xl border p-3 transition-all duration-300 ${active ? 'border-red-500/60 bg-red-500/10' : 'border-slate-700 bg-slate-900/60'}`}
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

        {/* why this matters */}
        <div className="mt-4 grid md:grid-cols-3 gap-3">
          {outcomes.map((item) => (
            <div key={item.title} className="rounded-2xl border border-slate-700 bg-slate-900/60 p-4">
              <item.icon className="w-5 h-5 text-cyan-300" />
              <p className="text-sm font-black text-white mt-2 leading-snug">{item.title}</p>
              <p className="text-[11.5px] text-slate-400 mt-1 leading-relaxed">{item.body}</p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
};
