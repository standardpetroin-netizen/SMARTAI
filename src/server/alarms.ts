import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { notifyColony } from './incidents.js';

/**
 * An alarm is only worth the person who sees it in time.
 *
 * OWNER 17 Dec 2026, after the gap list ("thik hai ye sb features add kro"): the colony already
 * raised security_alerts, but nothing proved a human had seen one. A siren in a list nobody opened
 * is not an alarm. This module adds the missing half of the alarm chain:
 *
 *   1. Every raised alarm gets an acknowledgement deadline (60s by default, set per colony).
 *   2. Anyone the alarm concerns - resident, guard, admin - can acknowledge it from their phone.
 *   3. If nobody acknowledges in time, it escalates: first to the committee and the guard cabin,
 *      then, at twice the deadline, to the whole colony. Each step is written down.
 *   4. The board route is what the apps poll, so a locked phone still shows the siren the moment
 *      the app comes back to the front, with the seconds that are left and who already answered.
 *
 * Honest limit: this is in-app delivery plus the notification feed. Real OS-level push needs a
 * Firebase project for the app (google-services.json) and an FCM service account for the server,
 * neither of which exists in this workspace yet - so nothing here pretends a closed app rings.
 */

export interface AlarmState {
  alarm_id: string;
  society_id: string;
  raised_at: string;
  deadline_at: string;
  acked_at: string | null;
  acked_by: string | null;
  escalated_at: string | null;
  escalations: number;
}

export async function ensureAlarmLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS alarm_state (
      alarm_id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      raised_at TEXT NOT NULL,
      deadline_at TEXT NOT NULL,
      acked_at TEXT,
      acked_by TEXT,
      escalated_at TEXT,
      escalations INTEGER DEFAULT 0
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS alarm_settings (
      society_id TEXT PRIMARY KEY,
      ack_seconds INTEGER DEFAULT 60,
      escalate_to TEXT DEFAULT 'committee',
      updated_at TEXT
    )
  `);
}

export async function alarmSettings(societyId: string): Promise<{ ack_seconds: number; escalate_to: string }> {
  const rows = await querySql(`SELECT * FROM alarm_settings WHERE society_id = ? LIMIT 1`, [societyId]);
  const row = rows[0];
  return {
    ack_seconds: Number(row?.ack_seconds ?? 60),
    escalate_to: String(row?.escalate_to || 'committee'),
  };
}

export async function saveAlarmSettings(
  societyId: string,
  patch: { ack_seconds?: number; escalate_to?: string }
): Promise<{ ack_seconds: number; escalate_to: string }> {
  const current = await alarmSettings(societyId);
  const next = {
    ack_seconds: patch.ack_seconds !== undefined ? Math.min(Math.max(Number(patch.ack_seconds), 15), 600) : current.ack_seconds,
    escalate_to: patch.escalate_to !== undefined ? String(patch.escalate_to) : current.escalate_to,
  };
  const exists = await querySql(`SELECT society_id FROM alarm_settings WHERE society_id = ? LIMIT 1`, [societyId]);
  if (exists[0]) {
    await executeSql(`UPDATE alarm_settings SET ack_seconds = ?, escalate_to = ?, updated_at = ? WHERE society_id = ?`, [
      next.ack_seconds,
      next.escalate_to,
      new Date().toISOString(),
      societyId,
    ]);
  } else {
    await executeSql(
      `INSERT INTO alarm_settings (society_id, ack_seconds, escalate_to, updated_at) VALUES (?, ?, ?, ?)`,
      [societyId, next.ack_seconds, next.escalate_to, new Date().toISOString()]
    );
  }
  return next;
}

/** Puts a raised alarm on the clock. Called right after security_alerts gets its row. */
export async function trackAlarm(societyId: string, alarmId: string): Promise<AlarmState> {
  const settings = await alarmSettings(societyId);
  const now = new Date();
  const deadline = new Date(now.getTime() + settings.ack_seconds * 1000);
  const existing = await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [alarmId]);
  if (!existing[0]) {
    await executeSql(
      `INSERT INTO alarm_state (alarm_id, society_id, raised_at, deadline_at, acked_at, acked_by, escalated_at, escalations)
       VALUES (?, ?, ?, ?, NULL, NULL, NULL, 0)`,
      [alarmId, societyId, now.toISOString(), deadline.toISOString()]
    );
  }
  const row = (await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [alarmId]))[0] || {};
  return row as unknown as AlarmState;
}

export interface AlarmCard {
  id: string;
  alert_type: string;
  severity: string;
  location: string;
  description: string;
  guard_name: string;
  created_at: string;
  status: string;
  deadline_at: string | null;
  seconds_left: number;
  acked_at: string | null;
  acked_by: string | null;
  escalations: number;
  escalated_at: string | null;
  needs_ack: boolean;
}

/**
 * What the phones show: every active alarm with its clock. `now` is passed in so the caller can
 * test the countdown without waiting a minute.
 */
export async function alarmBoard(societyId: string, now = new Date()): Promise<AlarmCard[]> {
  const alerts = await querySql(
    `SELECT * FROM security_alerts WHERE society_id = ? AND UPPER(COALESCE(status, 'ACTIVE')) = 'ACTIVE'
      ORDER BY created_at DESC LIMIT 12`,
    [societyId]
  );
  const out: AlarmCard[] = [];
  for (const alert of alerts) {
    const id = String(alert.id);
    let state = (await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [id]))[0];
    if (!state) state = (await trackAlarm(societyId, id)) as unknown as Record<string, unknown>;
    const deadline = state?.deadline_at ? String(state.deadline_at) : '';
    const ackedAt = state?.acked_at ? String(state.acked_at) : null;
    const secondsLeft = deadline ? Math.max(0, Math.round((new Date(deadline).getTime() - now.getTime()) / 1000)) : 0;
    out.push({
      id,
      alert_type: String(alert.alert_type || ''),
      severity: String(alert.severity || 'CRITICAL'),
      location: String(alert.location || ''),
      description: String(alert.description || ''),
      guard_name: String(alert.guard_name || ''),
      created_at: String(alert.created_at || ''),
      status: String(alert.status || ''),
      deadline_at: deadline || null,
      seconds_left: secondsLeft,
      acked_at: ackedAt,
      acked_by: state?.acked_by ? String(state.acked_by) : null,
      escalations: Number(state?.escalations || 0),
      escalated_at: state?.escalated_at ? String(state.escalated_at) : null,
      needs_ack: !ackedAt,
    });
  }
  return out;
}

/** Someone says "I have seen it". This is what stops the escalation. */
export async function acknowledgeAlarm(
  societyId: string,
  alarmId: string,
  by: string
): Promise<{ ok: boolean; error?: string; state?: AlarmState; notification?: string }> {
  const rows = await querySql(`SELECT * FROM security_alerts WHERE society_id = ? AND id = ? LIMIT 1`, [
    societyId,
    alarmId,
  ]);
  if (!rows[0]) return { ok: false, error: 'alarm not found in this colony' };
  let state = (await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [alarmId]))[0];
  if (!state) {
    await trackAlarm(societyId, alarmId);
    state = (await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [alarmId]))[0];
  }
  if (state?.acked_at) {
    return { ok: true, state: state as unknown as AlarmState };
  }
  const now = new Date().toISOString();
  await executeSql(`UPDATE alarm_state SET acked_at = ?, acked_by = ? WHERE alarm_id = ?`, [now, by, alarmId]);
  const notification = await notifyColony(societyId, {
    kind: 'ALARM_ACK',
    severity: 'INFO',
    title: `Alarm acknowledged by ${by}`,
    body: `${String(rows[0].alert_type || 'Alarm')} at ${String(rows[0].location || '')} is with ${by}.`,
    source: 'alarm-chain',
    alertId: alarmId,
    audience: 'committee',
  });
  const updated = (await querySql(`SELECT * FROM alarm_state WHERE alarm_id = ? LIMIT 1`, [alarmId]))[0];
  return { ok: true, state: updated as unknown as AlarmState, notification: notification.title };
}

export interface EscalationResult {
  escalated: number;
  steps: { alarm_id: string; step: number; audience: string; seconds_over: number }[];
}

/**
 * The clock that makes an alarm an alarm. Step 1 at the deadline goes to the committee and the
 * guard cabin; step 2 at twice the deadline goes to the whole colony. Never fires twice for the
 * same step, so a quiet colony is not spammed.
 */
export async function escalateDueAlarms(now = new Date()): Promise<EscalationResult> {
  const open = await querySql(`SELECT * FROM alarm_state WHERE acked_at IS NULL`);
  const steps: EscalationResult['steps'] = [];
  for (const state of open) {
    const alarmId = String(state.alarm_id);
    const societyId = String(state.society_id);
    const deadline = new Date(String(state.deadline_at));
    const overdue = Math.round((now.getTime() - deadline.getTime()) / 1000);
    if (overdue < 0) continue;
    const escalations = Number(state.escalations || 0);
    const alertRows = await querySql(`SELECT * FROM security_alerts WHERE id = ? LIMIT 1`, [alarmId]);
    const alert = alertRows[0];
    if (!alert || String(alert.status || '').toUpperCase() !== 'ACTIVE') continue;
    const settings = await alarmSettings(societyId);

    if (escalations < 1) {
      await notifyColony(societyId, {
        kind: 'ALARM_ESCALATION',
        severity: 'CRITICAL',
        title: `No acknowledgement in ${Math.round(Number(settings.ack_seconds))}s - escalating`,
        body: `${String(alert.alert_type || 'Alarm')} at ${String(alert.location || '')} was not acknowledged. Committee and guard cabin alerted.`,
        source: 'alarm-chain',
        alertId: alarmId,
        audience: settings.escalate_to || 'committee',
      });
      await executeSql(`UPDATE alarm_state SET escalations = 1, escalated_at = ? WHERE alarm_id = ?`, [
        now.toISOString(),
        alarmId,
      ]);
      steps.push({ alarm_id: alarmId, step: 1, audience: settings.escalate_to || 'committee', seconds_over: overdue });
      continue;
    }

    if (escalations < 2 && overdue >= Number(settings.ack_seconds)) {
      await notifyColony(societyId, {
        kind: 'ALARM_ESCALATION',
        severity: 'CRITICAL',
        title: 'Still unacknowledged - whole colony alerted',
        body: `${String(alert.alert_type || 'Alarm')} at ${String(alert.location || '')} is still unacknowledged. Every resident has been told.`,
        source: 'alarm-chain',
        alertId: alarmId,
        audience: 'all',
      });
      await executeSql(`UPDATE alarm_state SET escalations = 2, escalated_at = ? WHERE alarm_id = ?`, [
        now.toISOString(),
        alarmId,
      ]);
      steps.push({ alarm_id: alarmId, step: 2, audience: 'all', seconds_over: overdue });
    }
  }
  return { escalated: steps.length, steps };
}

/** A resolved alarm stops its clock. */
export async function closeAlarm(alarmId: string, by: string): Promise<void> {
  const now = new Date().toISOString();
  await executeSql(
    `UPDATE alarm_state SET acked_at = COALESCE(acked_at, ?), acked_by = COALESCE(acked_by, ?), escalations = 3
      WHERE alarm_id = ?`,
    [now, by, alarmId]
  );
}

/** Siren payload for the apps: the loudest unacknowledged alarm, if any. */
export async function sirenFor(societyId: string): Promise<AlarmCard | null> {
  const board = await alarmBoard(societyId);
  const open = board.filter((a) => a.needs_ack);
  if (open.length === 0) return null;
  const rank: Record<string, number> = { CRITICAL: 3, HIGH: 2, MEDIUM: 1, LOW: 0 };
  open.sort((a, b) => (rank[b.severity] || 0) - (rank[a.severity] || 0));
  return open[0];
}

export function alarmId(prefix = 'alt'): string {
  return `${prefix}_${crypto.randomBytes(5).toString('hex')}`;
}
