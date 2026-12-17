import React, { useEffect, useRef, useState } from 'react';
import { AlertTriangle, Bell, Camera, CheckCircle2, FileVideo, Radio, ShieldAlert, Siren, Volume2, VolumeX } from 'lucide-react';

/**
 * The CCTV-tamper film on the homepage.
 *
 * OWNER 17 Dec, third pass: "ye ninza real human km aisa lg raha hai ek image drag h raha hai arey
 * bhai muje videoo chaiye real wala tum image aage peeche upar neeche move kr rahe ho". So the whole
 * thing is now a real rendered film (/tamper-film.mp4) shot on a real society at night: a masked man
 * runs along the compound wall, a gloved hand throws a cloth over the CCTV lens, and then the drone
 * arrives with its spotlight and locks on. Nothing in the stage is a picture being slid around any
 * more - the HUD panels, the alarm banner and the response timeline are the only overlays, and they
 * follow the film's own clock.
 */

const FILM = '/tamper-film.mp4';
const SOUND_KEY = 'smarta-tamper-sound';
const POSTER = '/tamper-poster.jpg';

/** Cue points in seconds, matched to the edit of the film. */
const CUE = {
  covered: 12.0,
  droneUp: 13.6,
  tracking: 15.2,
  alarm: 15.8,
};

export const CctvTamperDroneScene: React.FC = () => {
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const stageRef = useRef<HTMLDivElement | null>(null);
  const [time, setTime] = useState(0);
  const [ready, setReady] = useState(false);
  // the rotor sound is part of the film itself, so it stays in sync; browsers only allow it after
  // the visitor turns it on (or taps the footage), and we remember that choice.
  const [sound, setSound] = useState(false);

  useEffect(() => {
    try {
      setSound(localStorage.getItem(SOUND_KEY) === 'on');
    } catch {
      /* private mode */
    }
  }, []);

  // only fetch the film when the stage is close to the viewport, and keep it playing while it is
  const [inView, setInView] = useState(false);

  useEffect(() => {
    const stage = stageRef.current;
    const video = videoRef.current;
    if (!stage || !video) return;
    if (typeof IntersectionObserver === 'undefined') {
      video.src = FILM;
      setInView(true);
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries.some((entry) => entry.isIntersecting);
        setInView(visible);
        if (visible && !video.src) video.src = FILM;
      },
      { rootMargin: '220px 0px', threshold: 0.05 },
    );
    observer.observe(stage);
    return () => observer.disconnect();
  }, []);

  /**
   * Playback + rotor sound. Chrome pauses an autoplaying video the moment it is unmuted, so the
   * unmute path retries once on a short delay and only keeps "sound on" if the film really plays.
   */
  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    video.muted = !sound;
    if (!inView) {
      if (!video.paused) video.pause();
      return;
    }
    if (!video.src) video.src = FILM;
    let cancelled = false;
    const start = (attempt: number) => {
      video.play().catch(() => {
        if (cancelled) return;
        if (attempt < 3) {
          window.setTimeout(() => !cancelled && start(attempt + 1), 180 * (attempt + 1));
        } else if (!video.muted) {
          video.muted = true;
          setSound(false);
          void video.play().catch(() => undefined);
        }
      });
    };
    start(0);
    return () => {
      cancelled = true;
    };
  }, [inView, sound, ready]);

  const enableSound = () => {
    const video = videoRef.current;
    if (video) video.muted = false;
    setSound(true);
    try {
      localStorage.setItem(SOUND_KEY, 'on');
    } catch {
      /* private mode */
    }
  };

  const toggleSound = () => {
    if (sound) {
      setSound(false);
      try {
        localStorage.setItem(SOUND_KEY, 'off');
      } catch {
        /* private mode */
      }
    } else {
      enableSound();
    }
  };
  const covered = time >= CUE.covered;
  const droneUp = time >= CUE.droneUp;
  const tracking = time >= CUE.tracking;
  const alarm = time >= CUE.alarm;

  const steps = [
    { at: CUE.covered, label: 'CCTV covered', detail: 'Camera 04 goes dark at 02:14' },
    { at: CUE.droneUp, label: 'Drone launched', detail: 'Sortie airborne in 4 seconds' },
    { at: CUE.tracking, label: 'Subject tracked', detail: 'Thermal lock on the runner' },
    { at: CUE.alarm, label: 'Alarm raised', detail: 'Guard cabin, committee, siren' },
  ];

  const outcomes = [
    { icon: Camera, title: 'A covered camera is not a blind spot', body: 'The tamper is detected the second the feed dies, and the drone is already above the wall.' },
    { icon: FileVideo, title: 'Evidence, not guesswork', body: 'The tracking clip and the still frame land in the incident file, so the FIR has proof.' },
    { icon: Bell, title: 'The alarm reaches people', body: 'Guard cabin siren, committee phones and the guard on patrol, not a message in a group.' },
  ];

  return (
    <section id="tamper" className="relative overflow-hidden bg-slate-950 py-16 px-4 sm:px-6 border-y border-slate-800">
      <style>{`
        @keyframes tamperBlink { 0%,100% { opacity: .25 } 50% { opacity: 1 } }
        @keyframes tamperVignette { 0%,100% { opacity: .1 } 50% { opacity: .32 } }
        @keyframes tamperSiren { 0% { transform: scale(.6); opacity: .75 } 100% { transform: scale(2.2); opacity: 0 } }
        @media (prefers-reduced-motion: reduce) { #tamper .tamper-pulse { animation: none !important; } }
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
              A masked man runs along the compound wall, a gloved hand throws a cloth over the CCTV
              lens, the feed dies. The sortie launches by itself, locks on the runner and the siren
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
        <div
          ref={stageRef}
          className="relative mt-6 h-[260px] sm:h-[420px] lg:h-[500px] rounded-3xl overflow-hidden border border-slate-700 bg-slate-900 shadow-[0_30px_80px_rgba(0,0,0,0.55)]"
        >
          <video
            ref={videoRef}
            poster={POSTER}
            muted={!sound}
            loop
            playsInline
            preload="none"
            onLoadedData={() => setReady(true)}
            onClick={() => {
              if (!sound) enableSound();
            }}
            onTimeUpdate={(event) => setTime(event.currentTarget.currentTime)}
            className="absolute inset-0 w-full h-full object-cover"
            aria-label="CCTV footage of a thief covering the camera and the drone tracking him"
          />

          {/* screen treatment: slight vignette so the HUD reads over the footage */}
          <div className="absolute inset-0 pointer-events-none bg-gradient-to-t from-slate-950/60 via-transparent to-slate-950/40" />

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

          {/* rotor sound: part of the film's own audio track */}
          <button
            type="button"
            onClick={toggleSound}
            className={`absolute bottom-3 left-3 z-30 flex items-center gap-1.5 rounded-full border px-2.5 py-1.5 backdrop-blur-sm transition-colors ${
              sound
                ? 'border-cyan-400/60 bg-cyan-500/20 text-cyan-200'
                : 'border-slate-600 bg-slate-950/80 text-slate-300 hover:border-cyan-400/60'
            }`}
            aria-pressed={sound}
            aria-label={sound ? 'Turn the rotor sound off' : 'Turn the rotor sound on'}
          >
            {sound ? <Volume2 className="w-3.5 h-3.5" /> : <VolumeX className="w-3.5 h-3.5" />}
            <span className="text-[10px] font-black tracking-wide">
              {sound ? 'ROTOR SOUND ON' : 'TAP FOR SOUND'}
            </span>
          </button>

          {tracking && (
            <div className="absolute top-16 right-3 rounded-lg bg-emerald-500/15 border border-emerald-400/50 px-2.5 py-1.5 backdrop-blur-sm">
              <p className="text-[9.5px] font-mono font-bold text-emerald-300 flex items-center gap-1">
                <CheckCircle2 className="w-3 h-3" /> CLIP SAVED · INC-0417
              </p>
            </div>
          )}

          {/* alarm banner */}
          <div
            className="absolute left-1/2 -translate-x-1/2 bottom-3 sm:bottom-4 z-10 pointer-events-none transition-all duration-300"
            style={{ opacity: alarm ? 1 : 0, transform: `translateX(-50%) translateY(${alarm ? 0 : 12}px)` }}
          >
            <div className="flex items-center gap-2 rounded-full bg-red-600 px-3 sm:px-4 py-2 shadow-[0_0_30px_rgba(239,68,68,0.55)]">
              <AlertTriangle className="w-4 h-4 text-white tamper-pulse" style={{ animation: 'tamperBlink 0.8s ease-in-out infinite' }} />
              <span className="text-[9.5px] sm:text-xs font-black text-white tracking-wide">
                ALARM RAISED · CCTV TAMPERED · SUBJECT TRACKED · GUARD ALERTED
              </span>
            </div>
          </div>

          {alarm && (
            <div className="absolute inset-0 pointer-events-none tamper-pulse" style={{ boxShadow: 'inset 0 0 130px 26px rgba(239,68,68,0.5)', animation: 'tamperVignette 1.4s ease-in-out infinite' }} />
          )}

          {!ready && (
            <div className="absolute inset-0 flex items-center justify-center bg-slate-950/40">
              <p className="text-[11px] font-mono text-slate-400">loading footage…</p>
            </div>
          )}
        </div>

        {/* response timeline */}
        <div className="mt-4 grid grid-cols-2 lg:grid-cols-4 gap-3">
          {steps.map((step, index) => {
            const active = time >= step.at;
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
