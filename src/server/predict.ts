import crypto from 'node:crypto';
import { executeSql, querySql } from './db.js';

/**
 * Prediction, from the readings the society already sends.
 *
 * A level sensor that only shows "62%" is a gauge. The same reading, kept as a series, answers the
 * question the committee actually asks: kitna paani bacha hai, refill kab chahiye, pump dry chala kya.
 *
 * Three honest predictions, each with the arithmetic shown:
 *   1. Water: litres per hour from the samples, hours to the reserve line, next refill time.
 *   2. Pump: a running pump with a falling tank is a dry run, which burns the motor.
 *   3. AMC and cameras: a health score per asset from real due dates and heartbeats.
 *
 * No sample history means no prediction. The module says "not enough readings yet" rather than
 * showing an invented trend, and it starts collecting from the first sensor ping after this build.
 */

export async function ensurePredictLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS water_level_samples (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      tank_id TEXT DEFAULT '',
      level_pct REAL NOT NULL,
      litres REAL DEFAULT 0,
      pump_running INTEGER DEFAULT 0,
      created_at TEXT
    )
  `);
  await executeSql(
    `CREATE INDEX IF NOT EXISTS idx_water_samples_society ON water_level_samples(society_id, created_at)`
  );
}

/** Called on every water sensor ping, so history exists from now on. */
export async function recordLevel(input: {
  societyId: string;
  tankId?: string;
  levelPct: number;
  litres?: number;
  pumpRunning?: boolean;
}): Promise<void> {
  await ensurePredictLayer();
  await executeSql(
    `INSERT INTO water_level_samples (id, society_id, tank_id, level_pct, litres, pump_running, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
    [
      `wls_${crypto.randomBytes(6).toString('hex')}`,
      input.societyId,
      String(input.tankId || ''),
      Math.max(0, Math.min(100, Number(input.levelPct) || 0)),
      Number(input.litres || 0),
      input.pumpRunning ? 1 : 0,
      new Date().toISOString(),
    ]
  );
  // Keep the series bounded; a year of five minute readings is more than any prediction needs.
  await executeSql(
    `DELETE FROM water_level_samples WHERE society_id = ? AND created_at < ?`,
    [input.societyId, new Date(Date.now() - 60 * 86400000).toISOString()]
  );
}

export interface WaterForecast {
  tank: string;
  capacity_litres: number;
  current_litres: number;
  level_pct: number;
  samples: number;
  window_hours: number;
  litres_per_hour: number;
  hours_to_reserve: number | null;
  refill_by: string | null;
  verdict: 'refill_now' | 'refill_soon' | 'comfortable' | 'not_enough_data';
  note: string;
}

const RESERVE_PCT = 20;

/**
 * A least squares slope over the last window is more honest than "first minus last", because one bad
 * reading cannot swing the whole forecast.
 */
export async function waterForecast(societyId: string, windowHours = 12): Promise<WaterForecast[]> {
  await ensurePredictLayer();
  const tanks = (await querySql(`SELECT * FROM water_tanks WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const since = new Date(Date.now() - windowHours * 3600 * 1000).toISOString();
  const out: WaterForecast[] = [];
  for (const tank of tanks) {
    let samples = (await querySql(
      `SELECT level_pct, litres, created_at FROM water_level_samples
       WHERE society_id = ? AND tank_id = ? AND created_at >= ? ORDER BY created_at`,
      [societyId, String(tank.id || ''), since]
    )) as unknown as Record<string, any>[];
    if (samples.length < 3) {
      // One level sensor per society is the common Indian install, so a tank without its own sensor
      // still gets a forecast from the society's series rather than a blank card.
      samples = (await querySql(
        `SELECT level_pct, litres, created_at FROM water_level_samples
         WHERE society_id = ? AND created_at >= ? ORDER BY created_at`,
        [societyId, since]
      )) as unknown as Record<string, any>[];
    }
    const capacity = Number(tank.capacity_litres || 0);
    const current = Number(tank.current_litres || 0);
    const level = Number(tank.level_percentage || 0);
    if (samples.length < 3) {
      out.push({
        tank: String(tank.name || 'Tank'),
        capacity_litres: capacity,
        current_litres: current,
        level_pct: level,
        samples: samples.length,
        window_hours: windowHours,
        litres_per_hour: 0,
        hours_to_reserve: null,
        refill_by: null,
        verdict: 'not_enough_data',
        note: `Sirf ${samples.length} reading mili hai. 3 readings ke baad forecast aayega.`,
      });
      continue;
    }
    const base = new Date(String(samples[0].created_at)).getTime();
    const points = samples.map((row) => ({
      x: (new Date(String(row.created_at)).getTime() - base) / 3600000,
      y: Number(row.level_pct || 0),
    }));
    const n = points.length;
    const sumX = points.reduce((sum, p) => sum + p.x, 0);
    const sumY = points.reduce((sum, p) => sum + p.y, 0);
    const sumXY = points.reduce((sum, p) => sum + p.x * p.y, 0);
    const sumXX = points.reduce((sum, p) => sum + p.x * p.x, 0);
    const denom = n * sumXX - sumX * sumX;
    const spanHours = points[n - 1].x - points[0].x;
    // Readings seconds apart say nothing about a daily trend: the slope explodes and the forecast
    // becomes nonsense. A forecast needs at least a 12 minute window, and a drain rate is capped at
    // one full tank per hour because nothing physical empties faster than that.
    if (spanHours < 0.2) {
      out.push({
        tank: String(tank.name || 'Tank'),
        capacity_litres: capacity,
        current_litres: current,
        level_pct: level,
        samples: samples.length,
        window_hours: windowHours,
        litres_per_hour: 0,
        hours_to_reserve: null,
        refill_by: null,
        verdict: 'not_enough_data',
        note: 'Readings bahut paas paas hain. 12 minute se zyada ka gap chahiye, phir forecast aayega.',
      });
      continue;
    }
    const rawSlope = denom === 0 ? 0 : (n * sumXY - sumX * sumY) / denom;
    const slopePctPerHour = Math.max(-100, Math.min(100, rawSlope));
    const litresPerHour = Math.round((slopePctPerHour * capacity) / 100);
    const falling = slopePctPerHour < -0.05;
    const hoursToReserve = falling
      ? Math.max(0, Math.min(72, Math.round(((level - RESERVE_PCT) / -slopePctPerHour) * 10) / 10))
      : null;
    const refillBy = hoursToReserve !== null ? new Date(Date.now() + hoursToReserve * 3600 * 1000).toISOString() : null;
    const verdict: WaterForecast['verdict'] =
      level <= RESERVE_PCT ? 'refill_now' : hoursToReserve !== null && hoursToReserve <= 6 ? 'refill_soon' : 'comfortable';
    out.push({
      tank: String(tank.name || 'Tank'),
      capacity_litres: capacity,
      current_litres: current,
      level_pct: level,
      samples: samples.length,
      window_hours: windowHours,
      litres_per_hour: litresPerHour,
      hours_to_reserve: hoursToReserve,
      refill_by: refillBy,
      verdict,
      note:
        verdict === 'refill_now'
          ? 'Reserve line se neeche hai. Tanker ya borewell abhi chahiye.'
          : verdict === 'refill_soon'
            ? `Girne ki raftaar ${Math.abs(litresPerHour)} litre/ghanta hai, ${hoursToReserve} ghante me reserve line par aayega.`
            : falling
              ? `Stable consumption, ${hoursToReserve ?? '-'} ghante ka buffer hai.`
              : 'Level gir nahi raha, ya pump bhar raha hai.',
    });
  }
  return out;
}

export interface PumpCheck {
  pump: string;
  state: string;
  dry_run: boolean;
  reason: string;
  action: string;
}

/**
 * A running pump with a tank that is not filling is the classic dry run. The motor burns out and
 * nobody notices until the water stops, so this is worth an alarm rather than a chart.
 */
export async function pumpChecks(societyId: string): Promise<PumpCheck[]> {
  const pumps = (await querySql(`SELECT * FROM water_pumps WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const out: PumpCheck[] = [];
  for (const pump of pumps) {
    const running = String(pump.state || '').toUpperCase() === 'RUNNING';
    const samples = (await querySql(
      `SELECT level_pct, created_at FROM water_level_samples WHERE society_id = ? AND created_at >= ? ORDER BY created_at`,
      [societyId, since]
    )) as unknown as Record<string, any>[];
    const first = samples[0];
    const last = samples[samples.length - 1];
    const rise = first && last ? Number(last.level_pct) - Number(first.level_pct) : 0;
    const dry = running && samples.length >= 2 && rise <= 0;
    out.push({
      pump: String(pump.name || 'Pump'),
      state: running ? 'RUNNING' : 'IDLE',
      dry_run: dry,
      reason: dry
        ? `Pump chal raha hai par tank ${Math.round(rise * 10) / 10}% hi badha pichhle ek ghante me.`
        : running
          ? `Pump chal raha hai aur level ${Math.round(rise * 10) / 10}% badha.`
          : 'Pump idle hai.',
      action: dry ? 'Pump band karo aur priming ya suction line check karo.' : '',
    });
  }
  return out;
}

export interface AssetHealth {
  asset: string;
  kind: string;
  due_on: string;
  days_left: number;
  score: number;
  state: 'ok' | 'watch' | 'critical';
  note: string;
}

/**
 * One number per asset so the committee sees what will fail first. AMC end dates, document expiries
 * and camera heartbeats are the three things that actually bite a society.
 */
export async function assetHealth(societyId: string): Promise<AssetHealth[]> {
  const today = new Date().toISOString().slice(0, 10);
  const out: AssetHealth[] = [];
  const days = (dateIso: string): number =>
    Math.round((new Date(dateIso).getTime() - new Date(today).getTime()) / 86400000);

  const amc = (await querySql(`SELECT * FROM amc_contracts WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  for (const row of amc) {
    const end = String(row.end_on || '');
    if (!end) continue;
    const left = days(end);
    out.push({
      asset: String(row.vendor || row.name || 'AMC'),
      kind: 'amc',
      due_on: end,
      days_left: left,
      score: left < 0 ? 10 : Math.max(10, Math.min(100, Math.round((left / 90) * 100))),
      state: left < 0 ? 'critical' : left <= 15 ? 'watch' : 'ok',
      note: left < 0 ? `AMC ${Math.abs(left)} din pehle khatam ho gaya.` : `${left} din baaki.`,
    });
  }

  const docs = (await querySql(`SELECT * FROM document_vault WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  for (const row of docs) {
    const expiry = String(row.expires_on || row.expiry_on || '');
    if (!expiry) continue;
    const left = days(expiry);
    out.push({
      asset: String(row.title || row.name || 'Document'),
      kind: 'document',
      due_on: expiry,
      days_left: left,
      score: left < 0 ? 10 : Math.max(10, Math.min(100, Math.round((left / 180) * 100))),
      state: left < 0 ? 'critical' : left <= 30 ? 'watch' : 'ok',
      note: left < 0 ? 'Expire ho gaya.' : `${left} din me expire.`,
    });
  }

  const cameras = (await querySql(`SELECT * FROM camera_health WHERE society_id = ?`, [societyId])) as unknown as Record<string, any>[];
  for (const row of cameras) {
    const seen = String(row.last_seen_at || '');
    const minutes = seen ? Math.round((Date.now() - new Date(seen).getTime()) / 60000) : 100000;
    out.push({
      asset: String(row.label || row.camera_id || 'Camera'),
      kind: 'camera',
      due_on: seen.slice(0, 10),
      days_left: Math.round(minutes / 1440),
      score: minutes <= 5 ? 100 : minutes <= 60 ? 70 : minutes <= 240 ? 40 : 10,
      state: minutes <= 60 ? 'ok' : minutes <= 240 ? 'watch' : 'critical',
      note: minutes <= 60 ? 'Heartbeat theek hai.' : `${minutes} minute se koi heartbeat nahi.`,
    });
  }

  return out.sort((a, b) => a.score - b.score).slice(0, 30);
}

/** The board the panel and the app show. */
export async function predictBoard(societyId: string): Promise<{
  water: WaterForecast[];
  pumps: PumpCheck[];
  assets: AssetHealth[];
  actions: string[];
}> {
  const water = await waterForecast(societyId);
  const pumps = await pumpChecks(societyId);
  const assets = await assetHealth(societyId);
  const actions: string[] = [];
  for (const forecast of water) {
    if (forecast.verdict === 'refill_now') actions.push(`${forecast.tank}: tanker book karo, level ${forecast.level_pct}%.`);
    if (forecast.verdict === 'refill_soon') actions.push(`${forecast.tank}: ${forecast.hours_to_reserve} ghante me refill chahiye.`);
  }
  for (const pump of pumps) if (pump.dry_run) actions.push(`${pump.pump}: dry run, pump band karo.`);
  for (const asset of assets) {
    if (asset.state === 'critical') actions.push(`${asset.asset}: ${asset.note}`);
  }
  return { water, pumps, assets, actions: actions.slice(0, 8) };
}
