import { executeSql, querySql } from './db.js';
import { compareFace, signatureOfDataUrl, FaceSignature } from './face.js';

/**
 * Guard duty enforcement: the vigilance photo and the post geofence.
 *
 * OWNER 17 Dec: "guard ke app mai facial recognition and geo fencing hoga usko alarm bajega
 * agar wo inko follow ni kar raha yaa koi security breach hua hai". Both checks used to be
 * theatre: the face endpoint returned a fixed score, and the location endpoint trusted the
 * phone's own `is_within_geofence` flag. Now the server keeps the enrolment photo and the
 * post centre, and decides both answers itself.
 */

async function tableColumns(table: string): Promise<string[]> {
  const rows = await querySql(`PRAGMA table_info(${table})`);
  return rows.map((r) => String((r as Record<string, unknown>).name));
}

async function addColumn(table: string, column: string, ddl: string, existing: string[]) {
  if (existing.includes(column)) return;
  await executeSql(`ALTER TABLE ${table} ADD COLUMN ${column} ${ddl}`);
}

export async function ensureGuardLayer(): Promise<void> {
  const dutyCols = await tableColumns('guard_duty_profiles');
  await addColumn('guard_duty_profiles', 'master_face', 'TEXT', dutyCols);
  await addColumn('guard_duty_profiles', 'post_lat', 'REAL', dutyCols);
  await addColumn('guard_duty_profiles', 'post_lng', 'REAL', dutyCols);

  const credCols = await tableColumns('colony_credentials');
  await addColumn('colony_credentials', 'face_png', 'TEXT', credCols);

  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_geofence (
      society_id TEXT PRIMARY KEY,
      lat REAL NOT NULL,
      lng REAL NOT NULL,
      radius_m INTEGER NOT NULL DEFAULT 150,
      updated_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);
}

/* ------------------------------- geofence ------------------------------- */

export interface Geofence {
  lat: number;
  lng: number;
  radius_m: number;
  configured: boolean;
}

export async function geofenceOf(societyId: string): Promise<Geofence> {
  const rows = await querySql(
    `SELECT lat, lng, radius_m FROM colony_geofence WHERE society_id = ? LIMIT 1`,
    [societyId]
  );
  const row = rows[0];
  if (!row) return { lat: 0, lng: 0, radius_m: 150, configured: false };
  return {
    lat: Number(row.lat),
    lng: Number(row.lng),
    radius_m: Number(row.radius_m) || 150,
    configured: true,
  };
}

export async function saveGeofence(
  societyId: string,
  lat: number,
  lng: number,
  radiusM: number
): Promise<Geofence> {
  const radius = Math.min(5000, Math.max(25, Math.round(radiusM || 150)));
  await executeSql(
    `INSERT INTO colony_geofence (society_id, lat, lng, radius_m, updated_at)
     VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
     ON CONFLICT(society_id) DO UPDATE SET lat = excluded.lat, lng = excluded.lng,
       radius_m = excluded.radius_m, updated_at = CURRENT_TIMESTAMP`,
    [societyId, lat, lng, radius]
  );
  return { lat, lng, radius_m: radius, configured: true };
}

/** Metres between two points on the ground (haversine, good enough at gate scale). */
export function distanceMetres(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6371000;
  const toRad = (v: number) => (v * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return Math.round(2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)));
}

export interface LocationVerdict {
  distance_m: number;
  radius_m: number;
  is_within_geofence: boolean;
  geofence_configured: boolean;
  alerted: boolean;
}

/**
 * Records a guard's GPS ping and raises one alarm when the guard has left the post.
 * The phone's own opinion about being inside is ignored; only the coordinates count.
 */
export async function recordGuardLocation(
  societyId: string,
  guardId: string,
  lat: number,
  lng: number
): Promise<LocationVerdict> {
  const fence = await geofenceOf(societyId);
  const distance = fence.configured ? distanceMetres(fence.lat, fence.lng, lat, lng) : 0;
  const within = fence.configured ? distance <= fence.radius_m : true;

  const rows = await querySql(
    `SELECT id, name, assigned_gate, is_online FROM guard_duty_profiles WHERE id = ? AND society_id = ? LIMIT 1`,
    [guardId, societyId]
  );
  const guard = rows[0];
  if (!guard) {
    return {
      distance_m: distance,
      radius_m: fence.radius_m,
      is_within_geofence: within,
      geofence_configured: fence.configured,
      alerted: false,
    };
  }

  await executeSql(
    `UPDATE guard_duty_profiles
     SET current_lat = ?, current_lng = ?, is_within_geofence = ?,
         distance_from_post_meters = ?, last_gps_ping = CURRENT_TIMESTAMP
     WHERE id = ?`,
    [lat, lng, within ? 1 : 0, distance, guardId]
  );

  let alerted = false;
  const onDuty = Number(guard.is_online || 0) === 1;
  if (fence.configured && !within && onDuty) {
    const open = await querySql(
      `SELECT id FROM security_alerts
       WHERE society_id = ? AND guard_id = ? AND alert_type = 'GEOFENCE_BREACH' AND status = 'ACTIVE'
       LIMIT 1`,
      [societyId, guardId]
    );
    if (!open[0]) {
      await executeSql(
        `INSERT INTO security_alerts
           (id, society_id, guard_id, guard_name, alert_type, severity, location, description, status)
         VALUES (?, ?, ?, ?, 'GEOFENCE_BREACH', 'WARNING', ?, ?, 'ACTIVE')`,
        [
          `alt_geo_${Date.now()}`,
          societyId,
          guardId,
          String(guard.name || 'Guard'),
          String(guard.assigned_gate || 'Gate 01'),
          `Guard ${distance}m from the post (limit ${fence.radius_m}m). Live location on the security tab.`,
        ]
      );
      alerted = true;
    }
  }

  return {
    distance_m: distance,
    radius_m: fence.radius_m,
    is_within_geofence: within,
    geofence_configured: fence.configured,
    alerted,
  };
}

/* --------------------------------- face --------------------------------- */

function signatureJson(sig: FaceSignature): string {
  return JSON.stringify(sig);
}

function parseSignature(raw: unknown): FaceSignature | null {
  try {
    const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
    if (parsed && Array.isArray((parsed as FaceSignature).crops) && (parsed as FaceSignature).crops.length) {
      return parsed as FaceSignature;
    }
  } catch {
    /* a stored value from an older build is simply not a signature */
  }
  return null;
}

/** Saves the photo the admin took at enrolment as the guard's reference face. */
export async function saveGuardMasterPhoto(
  societyId: string,
  guardId: string,
  dataUrl: string
): Promise<{ ok: boolean; message: string }> {
  const signature = signatureOfDataUrl(dataUrl);
  if (!signature) {
    return { ok: false, message: 'Send the photo as a PNG data URL; other formats cannot be matched.' };
  }
  await executeSql(`UPDATE guard_duty_profiles SET master_face = ?, master_photo_url = ? WHERE id = ? AND society_id = ?`, [
    signatureJson(signature),
    dataUrl,
    guardId,
    societyId,
  ]);
  await executeSql(
    `UPDATE colony_credentials SET face_png = ? WHERE society_id = ? AND subject_id = ? AND role = 'guard'`,
    [signatureJson(signature), societyId, guardId]
  );
  return { ok: true, message: 'Reference photo saved.' };
}

async function masterSignature(societyId: string, guardId: string): Promise<FaceSignature | null> {
  const cred = await querySql(
    `SELECT face_png FROM colony_credentials
     WHERE society_id = ? AND subject_id = ? AND role = 'guard' AND status = 'active'
     ORDER BY issued_at DESC LIMIT 1`,
    [societyId, guardId]
  );
  const fromCred = parseSignature(cred[0]?.face_png);
  if (fromCred) return fromCred;
  const duty = await querySql(`SELECT master_face FROM guard_duty_profiles WHERE id = ? AND society_id = ? LIMIT 1`, [
    guardId,
    societyId,
  ]);
  return parseSignature(duty[0]?.master_face);
}

export interface FaceVerdict {
  status: 'PASSED' | 'FAILED' | 'NO_REFERENCE';
  score: number;
  message: string;
}

/** Compares the live capture with the enrolment photo and logs the round. */
export async function verifyGuardFace(
  societyId: string,
  guardId: string,
  capturedDataUrl: string
): Promise<FaceVerdict> {
  const captured = signatureOfDataUrl(capturedDataUrl);
  if (!captured) {
    return { status: 'FAILED', score: 0, message: 'The capture could not be read. Take the photo again.' };
  }
  const master = await masterSignature(societyId, guardId);
  if (!master) {
    return {
      status: 'NO_REFERENCE',
      score: 0,
      message: 'No enrolment photo on file for this guard. The society admin has to capture it in Access first.',
    };
  }

  const match = compareFace(master, captured);
  const nowTime = new Date().toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' });

  await executeSql(
    `INSERT INTO guard_face_verification_logs
       (id, society_id, guard_id, guard_name, captured_photo_url, master_photo_url, match_score, status, verification_notes, operator_type)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'AUTO_PHOTO_MATCH')`,
    [
      `fvl_${Date.now()}`,
      societyId,
      guardId,
      String((await querySql(`SELECT name FROM guard_duty_profiles WHERE id = ? LIMIT 1`, [guardId]))[0]?.name || 'Guard'),
      capturedDataUrl,
      String((await querySql(`SELECT master_photo_url FROM guard_duty_profiles WHERE id = ? LIMIT 1`, [guardId]))[0]?.master_photo_url || ''),
      match.score,
      match.passed ? 'PASSED' : 'FAILED',
      match.passed
        ? `Live photo matched the enrolment photo (${match.score}%).`
        : `Live photo did not match the enrolment photo (${match.score}%). Alarm raised for the society admin.`,
    ]
  );

  if (match.passed) {
    await executeSql(
      `UPDATE guard_duty_profiles
       SET is_online = 1, face_verification_status = 'VERIFIED', last_face_verified_at = ?,
           next_verification_due_minutes = 60, last_verification_confidence = ?
       WHERE id = ?`,
      [nowTime, match.score, guardId]
    );
    return { status: 'PASSED', score: match.score, message: `Face verified (${match.score}% match). On duty for the next hour.` };
  }

  await executeSql(
    `UPDATE guard_duty_profiles
     SET face_verification_status = 'FAILED', last_verification_confidence = ?
     WHERE id = ?`,
    [match.score, guardId]
  );
  await executeSql(
    `INSERT INTO security_alerts
       (id, society_id, guard_id, guard_name, alert_type, severity, location, description, status)
     VALUES (?, ?, ?, ?, 'FACE_MISMATCH', 'CRITICAL', ?, ?, 'ACTIVE')`,
    [
      `alt_face_${Date.now()}`,
      societyId,
      guardId,
      String((await querySql(`SELECT name FROM guard_duty_profiles WHERE id = ? LIMIT 1`, [guardId]))[0]?.name || 'Guard'),
      'Guard post',
      `Vigilance photo did not match the guard on file (${match.score}%). Check the post.`,
    ]
  );
  return {
    status: 'FAILED',
    score: match.score,
    message: `Face did not match (${match.score}%). The society admin has been alerted.`,
  };
}
