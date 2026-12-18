import crypto from 'crypto';

import { executeSql, querySql } from './db.js';
import { logAdminAction } from './books.js';

/**
 * India compliance, written the way an Indian society actually has to file it.
 *
 * OWNER 17 Dec 2026: "thik hai ye sb features add kro" - the compliance list was the part of the gap
 * list that a colony cannot skip. Four things live here, because each has a real-world consequence:
 *
 *   1. DGCA drone logbook. A drone may not take off without a valid NPNT permission artifact issued
 *      for that drone and that area. The takeoff route refuses to log a flight without one, so the
 *      register is evidence rather than a diary.
 *   2. CCTV chain of custody. A clip handed to the police is only useful if it can be shown it was
 *      not altered: every export stores a SHA-256 of the bytes and who received it, and the verify
 *      route re-hashes the same bytes to prove nothing changed.
 *   3. DPDP consent. Name, purpose, when it was given, when it was withdrawn. Withdrawal is honoured
 *      by the export routes.
 *   4. AGM e-voting. Quorum, one vote per flat, ordinary vs special resolution thresholds, and a
 *      result that cannot be edited after the meeting closes.
 *
 * Honest limit: this records and enforces what the society asserts. It does not talk to DigitalSky
 * itself (that needs the operator's own DGCA credentials) and it does not replace a statutory audit.
 */

export async function ensureComplianceLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS drone_flights (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      drone_id TEXT,
      pilot_name TEXT,
      pilot_licence TEXT,
      permission_id TEXT,
      purpose TEXT,
      takeoff_at TEXT,
      landing_at TEXT,
      max_altitude_ft REAL,
      area_label TEXT,
      status TEXT DEFAULT 'LOGGED',
      notes TEXT,
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS cctv_custody (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      camera_id TEXT,
      incident_id TEXT,
      captured_from TEXT,
      captured_to TEXT,
      sha256 TEXT NOT NULL,
      bytes INTEGER,
      exported_by TEXT,
      handed_to TEXT,
      purpose TEXT,
      exported_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS dpdp_consent (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      subject TEXT NOT NULL,
      subject_type TEXT DEFAULT 'resident',
      purpose TEXT NOT NULL,
      notice_version TEXT,
      channel TEXT,
      granted_at TEXT,
      withdrawn_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS agm_meetings (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      title TEXT NOT NULL,
      held_on TEXT,
      quorum_percent REAL DEFAULT 50,
      status TEXT DEFAULT 'OPEN',
      closed_at TEXT,
      created_at TEXT
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS agm_resolutions (
      id TEXT PRIMARY KEY,
      meeting_id TEXT NOT NULL,
      society_id TEXT NOT NULL,
      text TEXT NOT NULL,
      kind TEXT DEFAULT 'ORDINARY',
      threshold_percent REAL DEFAULT 50
    )
  `);
  await executeSql(`
    CREATE TABLE IF NOT EXISTS agm_votes (
      id TEXT PRIMARY KEY,
      resolution_id TEXT NOT NULL,
      society_id TEXT NOT NULL,
      unit TEXT NOT NULL,
      choice TEXT NOT NULL,
      voted_at TEXT
    )
  `);
}

const id = (prefix: string) => `${prefix}_${crypto.randomBytes(5).toString('hex')}`;
const now = () => new Date().toISOString();

/* ------------------------------------------------------------------ drones */

export interface DroneFlight {
  id: string;
  drone_id: string;
  pilot_name: string;
  pilot_licence: string;
  permission_id: string;
  purpose: string;
  takeoff_at: string;
  landing_at: string | null;
  max_altitude_ft: number;
  area_label: string;
  status: string;
  notes: string;
}

/**
 * DGCA's NPNT rule in one line: no permission artifact, no takeoff. The artifact is a short
 * alphanumeric token DigitalSky issues per flight, so a blank or malformed one is refused here
 * rather than discovered during an inspection.
 */
export function permissionArtifactLooksValid(value: string): boolean {
  const clean = String(value || '').trim();
  return /^[A-Za-z0-9-]{8,32}$/.test(clean);
}

export async function logDroneTakeoff(
  societyId: string,
  input: {
    drone_id?: string;
    pilot_name?: string;
    pilot_licence?: string;
    permission_id?: string;
    purpose?: string;
    max_altitude_ft?: number;
    area_label?: string;
    notes?: string;
  }
): Promise<{ ok: boolean; error?: string; flight?: DroneFlight }> {
  if (!permissionArtifactLooksValid(String(input.permission_id || ''))) {
    return {
      ok: false,
      error:
        'DigitalSky NPNT permission artifact is required before takeoff. Copy the permission id issued for this drone and area.',
    };
  }
  const altitude = Number(input.max_altitude_ft ?? 0);
  if (altitude > 400) {
    return { ok: false, error: 'DGCA caps uncontrolled airspace at 400 ft AGL. Lower the altitude or file a permitted zone.' };
  }
  const flightId = id('drf');
  await executeSql(
    `INSERT INTO drone_flights (id, society_id, drone_id, pilot_name, pilot_licence, permission_id, purpose,
       takeoff_at, landing_at, max_altitude_ft, area_label, status, notes, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, 'IN_FLIGHT', ?, ?)`,
    [
      flightId,
      societyId,
      String(input.drone_id || 'SENTINEL-01'),
      String(input.pilot_name || ''),
      String(input.pilot_licence || ''),
      String(input.permission_id || '').trim(),
      String(input.purpose || 'SECURITY_PATROL'),
      now(),
      altitude || null,
      String(input.area_label || ''),
      String(input.notes || ''),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM drone_flights WHERE id = ? LIMIT 1`, [flightId]);
  return { ok: true, flight: rows[0] as unknown as DroneFlight };
}

export async function logDroneLanding(societyId: string, flightId: string, notes?: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM drone_flights WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, flightId]);
  if (!rows[0]) return { ok: false, error: 'flight not found in this colony' };
  await executeSql(`UPDATE drone_flights SET landing_at = ?, status = 'LANDED', notes = COALESCE(?, notes) WHERE id = ?`, [
    now(),
    notes || null,
    flightId,
  ]);
  return { ok: true };
}

export async function droneLogbook(societyId: string, limit = 40): Promise<DroneFlight[]> {
  const rows = await querySql(`SELECT * FROM drone_flights WHERE society_id = ? ORDER BY takeoff_at DESC LIMIT ?`, [
    societyId,
    limit,
  ]);
  return rows as unknown as DroneFlight[];
}

/** Hours flown per drone, the number a DGCA audit asks for first. */
export async function droneHours(societyId: string): Promise<{ drone_id: string; flights: number; minutes: number }[]> {
  const rows = await querySql(
    `SELECT drone_id, COUNT(*) AS flights, COALESCE(SUM((julianday(COALESCE(landing_at, ?)) - julianday(takeoff_at)) * 1440), 0) AS minutes
       FROM drone_flights WHERE society_id = ? GROUP BY drone_id`,
    [now(), societyId]
  );
  return rows.map((r) => ({
    drone_id: String(r.drone_id || ''),
    flights: Number(r.flights || 0),
    minutes: Math.round(Number(r.minutes || 0)),
  }));
}

/* ------------------------------------------------------- CCTV chain of custody */

export function hashBytes(bytes: Buffer | string): string {
  return crypto.createHash('sha256').update(bytes).digest('hex');
}

export async function exportCctvClip(
  societyId: string,
  input: {
    camera_id?: string;
    incident_id?: string;
    captured_from?: string;
    captured_to?: string;
    sha256?: string;
    bytes?: number;
    exported_by?: string;
    handed_to?: string;
    purpose?: string;
    content?: string;
  }
): Promise<{ ok: boolean; error?: string; custody?: Record<string, unknown> }> {
  const digest = input.content ? hashBytes(String(input.content)) : String(input.sha256 || '').toLowerCase();
  if (!/^[a-f0-9]{64}$/.test(digest)) {
    return { ok: false, error: 'A clip needs its bytes (or a SHA-256 of them) so the chain of custody can be proven later.' };
  }
  const custodyId = id('coc');
  await executeSql(
    `INSERT INTO cctv_custody (id, society_id, camera_id, incident_id, captured_from, captured_to, sha256, bytes,
       exported_by, handed_to, purpose, exported_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      custodyId,
      societyId,
      String(input.camera_id || ''),
      String(input.incident_id || ''),
      String(input.captured_from || ''),
      String(input.captured_to || ''),
      digest,
      Number(input.bytes || 0),
      String(input.exported_by || ''),
      String(input.handed_to || ''),
      String(input.purpose || ''),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM cctv_custody WHERE id = ? LIMIT 1`, [custodyId]);
  return { ok: true, custody: rows[0] };
}

/** Re-hashes the same bytes later. A mismatch means the file was altered after export. */
export async function verifyCctvClip(
  societyId: string,
  custodyId: string,
  content: string
): Promise<{ ok: boolean; match?: boolean; expected?: string; actual?: string; error?: string }> {
  const rows = await querySql(`SELECT * FROM cctv_custody WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, custodyId]);
  if (!rows[0]) return { ok: false, error: 'no such custody record' };
  const expected = String(rows[0].sha256);
  const actual = hashBytes(String(content || ''));
  return { ok: true, match: expected === actual, expected, actual };
}

export async function custodyLog(societyId: string, limit = 40): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM cctv_custody WHERE society_id = ? ORDER BY exported_at DESC LIMIT ?`, [societyId, limit]);
}

/* ----------------------------------------------------------------- DPDP consent */

export async function recordConsent(
  societyId: string,
  input: { subject: string; subject_type?: string; purpose: string; notice_version?: string; channel?: string }
): Promise<Record<string, unknown>> {
  const consentId = id('cns');
  await executeSql(
    `INSERT INTO dpdp_consent (id, society_id, subject, subject_type, purpose, notice_version, channel, granted_at, withdrawn_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL)`,
    [
      consentId,
      societyId,
      String(input.subject || ''),
      String(input.subject_type || 'resident'),
      String(input.purpose || ''),
      String(input.notice_version || 'v1'),
      String(input.channel || 'app'),
      now(),
    ]
  );
  const rows = await querySql(`SELECT * FROM dpdp_consent WHERE id = ? LIMIT 1`, [consentId]);
  return rows[0];
}

export async function withdrawConsent(societyId: string, consentId: string): Promise<{ ok: boolean; error?: string }> {
  const rows = await querySql(`SELECT * FROM dpdp_consent WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, consentId]);
  if (!rows[0]) return { ok: false, error: 'consent record not found' };
  await executeSql(`UPDATE dpdp_consent SET withdrawn_at = ? WHERE id = ?`, [now(), consentId]);
  return { ok: true };
}

export async function consentRegister(societyId: string, limit = 100): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM dpdp_consent WHERE society_id = ? ORDER BY granted_at DESC LIMIT ?`, [societyId, limit]);
}

export async function consentHeldFor(societyId: string, subject: string, purpose: string): Promise<boolean> {
  const rows = await querySql(
    `SELECT id FROM dpdp_consent WHERE society_id = ? AND LOWER(subject) = LOWER(?) AND purpose = ? AND withdrawn_at IS NULL LIMIT 1`,
    [societyId, subject, purpose]
  );
  return Boolean(rows[0]);
}

/* --------------------------------------------------------------- AGM e-voting */

export async function createMeeting(
  societyId: string,
  input: { title: string; held_on?: string; quorum_percent?: number }
): Promise<Record<string, unknown>> {
  const meetingId = id('agm');
  await executeSql(
    `INSERT INTO agm_meetings (id, society_id, title, held_on, quorum_percent, status, closed_at, created_at)
     VALUES (?, ?, ?, ?, ?, 'OPEN', NULL, ?)`,
    [meetingId, societyId, String(input.title || 'General Body Meeting'), String(input.held_on || now()), Number(input.quorum_percent ?? 50), now()]
  );
  const rows = await querySql(`SELECT * FROM agm_meetings WHERE id = ? LIMIT 1`, [meetingId]);
  return rows[0];
}

export async function addResolution(
  societyId: string,
  meetingId: string,
  input: { text: string; kind?: string; threshold_percent?: number }
): Promise<{ ok: boolean; error?: string; resolution?: Record<string, unknown> }> {
  const meetings = await querySql(`SELECT * FROM agm_meetings WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, meetingId]);
  if (!meetings[0]) return { ok: false, error: 'meeting not found' };
  if (String(meetings[0].status) !== 'OPEN') return { ok: false, error: 'meeting is closed, resolutions cannot be added' };
  const kind = String(input.kind || 'ORDINARY').toUpperCase();
  const resolutionId = id('res');
  await executeSql(
    `INSERT INTO agm_resolutions (id, meeting_id, society_id, text, kind, threshold_percent) VALUES (?, ?, ?, ?, ?, ?)`,
    [
      resolutionId,
      meetingId,
      societyId,
      String(input.text || ''),
      kind,
      Number(input.threshold_percent ?? (kind === 'SPECIAL' ? 75 : 50)),
    ]
  );
  const rows = await querySql(`SELECT * FROM agm_resolutions WHERE id = ? LIMIT 1`, [resolutionId]);
  return { ok: true, resolution: rows[0] };
}

/**
 * One flat, one vote. A flat may change its mind while the meeting is open, which is what a show of
 * hands allows in the hall; the last vote stands and the timestamp records when.
 */
/**
 * The flats that may vote. The residents register is the colony's own list of flats, so it is
 * the authority; portal logins only fall back in for a colony that has not filled the register
 * yet. A vote from a flat nobody recognises is not a vote, it is a spoof.
 */
export async function votingFlats(societyId: string): Promise<string[]> {
  const fromRegister = await querySql(
    `SELECT DISTINCT UPPER(unit) AS u FROM residents WHERE society_id = ? AND unit IS NOT NULL AND unit != ''`,
    [societyId]
  );
  const units = fromRegister.map((r) => String(r.u)).filter(Boolean);
  if (units.length > 0) return units;
  const fromLogins = await querySql(
    `SELECT DISTINCT UPPER(unit) AS u FROM portal_users WHERE society_id = ? AND role = 'resident' AND unit IS NOT NULL AND unit != ''`,
    [societyId]
  );
  return fromLogins.map((r) => String(r.u)).filter(Boolean);
}

export async function castVote(
  societyId: string,
  resolutionId: string,
  unit: string,
  choice: string
): Promise<{ ok: boolean; error?: string; vote?: Record<string, unknown> }> {
  const verdict = String(choice || '').toUpperCase();
  if (!['FOR', 'AGAINST', 'ABSTAIN'].includes(verdict)) return { ok: false, error: 'choice must be FOR, AGAINST or ABSTAIN' };
  const resolutions = await querySql(`SELECT * FROM agm_resolutions WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, resolutionId]);
  if (!resolutions[0]) return { ok: false, error: 'resolution not found' };
  const meetings = await querySql(`SELECT * FROM agm_meetings WHERE id = ? LIMIT 1`, [String(resolutions[0].meeting_id)]);
  if (!meetings[0] || String(meetings[0].status) !== 'OPEN') return { ok: false, error: 'voting is closed for this meeting' };
  const cleanUnit = String(unit || '').trim().toUpperCase();
  if (!cleanUnit) return { ok: false, error: 'a flat number is required to vote' };
  const flats = await votingFlats(societyId);
  if (flats.length > 0 && !flats.includes(cleanUnit)) {
    return { ok: false, error: `${cleanUnit} is not a flat on this society register, so it cannot vote.` };
  }

  const existing = await querySql(`SELECT * FROM agm_votes WHERE resolution_id = ? AND UPPER(unit) = ? LIMIT 1`, [
    resolutionId,
    cleanUnit,
  ]);
  if (existing[0]) {
    await executeSql(`UPDATE agm_votes SET choice = ?, voted_at = ? WHERE id = ?`, [verdict, now(), String(existing[0].id)]);
    const rows = await querySql(`SELECT * FROM agm_votes WHERE id = ? LIMIT 1`, [String(existing[0].id)]);
    return { ok: true, vote: rows[0] };
  }
  const voteId = id('vote');
  await executeSql(`INSERT INTO agm_votes (id, resolution_id, society_id, unit, choice, voted_at) VALUES (?, ?, ?, ?, ?, ?)`, [
    voteId,
    resolutionId,
    societyId,
    cleanUnit,
    verdict,
    now(),
  ]);
  const rows = await querySql(`SELECT * FROM agm_votes WHERE id = ? LIMIT 1`, [voteId]);
  return { ok: true, vote: rows[0] };
}

export interface ResolutionResult {
  resolution_id: string;
  text: string;
  kind: string;
  threshold_percent: number;
  for: number;
  against: number;
  abstain: number;
  cast: number;
  eligible: number;
  quorum_met: boolean;
  percent_for: number;
  passed: boolean;
}

/**
 * A vote entered by mistake, or from a flat that had no right to cast it, has to be removable -
 * otherwise a secretary's typo stands in the minutes for ever. The removal is written to the
 * admin audit trail, so a voided vote leaves a trace instead of quietly disappearing.
 */
export async function voidVote(
  societyId: string,
  voteId: string,
  actor: string
): Promise<{ ok: boolean; error?: string; vote?: Record<string, unknown> }> {
  const rows = await querySql(`SELECT * FROM agm_votes WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, voteId]);
  if (!rows[0]) return { ok: false, error: 'vote not found' };
  const vote = rows[0];
  const resolutions = await querySql(`SELECT * FROM agm_resolutions WHERE id = ? LIMIT 1`, [String(vote.resolution_id)]);
  const meetings = resolutions[0]
    ? await querySql(`SELECT * FROM agm_meetings WHERE id = ? LIMIT 1`, [String(resolutions[0].meeting_id)])
    : [];
  if (meetings[0] && String(meetings[0].status) === 'CLOSED') {
    return { ok: false, error: 'the meeting is closed, so its votes are part of the record' };
  }
  await executeSql(`DELETE FROM agm_votes WHERE id = ?`, [voteId]);
  await logAdminAction({
    societyId,
    actor: actor || 'admin',
    method: 'DELETE',
    path: `/api/compliance/agm/vote/${voteId}`,
    summary: `Voided a ${String(vote.choice)} vote from ${String(vote.unit)}`,
  });
  return { ok: true, vote };
}

/** The result a secretary has to read out, computed from the votes rather than typed in. */
export async function meetingResult(societyId: string, meetingId: string): Promise<{
  meeting: Record<string, unknown> | null;
  eligible_flats: number;
  quorum_met: boolean;
  resolutions: ResolutionResult[];
}> {
  const meetings = await querySql(`SELECT * FROM agm_meetings WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, meetingId]);
  if (!meetings[0]) return { meeting: null, eligible_flats: 0, quorum_met: false, resolutions: [] };
  const eligible = (await votingFlats(societyId)).length || 1;
  const resolutions = await querySql(`SELECT * FROM agm_resolutions WHERE society_id = ? AND meeting_id = ? ORDER BY rowid`, [
    societyId,
    meetingId,
  ]);

  const out: ResolutionResult[] = [];
  let distinctVoters = 0;
  const voters = new Set<string>();
  for (const r of resolutions) {
    const votes = await querySql(`SELECT UPPER(unit) AS unit, choice FROM agm_votes WHERE resolution_id = ?`, [String(r.id)]);
    let forCount = 0;
    let againstCount = 0;
    let abstain = 0;
    for (const v of votes) {
      voters.add(String(v.unit));
      const choice = String(v.choice);
      if (choice === 'FOR') forCount += 1;
      else if (choice === 'AGAINST') againstCount += 1;
      else abstain += 1;
    }
    const cast = forCount + againstCount + abstain;
    const percentFor = cast > 0 ? Math.round((forCount / cast) * 1000) / 10 : 0;
    out.push({
      resolution_id: String(r.id),
      text: String(r.text || ''),
      kind: String(r.kind || 'ORDINARY'),
      threshold_percent: Number(r.threshold_percent || 50),
      for: forCount,
      against: againstCount,
      abstain,
      cast,
      eligible,
      quorum_met: cast >= Math.ceil((Number(meetings[0].quorum_percent || 50) / 100) * eligible),
      percent_for: percentFor,
      passed: cast > 0 && percentFor >= Number(r.threshold_percent || 50),
    });
  }
  distinctVoters = voters.size;
  const quorumMet = distinctVoters >= Math.ceil((Number(meetings[0].quorum_percent || 50) / 100) * eligible);
  return { meeting: meetings[0], eligible_flats: eligible, quorum_met: quorumMet, resolutions: out };
}

/** Closing is one way: after this, no vote can be added or changed. */
export async function closeMeeting(societyId: string, meetingId: string): Promise<{ ok: boolean; error?: string }> {
  const meetings = await querySql(`SELECT * FROM agm_meetings WHERE society_id = ? AND id = ? LIMIT 1`, [societyId, meetingId]);
  if (!meetings[0]) return { ok: false, error: 'meeting not found' };
  if (String(meetings[0].status) === 'CLOSED') return { ok: true };
  await executeSql(`UPDATE agm_meetings SET status = 'CLOSED', closed_at = ? WHERE id = ?`, [now(), meetingId]);
  return { ok: true };
}

export async function listMeetings(societyId: string): Promise<Record<string, unknown>[]> {
  return await querySql(`SELECT * FROM agm_meetings WHERE society_id = ? ORDER BY created_at DESC LIMIT 20`, [societyId]);
}
