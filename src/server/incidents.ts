import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { deliverNotification } from './notify.js';

/**
 * Colony incidents, the broadcast that follows them, and the per-colony policy
 * that decides what the colony's own hardware does automatically.
 *
 * Each society runs its own stack and its own rules: which devices it has
 * connected, whether the drone launches by itself, and whether every resident
 * is alerted.
 */

export interface ColonyPolicy {
  societyId: string;
  autoDrone: boolean;
  notifyAll: boolean;
  autoDeterrent: boolean;
  updatedAt: string;
}

export interface ColonyNotification {
  id: string;
  society_id: string;
  kind: string;
  severity: string;
  title: string;
  body: string;
  source: string;
  device_id: string | null;
  alert_id: string | null;
  audience: string;
  created_at: string;
}

export async function ensureIncidentLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_notifications (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      severity TEXT NOT NULL DEFAULT 'INFO',
      title TEXT NOT NULL,
      body TEXT NOT NULL DEFAULT '',
      source TEXT NOT NULL DEFAULT '',
      device_id TEXT,
      alert_id TEXT,
      audience TEXT NOT NULL DEFAULT 'all',
      created_at TEXT NOT NULL
    )
  `);

  await executeSql(`
    CREATE TABLE IF NOT EXISTS colony_device_policy (
      society_id TEXT PRIMARY KEY,
      auto_drone INTEGER NOT NULL DEFAULT 1,
      notify_all INTEGER NOT NULL DEFAULT 1,
      auto_deterrent INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL
    )
  `);

  const societies = await querySql(`SELECT id FROM societies`);
  for (const row of societies) {
    const id = String(row.id);
    await executeSql(
      `INSERT OR IGNORE INTO colony_device_policy (society_id, auto_drone, notify_all, auto_deterrent, updated_at)
       VALUES (?, 1, 1, 1, ?)`,
      [id, new Date().toISOString()]
    );
  }
}

function mapPolicy(row: Record<string, unknown> | undefined, societyId: string): ColonyPolicy {
  return {
    societyId,
    autoDrone: Number(row?.auto_drone ?? 1) === 1,
    notifyAll: Number(row?.notify_all ?? 1) === 1,
    autoDeterrent: Number(row?.auto_deterrent ?? 1) === 1,
    updatedAt: String(row?.updated_at || ''),
  };
}

export async function policyFor(societyId: string): Promise<ColonyPolicy> {
  const rows = await querySql(`SELECT * FROM colony_device_policy WHERE society_id = ? LIMIT 1`, [societyId]);
  if (rows[0]) return mapPolicy(rows[0], societyId);
  await executeSql(
    `INSERT OR IGNORE INTO colony_device_policy (society_id, auto_drone, notify_all, auto_deterrent, updated_at)
     VALUES (?, 1, 1, 1, ?)`,
    [societyId, new Date().toISOString()]
  );
  return mapPolicy(undefined, societyId);
}

export async function updatePolicy(
  societyId: string,
  patch: { autoDrone?: boolean; notifyAll?: boolean; autoDeterrent?: boolean }
): Promise<ColonyPolicy> {
  const current = await policyFor(societyId);
  const next = {
    autoDrone: patch.autoDrone ?? current.autoDrone,
    notifyAll: patch.notifyAll ?? current.notifyAll,
    autoDeterrent: patch.autoDeterrent ?? current.autoDeterrent,
  };
  await executeSql(
    `UPDATE colony_device_policy
     SET auto_drone = ?, notify_all = ?, auto_deterrent = ?, updated_at = ?
     WHERE society_id = ?`,
    [next.autoDrone ? 1 : 0, next.notifyAll ? 1 : 0, next.autoDeterrent ? 1 : 0, new Date().toISOString(), societyId]
  );
  return policyFor(societyId);
}

export async function notifyColony(
  societyId: string,
  entry: {
    kind: string;
    title: string;
    body?: string;
    severity?: string;
    source?: string;
    deviceId?: string | null;
    alertId?: string | null;
    audience?: string;
  }
): Promise<ColonyNotification> {
  const row: ColonyNotification = {
    id: `ntf_${crypto.randomBytes(8).toString('hex')}`,
    society_id: societyId,
    kind: entry.kind,
    severity: entry.severity || 'INFO',
    title: entry.title,
    body: entry.body || '',
    source: entry.source || '',
    device_id: entry.deviceId || null,
    alert_id: entry.alertId || null,
    audience: entry.audience || 'all',
    created_at: new Date().toISOString(),
  };
  await executeSql(
    `INSERT INTO colony_notifications (id, society_id, kind, severity, title, body, source, device_id, alert_id, audience, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      row.id,
      row.society_id,
      row.kind,
      row.severity,
      row.title,
      row.body,
      row.source,
      row.device_id,
      row.alert_id,
      row.audience,
      row.created_at,
    ]
  );
  // The feed row is written; now push it out to the phones and WhatsApp numbers this society has
  // configured. A delivery failure never blocks the alarm itself.
  deliverNotification({
    societyId: row.society_id,
    notificationId: row.id,
    title: row.title,
    body: row.body,
    severity: row.severity,
    audience: row.audience,
    unit: (entry as { unit?: string }).unit,
  }).catch(() => undefined);
  return row;
}

export async function listNotifications(societyId: string, limit = 40): Promise<ColonyNotification[]> {
  const rows = await querySql(
    `SELECT * FROM colony_notifications WHERE society_id = ? ORDER BY created_at DESC LIMIT ?`,
    [societyId, limit]
  );
  return rows as unknown as ColonyNotification[];
}

/** The resident alarm strip: what is happening right now in this colony. */
export async function activeAlarms(societyId: string): Promise<Record<string, unknown>[]> {
  return querySql(
    `SELECT * FROM security_alerts WHERE society_id = ? AND status = 'ACTIVE' ORDER BY created_at DESC LIMIT 6`,
    [societyId]
  );
}
