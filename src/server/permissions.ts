import { Request, Response, NextFunction } from 'express';

import { roleOf, ColonyRole } from './authority.js';

/**
 * Who may use which part of the colony API.
 *
 * OWNER 17 Dec 2026: "hr colony mai admin hota hai unke paas sb ka access hota hai,
 * guard ke paas sirf guard wala feature ka hota hai, aur resident ke paas resident ka
 * hota hai. yaha pr wo logic ni bna hai guard ho yaa resident yaa admin sb access kr
 * rahe hai hr features iss se colony ki safety danger mai ho jati hai."
 *
 * He is right, and the hole was structural: every /api route was reachable by every
 * token, so a resident or a guard could read the treasury, the staff roster, the SQL
 * export and the whole colony's resident list just by calling the endpoint. The only
 * thing the old model protected was hardware control (denyControl).
 *
 * The rule is now deny-by-default and lives in ONE table: a surface is listed for a
 * role only when that role genuinely needs it. A route that nobody listed is refused
 * for guards and residents, so a new endpoint can never silently leak again.
 */

export type { ColonyRole };

/** Everything under /api that is reachable without a colony token. */
const PUBLIC_PREFIXES = [
  'health',
  'ping',
  'auth/',
  'colonies/lookup',
  'colonies/unlock',
  'colony/login',
  'societies',
  // Razorpay calls this one itself; the signature is what proves it is Razorpay.
  'payments/razorpay/webhook',
  // The website's enquiry form has no colony token; it stores a lead and nothing else.
  'public/leads',
  // Meta calls the WhatsApp bot itself; the hub verify token and the HMAC are what prove it is Meta.
  'whatsapp/webhook',
];

interface Rule {
  /** HTTP methods allowed; '*' means every method. */
  methods: string[];
  /** Sub-paths denied even though the surface is allowed. */
  deny?: string[];
}

/**
 * RESIDENT (owner/tenant): their own flat, dues, visitors, tickets, notices, amenities
 * and the alarms that concern their safety. No treasury, no staff, no other flats, no
 * hardware, no SQL, no site console.
 */
const RESIDENT: Record<string, Rule> = {
  colony: { methods: ['GET'] },
  notices: { methods: ['GET'] },
  complaints: { methods: ['GET', 'POST'] },
  invoices: { methods: ['GET', 'POST'] },
  'facility-bookings': { methods: ['GET', 'POST'] },
  // A resident pays their own bills and clubhouse slots through Razorpay. The keys and the
  // platform plan stay with the admin, so those two paths are denied inside the surface.
  payments: {
    methods: ['GET', 'POST'],
    // A resident pays their own bill. Moving a society's money, refunding it or starting a mandate
    // is the committee's act, so every one of those paths is closed to a resident token.
    deny: [
      'razorpay/settings',
      'razorpay/society-keys',
      'razorpay/orders',
      'settlement',
      'payouts/account',
      'payouts/transfer',
      'refunds',
      'recurring',
      'recurring/mandate',
      'recurring/cancel',
    ],
  },
  'visitor-invites': { methods: ['GET', 'POST'] },
  visitors: { methods: ['GET'] },
  deliveries: { methods: ['GET'] },
  // OWNER 18 Dec: a resident pre-approves their own delivery and reads their own code and status.
  // The gate's queue, the search across every flat and the delivery-boy roster are not theirs.
  gate: {
    methods: ['GET', 'POST'],
    deny: ['delivery/lookup', 'delivery/queue', 'delivery/walk-in', 'delivery/events', 'agents', 'agents/lookup'],
  },
  'security/alerts': { methods: ['GET'] },
  notifications: { methods: ['GET', 'POST'] },
  residents: { methods: ['GET'] },
  guards: { methods: [] },
  // OWNER 17 Dec: "resident aur guard ke paas sirf uska video aayega live feed ka aur alarm hoga" -
  // the live feed is a read, the control stays with the admin.
  cctv: { methods: ['GET'] },
  // OWNER 17 Dec: an alarm is only worth the person who sees it in time, so a resident and a
  // guard may read the alarm board and acknowledge an alarm - nothing else of the treasury.
  alarms: { methods: ['GET', 'POST'] },
  // Daily ops a resident genuinely does: their own vehicle, their own papers, their parcel code.
  // The roster, the AMC contracts and the gate's own staff scanner stay with the admin and guard.
  ops: {
    methods: ['GET', 'POST'],
    deny: ['staff', 'staff/scan', 'staff/entries', 'amc', 'cameras/heartbeat', 'cameras/offline'],
  },
  // Booking a clubhouse slot is a resident act, and paying for it is theirs too. The amenity price
  // list stays an admin decision, so writing it is not in this table.
  amenities: { methods: ['GET'] },
  'amenity-bookings': { methods: ['GET', 'POST'] },
  // Consent and voting are the resident's own acts; the drone logbook and evidence exports are not.
  compliance: {
    methods: ['GET', 'POST'],
    deny: ['drone/logbook', 'drone/takeoff', 'cctv/custody', 'consent/register'],
  },
  bills: { methods: ['GET', 'POST'] },
  receipts: { methods: ['GET'] },
  'bill-types': { methods: ['GET'] },
  // Their own phone registers for push, and their own flat's paperwork is theirs to see.
  notify: { methods: ['GET', 'POST', 'DELETE'] },
  my: { methods: ['GET', 'POST'] },
  // Requesting an NOC is a resident act; approving one is not, and that route is admin only.
  tenancy: { methods: ['POST'], deny: ['agreements', 'verifications', 'moves'] },
};

/**
 * GUARD: the gate. Visitor passes, deliveries, checkpoints, duty, face verification,
 * raising an alarm or an incident, live camera view. Nothing financial, no hardware
 * control, no site console.
 */
const GUARD: Record<string, Rule> = {
  guard: { methods: ['GET', 'POST', 'PUT'] },
  visitors: { methods: ['GET', 'POST', 'PUT'] },
  'visitor-invites': { methods: ['GET', 'POST'] },
  deliveries: { methods: ['GET', 'POST', 'PUT'] },
  // The gate's delivery desk: search, walk-in with a photo, the OTP check, the roster, the log.
  gate: { methods: ['GET', 'POST'] },
  'security/alerts': { methods: ['GET', 'POST'] },
  'security/incidents': { methods: ['GET', 'POST'] },
  alarms: { methods: ['GET', 'POST'] },
  // The gate's daily work: release a parcel against its code, scan a staff pass, log camera pings.
  ops: { methods: ['GET', 'POST'], deny: ['amc', 'documents'] },
  // The guard is the one who takes the TDS reading when the tanker arrives.
  'water-tankers': { methods: ['GET', 'POST'] },
  cctv: { methods: ['GET'] },
  notices: { methods: ['GET'] },
  colony: { methods: ['GET'] },
  notifications: { methods: ['GET', 'POST'] },
  residents: { methods: ['GET'] },
  guards: { methods: ['GET'] },
  'facility-bookings': { methods: ['GET'] },
  'bill-types': { methods: ['GET'] },
  // The gate registers its own device for push, so an alarm reaches the cabin too.
  notify: { methods: ['GET', 'POST', 'DELETE'] },
};

const ROLE_TABLE: Record<Exclude<ColonyRole, 'admin'>, Record<string, Rule>> = {
  resident: RESIDENT,
  guard: GUARD,
};

/** `/api/society-panel/stats` -> `society-panel`; `/api/guard/scan` -> `guard`. */
export function surfaceOf(path: string): string {
  const clean = String(path || '').replace(/^\/?api\/?/, '').replace(/^\//, '');
  const parts = clean.split('/');
  const first = parts[0] || '';
  const second = parts[1] || '';
  if (first === 'security' && second) return `security/${second}`;
  if (first === 'colonies' && second) return `colonies/${second}`;
  return first;
}

export function isPublicPath(path: string): boolean {
  const clean = String(path || '').replace(/^\/?api\/?/, '').replace(/^\//, '');
  return PUBLIC_PREFIXES.some((p) => clean === p.replace(/\/$/, '') || clean.startsWith(p));
}

/** Paths a role may use beyond its surface table, because they are the role's own act. */
const ROLE_EXTRA_PATHS: Record<string, string[]> = {
  resident: ['residents/bind'],
};

/** True when this role may call this surface with this method. */
export function roleMayUse(role: ColonyRole, path: string, method: string): boolean {
  if (role === 'admin') return true;
  if (isPublicPath(path)) return true;
  const clean = String(path || '').replace(/^\/?api\/?/, '').replace(/^\//, '');
  if ((ROLE_EXTRA_PATHS[role] || []).includes(clean)) return true;
  const rule = ROLE_TABLE[role]?.[surfaceOf(path)];
  if (!rule) return false;
  const verb = String(method || 'GET').toUpperCase();
  if (!(rule.methods.includes('*') || rule.methods.includes(verb))) return false;
  // The deny list is written relative to the surface: for `/api/ops/staff` the surface is `ops`
  // and the remainder is `staff`. Express strips the `/api` mount, so the remainder has to be
  // taken from the cleaned path rather than from the raw one, or a deny entry never matches.
  const segments = clean.split('/');
  const surfaceSegments = surfaceOf(path).split('/').length;
  const sub = segments.slice(surfaceSegments).join('/');
  if (rule.deny && rule.deny.some((d) => sub === String(d).replace(/^\//, ''))) return false;
  return true;
}

/** The surface list a role may use, so the app can build its menus from the server. */
export function surfacesFor(role: ColonyRole): string[] {
  if (role === 'admin') return ['*'];
  return Object.keys(ROLE_TABLE[role] || {});
}

const DENIAL: Record<ColonyRole, string> = {
  admin: '',
  guard:
    'This is the gate console. The treasury, the resident directory, the site console and device control belong to the society admin.',
  resident:
    'Your portal shows your flat, your dues, your visitors and your tickets. The guard console, the treasury and device control belong to the society admin.',
};

/**
 * The gate every /api request passes through. A request with no colony token is the
 * owner's own web console and keeps its existing access; a token is held to its role.
 */
export async function colonyRoleGate(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const path = String(req.path || '');
    if (isPublicPath(path)) {
      next();
      return;
    }
    const role = await roleOf(req);
    if (roleMayUse(role, path, req.method)) {
      next();
      return;
    }
    res.status(403).json({
      error: 'ROLE_FORBIDDEN',
      role,
      surface: surfaceOf(path),
      message: DENIAL[role] || 'This section is not open to your role.',
    });
  } catch {
    // Never fail open: an unreadable token is not an admin.
    res.status(403).json({ error: 'ROLE_UNVERIFIED', message: "Could not verify this device's role." });
  }
}
