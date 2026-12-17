
/**
 * Multi-colony layer for smartaisociety.
 *
 * Every terminal is scoped to a colony. A colony is opened with its public
 * colony code and the access code issued by that colony's admin. The demo
 * colony ("New York City Indore") is the only one that ships with fully
 * demo content; every other colony starts empty and is filled by its admin.
 */
import crypto from 'crypto';
import { querySql, executeSql } from './db.js';
import { issueColonyToken, normalizeRole, ColonyRole, WireRole } from './authority.js';

export const DEMO_SOCIETY_ID = 'soc_nyc_indore';
export const DEMO_COLONY_CODE = 'NYC-INDORE';
export const DEMO_ACCESS_CODE = 'DEMO2026';
const TOKEN_SECRET = process.env.COLONY_SECRET || 'smartaisociety-colony-layer-2026';

export type ColonyRow = Record<string, unknown>;

/* ------------------------------------------------------------------ *
 * schema
 * ------------------------------------------------------------------ */

async function tableColumns(table: string): Promise<string[]> {
  const rows = await querySql(`PRAGMA table_info(${table})`);
  return rows.map((r) => String((r as Record<string, unknown>).name));
}

async function addColumn(table: string, column: string, ddl: string, existing: string[]) {
  if (existing.includes(column)) return;
  await executeSql(`ALTER TABLE ${table} ADD COLUMN ${column} ${ddl}`);
}

export async function ensureColonyLayer(): Promise<void> {
  const societyCols = await tableColumns('societies');
  const wanted: Array<[string, string]> = [
    ['colony_code', 'TEXT'],
    ['access_code', 'TEXT'],
    ['is_demo', 'INTEGER DEFAULT 0'],
    ['tagline', 'TEXT'],
    ['logo_url', 'TEXT'],
    ['hero_image_url', 'TEXT'],
    ['timezone', "TEXT DEFAULT 'Asia/Kolkata'"],
    ['config_json', 'TEXT'],
  ];
  for (const [column, ddl] of wanted) {
    await addColumn('societies', column, ddl, societyCols);
  }

  await executeSql(`
    CREATE TABLE IF NOT EXISTS cctv_cameras (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      name TEXT NOT NULL,
      location TEXT,
      zone TEXT,
      stream_url TEXT,
      stream_type TEXT DEFAULT 'HLS',
      status TEXT DEFAULT 'ONLINE',
      is_recording INTEGER DEFAULT 1,
      resolution TEXT DEFAULT '1080p',
      ptz_enabled INTEGER DEFAULT 0,
      sort_order INTEGER DEFAULT 0,
      last_seen TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);

  await executeSql(`
    CREATE TABLE IF NOT EXISTS drone_configs (
      id TEXT PRIMARY KEY,
      society_id TEXT UNIQUE NOT NULL,
      callsign TEXT,
      model TEXT,
      manufacturer TEXT,
      serial_number TEXT,
      protocol TEXT,
      stream_url TEXT,
      stream_type TEXT DEFAULT 'MP4',
      home_lat REAL,
      home_lng REAL,
      home_label TEXT,
      geofence_radius_meters INTEGER DEFAULT 600,
      max_altitude_meters INTEGER DEFAULT 120,
      rth_altitude_meters INTEGER DEFAULT 60,
      low_battery_pct INTEGER DEFAULT 25,
      thermal_enabled INTEGER DEFAULT 1,
      obstacle_avoidance INTEGER DEFAULT 1,
      auto_dispatch INTEGER DEFAULT 1,
      patrol_zones TEXT,
      patrol_routes TEXT,
      status TEXT DEFAULT 'DOCKED_CHARGING',
      updated_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);

  // backfill colony codes for societies created before the colony layer
  const missing = await querySql(
    `SELECT id, subdomain FROM societies WHERE colony_code IS NULL OR colony_code = ''`
  );
  for (const row of missing) {
    const id = String(row.id);
    const code = id === DEMO_SOCIETY_ID
      ? DEMO_COLONY_CODE
      : String(row.subdomain || id).toUpperCase().replace(/[^A-Z0-9]+/g, '-');
    await executeSql(`UPDATE societies SET colony_code = ? WHERE id = ?`, [code, id]);
  }

  await executeSql(
    `UPDATE societies SET is_demo = 0 WHERE is_demo IS NULL`
  );

  const noAccess = await querySql(
    `SELECT id FROM societies WHERE access_code IS NULL OR access_code = ''`
  );
  for (const row of noAccess) {
    const id = String(row.id);
    await executeSql(`UPDATE societies SET access_code = ? WHERE id = ?`, [
      id === DEMO_SOCIETY_ID ? DEMO_ACCESS_CODE : 'COLONY-2026',
      id,
    ]);
  }

  await seedDemoColony();
  await ensureDroneConfig('soc_pg_982');
  await ensureDroneConfig(DEMO_SOCIETY_ID);
  await ensureDemoCameras();
}

/* ------------------------------------------------------------------ *
 * demo colony
 * ------------------------------------------------------------------ */

const DEMO_STREAMS = [
  'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
  'https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4',
  'https://www.w3schools.com/html/mov_bbb.mp4',
  'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoyrides.mp4',
];

async function seedDemoColony(): Promise<void> {
  const existing = await querySql(`SELECT id FROM societies WHERE id = ?`, [DEMO_SOCIETY_ID]);
  if (existing.length > 0) return;

  await executeSql(
    `INSERT INTO societies (
       id, name, subdomain, custom_domain, is_custom_domain_active, registration_number,
       gstin, address, city, pincode, total_flats, total_blocks, primary_color,
       secondary_color, logo_emblem, admin_name, admin_email, admin_phone, admin_role,
       temporary_password, ssl_status, status, colony_code, access_code, is_demo,
       tagline, timezone
     ) VALUES (
       ?, 'New York City Indore', 'newyorkcity-indore', 'portal.newyorkcityindore.in', 1,
       'MP/RWA/2024/3391-C', '23AABCN3391K1Z9', 'Plot 12, Scheme 54, Vijay Nagar Main Road',
       'Indore, Madhya Pradesh', '452010', 240, 3, '#06B6D4', '#2563EB', 'NY',
       'Aarav Mehta', 'president@newyorkcityindore.in', '+91 98260 44112', 'President',
       'NYC-INDORE-2026', 'active', 'live', ?, ?, 1,
       'Demo colony: every terminal, feed and alarm is running on sample data',
       'Asia/Kolkata'
     )`,
    [DEMO_SOCIETY_ID, DEMO_COLONY_CODE, DEMO_ACCESS_CODE]
  );

  const S = DEMO_SOCIETY_ID;

  const residents: Array<[string, string, string, string, string, string, string, string]> = [
    ['res_nyc_1', 'M-101', 'Tower Manhattan', 'Rohan Deshmukh', 'Owner', '+91 98260 11001', 'rohan.d@example.com', 'B1-P01'],
    ['res_nyc_2', 'M-102', 'Tower Manhattan', 'Ishita Rathore', 'Tenant', '+91 98260 11002', 'ishita.r@example.com', 'B1-P02'],
    ['res_nyc_3', 'M-203', 'Tower Manhattan', 'Kabir Sethi', 'Owner', '+91 98260 11003', 'kabir.s@example.com', 'B1-P03'],
    ['res_nyc_4', 'M-304', 'Tower Manhattan', 'Ananya Joshi', 'Owner', '+91 98260 11004', 'ananya.j@example.com', 'B1-P04'],
    ['res_nyc_5', 'B-101', 'Tower Brooklyn', 'Vivaan Agarwal', 'Owner', '+91 98260 11005', 'vivaan.a@example.com', 'B2-P11'],
    ['res_nyc_6', 'B-204', 'Tower Brooklyn', 'Meera Trivedi', 'Tenant', '+91 98260 11006', 'meera.t@example.com', 'B2-P12'],
    ['res_nyc_7', 'B-305', 'Tower Brooklyn', 'Aditya Chouhan', 'Owner', '+91 98260 11007', 'aditya.c@example.com', 'B2-P13'],
    ['res_nyc_8', 'B-402', 'Tower Brooklyn', 'Sanya Kulkarni', 'Owner', '+91 98260 11008', 'sanya.k@example.com', 'B2-P14'],
    ['res_nyc_9', 'Q-102', 'Tower Queens', 'Neel Bhandari', 'Owner', '+91 98260 11009', 'neel.b@example.com', 'B3-P21'],
    ['res_nyc_10', 'Q-203', 'Tower Queens', 'Riya Malviya', 'Tenant', '+91 98260 11010', 'riya.m@example.com', 'B3-P22'],
    ['res_nyc_11', 'Q-304', 'Tower Queens', 'Harsh Vardhan', 'Owner', '+91 98260 11011', 'harsh.v@example.com', 'B3-P23'],
    ['res_nyc_12', 'Q-405', 'Tower Queens', 'Tanvi Solanki', 'Owner', '+91 98260 11012', 'tanvi.s@example.com', 'B3-P24'],
  ];
  for (const r of residents) {
    await executeSql(
      `INSERT INTO residents (id, society_id, unit, block, owner_name, resident_type, phone, email, parking_slot, has_pets, status)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 'Active')`,
      [r[0], S, r[1], r[2], r[3], r[4], r[5], r[6], r[7]]
    );
  }

  const invoices: Array<[string, string, number, number, number, string]> = [
    ['M-101', 'Rohan Deshmukh', 3200, 1450, 880, 'Paid'],
    ['M-102', 'Ishita Rathore', 2800, 1180, 720, 'Pending'],
    ['M-203', 'Kabir Sethi', 3200, 1520, 910, 'Paid'],
    ['M-304', 'Ananya Joshi', 2600, 990, 640, 'Pending'],
    ['B-101', 'Vivaan Agarwal', 3400, 1610, 960, 'Paid'],
    ['B-204', 'Meera Trivedi', 2800, 1240, 700, 'Pending'],
    ['B-305', 'Aditya Chouhan', 3100, 1390, 860, 'Pending'],
    ['B-402', 'Sanya Kulkarni', 3600, 1720, 1020, 'Paid'],
    ['Q-102', 'Neel Bhandari', 2900, 1150, 690, 'Paid'],
    ['Q-203', 'Riya Malviya', 2700, 1080, 650, 'Pending'],
    ['Q-304', 'Harsh Vardhan', 3300, 1480, 900, 'Paid'],
    ['Q-405', 'Tanvi Solanki', 3000, 1320, 810, 'Pending'],
  ];
  let idx = 0;
  for (const [unit, name, maint, elec, water, status] of invoices) {
    idx += 1;
    const total = maint + elec + water;
    const paid = status === 'Paid';
    await executeSql(
      `INSERT INTO utility_invoices (id, society_id, unit, resident_name, billing_period, due_date, status,
        society_maintenance_amount, electricity_dg_amount, water_utility_amount, total_amount,
        paid_at, payment_method, transaction_id, receipt_hash)
       VALUES (?, ?, ?, ?, 'December 2026', '2026-12-31', ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        `inv_nyc_${idx}`, S, unit, name, status, maint, elec, water, total,
        paid ? '2026-12-08 10:22:00' : null,
        paid ? (idx % 2 === 0 ? 'UPI' : 'Credit Card') : null,
        paid ? `TXN-NYC-${1000 + idx}` : null,
        paid ? `SHA256-NYC-${idx}9F21` : null,
      ]
    );
  }

  const complaints: Array<[string, string, string, string, string, string, string, string, string]> = [
    ['M-102', 'Ishita Rathore', 'Plumbing', 'Kitchen sink draining slowly', 'Water backs up in the kitchen sink after every wash cycle.', 'Medium', 'In Progress', 'Suresh Plumber', 'Drain snake run, trap cleared.'],
    ['B-204', 'Meera Trivedi', 'Electrical', 'Lift lobby light flickering', 'Ceiling panel in Tower Brooklyn 2nd floor lobby flickers at night.', 'Low', 'Open', 'Ramesh Electrician', ''],
    ['Q-304', 'Harsh Vardhan', 'Housekeeping', 'Wet waste not collected', 'Wet waste bin on 3rd floor was skipped this morning.', 'Medium', 'Open', 'Housekeeping Desk', ''],
    ['M-203', 'Kabir Sethi', 'Security', 'Unknown vehicle in B1', 'A white hatchback without sticker has been parked in B1 since last night.', 'High', 'Resolved', 'Guard Ram Singh', 'Vehicle traced to a guest of M-101, sticker issued.'],
    ['B-402', 'Sanya Kulkarni', 'Civil', 'Bathroom seepage on ceiling', 'Seepage patch spreading on the bathroom ceiling below the 5th floor.', 'High', 'In Progress', 'Civil Contractor', ''],
    ['Q-102', 'Neel Bhandari', 'Electrical', 'EV charger not starting', 'B3 EV bay charger shows ready but does not start charging.', 'Medium', 'Open', 'Ramesh Electrician', ''],
  ];
  let c = 0;
  for (const row of complaints) {
    c += 1;
    await executeSql(
      `INSERT INTO complaints (id, society_id, unit, resident_name, category, title, description, priority, status, assigned_to, resolution_notes, created_at, resolved_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        `cmp_nyc_${c}`, S, row[0], row[1], row[2], row[3], row[4], row[5], row[6], row[7],
        row[8] || null, `2026-12-${String(9 + c).padStart(2, '0')} 09:${10 + c}:00`,
        row[6] === 'Resolved' ? `2026-12-${String(10 + c).padStart(2, '0')} 17:00:00` : null,
      ]
    );
  }

  const notices: Array<[string, string, string, string, string, string]> = [
    ['AGM 2026 Notice', 'Meeting', 'The annual general body meeting will be held on 21 December 2026 at 10:30 AM in the Clubhouse banquet hall. Audit statements and the drone patrol budget will be tabled.', 'Important', 'Managing Committee', '2026-12-21'],
    ['Drone patrol window', 'Security', 'Aerial perimeter patrol runs every night between 10:00 PM and 5:00 AM. Please keep balcony lights off during thermal sweeps.', 'Important', 'Chief Security Officer', '2027-01-31'],
    ['Tank cleaning - Tower Queens', 'Maintenance', 'Overhead tanks of Tower Queens will be cleaned on 19 December from 10:00 AM to 2:00 PM. Supply continues through the booster line.', 'Normal', 'Estate Manager', '2026-12-19'],
    ['EV bay dynamic load sharing', 'General', 'B3 EV bays are now on dynamic load sharing. Register your vehicle RFID at the estate office to activate charging.', 'Normal', 'Green Township Committee', '2027-03-31'],
    ['Winter cultural evening', 'Event', 'Join the winter cultural evening on 27 December at the central lawn, followed by dinner. Complimentary for all registered residents.', 'Normal', 'Cultural Secretary', '2026-12-27'],
  ];
  let n = 0;
  for (const row of notices) {
    n += 1;
    await executeSql(
      `INSERT INTO society_notices (id, society_id, title, category, content, priority, posted_by, valid_until, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`not_nyc_${n}`, S, row[0], row[1], row[2], row[3], row[4], row[5], `2026-12-${String(8 + n).padStart(2, '0')} 11:00:00`]
    );
  }

  const bookings: Array<[string, string, string, string, string, string, number]> = [
    ['B-402', 'Sanya Kulkarni', 'Clubhouse Party Hall', '2026-12-24', '06:00 PM - 10:30 PM', 'Confirmed', 4500],
    ['M-101', 'Rohan Deshmukh', 'Tennis Court #1', '2026-12-19', '07:00 AM - 08:30 AM', 'Confirmed', 250],
    ['Q-203', 'Riya Malviya', 'Swimming Pool (Kids Slot)', '2026-12-20', '04:00 PM - 05:00 PM', 'Pending', 150],
  ];
  let b = 0;
  for (const row of bookings) {
    b += 1;
    await executeSql(
      `INSERT INTO facility_bookings (id, society_id, unit, resident_name, facility_name, booking_date, time_slot, status, fee_amount, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`bkg_nyc_${b}`, S, row[0], row[1], row[2], row[3], row[4], row[5], row[6], '2026-12-10 12:00:00']
    );
  }

  const deliveries: Array<[string, string, string, string, string, string, string]> = [
    ['B-402', 'Zomato', '4417', 'Pre-Approved', 'Allow to Doorstep', 'Food parcel. Ring the bell once.', 'Today, 8:30 PM - 9:00 PM'],
    ['M-102', 'Amazon', '9053', 'Pre-Approved', 'Leave at Gate', 'Carton box. Keep with Gate 1 locker #14.', 'Today, by 9:00 PM'],
    ['Q-304', 'Blinkit', '7712', 'Admitted', 'Allow to Doorstep', 'Groceries, hand over to resident.', 'Today, 7:00 PM - 7:30 PM'],
    ['B-204', 'Swiggy', '3391', 'Pre-Approved', 'Leave at Gate', 'Keep at security desk, resident will collect.', 'Today, 9:15 PM - 9:45 PM'],
  ];
  let d = 0;
  for (const row of deliveries) {
    d += 1;
    await executeSql(
      `INSERT INTO deliveries (id, society_id, unit, carrier, passcode, status, permission, notes, expected_window, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`del_nyc_${d}`, S, row[0], row[1], row[2], row[3], row[4], row[5], row[6], '2026-12-16 18:00:00']
    );
  }

  const visitors: Array<[string, string, string, string, string, string, string]> = [
    ['M-101', 'Manav Bhatia', '+91 98111 22001', 'Guest', 'MP-09-CX-4412', 'Inside', 'Gate 01 - Main Entrance'],
    ['B-402', 'Sunil Electrician', '+91 98111 22002', 'Service / Vendor', 'MP-09-EX-1102', 'Inside', 'Gate 02 - Service Gate'],
    ['Q-203', 'Rakesh Yadav', '+91 98111 22003', 'Cab Driver', 'MP-09-TX-7781', 'Inside', 'Gate 01 - Main Entrance'],
    ['M-304', 'Priya Nair', '+91 98111 22004', 'Guest', 'Pedestrian', 'Inside', 'Gate 03 - Pedestrian'],
    ['B-305', 'Dunzo Rider', '+91 98111 22005', 'Delivery', 'MP-09-DL-3320', 'Inside', 'Gate 02 - Service Gate'],
  ];
  let v = 0;
  for (const row of visitors) {
    v += 1;
    await executeSql(
      `INSERT INTO premises_visitors (id, society_id, unit, visitor_name, visitor_phone, visitor_type, vehicle_number, status, entry_gate, entry_time)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`vis_nyc_${v}`, S, row[0], row[1], row[2], row[3], row[4], row[5], row[6], '2026-12-16 18:20:00']
    );
  }

  const invites: Array<[string, string, string, string, string, string, string, string]> = [
    ['B-402', 'Sanya Kulkarni', 'Karan Mehra', '+91 98765 43210', 'Guest', '9911', '10:00 AM', '09:00 PM'],
    ['M-102', 'Ishita Rathore', 'Kishore Sharma', '+91 98765 43211', 'Personal Guest', '7842', '06:00 PM', '11:00 PM'],
    ['Q-304', 'Harsh Vardhan', 'Rajesh Carpenter', '+91 98765 43212', 'Service / Vendor', '1926', '09:00 AM', '06:00 PM'],
  ];
  let i = 0;
  for (const row of invites) {
    i += 1;
    await executeSql(
      `INSERT INTO visitor_invites (id, society_id, unit, resident_name, resident_phone, visitor_name, visitor_phone,
        visitor_type, company, otp_code, vehicle_number, valid_from, valid_until, status, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Pending_Verification', ?)`,
      [`inv_nyc_${i}`, S, row[0], row[1], '+91 98260 11000', row[2], row[3], row[4], row[4], row[5], 'MP-09-AZ-9912', row[6], row[7], '2026-12-16 09:00:00']
    );
  }

  await executeSql(
    `INSERT INTO security_alerts (id, society_id, guard_id, guard_name, alert_type, severity, location, description, intruder_details, status, created_at)
     VALUES (?, ?, 'guard_01', 'Ram Singh', 'FORCED_ENTRY', 'CRITICAL', 'Basement Parking B2',
       'Unrecognized vehicle forced the boom barrier and drove into B2.', 'White hatchback, no sticker, 2 occupants', 'ACTIVE', ?)`,
    ['alt_nyc_1', S, '2026-12-16 18:41:00']
  );
  await executeSql(
    `INSERT INTO security_alerts (id, society_id, guard_id, guard_name, alert_type, severity, location, description, intruder_details, status, created_at, resolved_at, resolved_by)
     VALUES (?, ?, 'guard_02', 'Deepesh Das', 'PERIMETER_MOTION', 'MEDIUM', 'Perimeter Wall South-East',
       'Motion detected on the south-east wall by checkpoint CP-03.', 'Thermal signature, likely stray animal', 'RESOLVED', ?, ?, 'Chief Security Officer')`,
    ['alt_nyc_2', S, '2026-12-15 23:12:00', '2026-12-15 23:26:00']
  );

  const checkpoints: Array<[string, string, string, string, number, number]> = [
    ['CP-01', 'Main Entrance Gate 01', 'Gatehouse barrier column', 'cleared', 22.7531, 75.8931],
    ['CP-02', 'Tower Manhattan Lobby', 'Ground floor lift core', 'cleared', 22.7536, 75.8942],
    ['CP-03', 'Perimeter Wall South-East', 'Corner watch pillar #4', 'pending', 22.7524, 75.8925],
    ['CP-04', 'Clubhouse & Pool Deck', 'Filtration deck', 'cleared', 22.7541, 75.8948],
    ['CP-05', 'STP Plant & DG Bay', 'Heavy utility room #2', 'cleared', 22.7527, 75.8935],
    ['CP-06', 'Tower Queens Service Gate', 'Service gate pillar', 'pending', 22.7539, 75.8929],
  ];
  for (const row of checkpoints) {
    await executeSql(
      `INSERT INTO guard_checkpoints (id, society_id, name, location, qr_payload, nfc_tag_id, lat, lng, radius_meters, status, last_scanned_time, scanned_by)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 25, ?, ?, ?)`,
      [
        `NYC-${row[0]}`, S, row[1], row[2], `SMARTAISOCIETY:${row[0]}:VERIFIED`,
        `NFC-NYC-${row[0].replace('CP-', '')}`, row[4], row[5], row[3],
        row[3] === 'cleared' ? '06:45 AM' : 'Bypassed (Overdue)',
        row[3] === 'cleared' ? 'Guard Ram Singh' : 'Unassigned',
      ]
    );
  }

  await executeSql(
    `INSERT INTO guard_duty_profiles (id, society_id, name, badge_number, phone, assigned_gate, is_online, duty_shift,
      shift_started_at, current_lat, current_lng, is_within_geofence, distance_from_post_meters, last_gps_ping,
      master_photo_url, last_face_verified_at, next_verification_due_minutes, face_verification_status,
      last_verification_confidence, battery_level)
     VALUES ('nyc_guard_01', ?, 'Ram Singh', 'SEC-0891', '+91 98111 44001', 'Gate 02 - Service & Delivery Gate', 1, 'Evening',
        '2026-12-16 18:00:00', 22.7531, 75.8932, 1, 12, '2026-12-16 18:40:00', NULL,
        '2026-12-16 18:15:00', 34, 'VERIFIED', 96, 91)`,
    [S]
  );
  await executeSql(
    `INSERT INTO guard_duty_profiles (id, society_id, name, badge_number, phone, assigned_gate, is_online, duty_shift,
      shift_started_at, current_lat, current_lng, is_within_geofence, distance_from_post_meters, last_gps_ping,
      master_photo_url, last_face_verified_at, next_verification_due_minutes, face_verification_status,
      last_verification_confidence, battery_level)
     VALUES ('nyc_guard_02', ?, 'Deepesh Das', 'SEC-0892', '+91 98111 44002', 'Gate 01 - Main Entrance Barrier', 1, 'Evening',
        '2026-12-16 18:00:00', 22.7536, 75.8938, 1, 18, '2026-12-16 18:39:00', NULL,
        '2026-12-16 18:22:00', 51, 'VERIFIED', 93, 78)`,
    [S]
  );

  const shifts: Array<[string, string, string, string, string, string, string]> = [
    ['nyc_guard_01', 'Ram Singh', 'SEC-0891', 'Evening', '18:00 - 02:00', 'Gate 02 - Service & Delivery Gate', 'ACTIVE_ON_DUTY'],
    ['nyc_guard_02', 'Deepesh Das', 'SEC-0892', 'Evening', '18:00 - 02:00', 'Gate 01 - Main Entrance Barrier', 'ACTIVE_ON_DUTY'],
    ['nyc_guard_03', 'Manoj Yadav', 'SEC-0893', 'Night', '02:00 - 10:00', 'Perimeter Patrol Route A', 'SCHEDULED'],
    ['nyc_guard_04', 'Rakesh Pandey', 'SEC-0894', 'Morning', '10:00 - 18:00', 'Clubhouse & Pool Deck', 'SCHEDULED'],
  ];
  let s = 0;
  for (const row of shifts) {
    s += 1;
    await executeSql(
      `INSERT INTO guard_shift_assignments (id, society_id, guard_id, guard_name, badge_number, shift_type, shift_timing,
        assigned_post, effective_date, status, auto_duty_sync, assigned_by, notes, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, '2026-12-16', ?, 1, 'Chief Security Officer', '', ?)`,
      [`sft_nyc_${s}`, S, row[0], row[1], row[2], row[3], row[4], row[5], row[6], '2026-12-16 08:00:00']
    );
  }

  for (let k = 1; k <= 5; k += 1) {
    await executeSql(
      `INSERT INTO guard_face_verification_logs (id, society_id, guard_id, guard_name, captured_photo_url, master_photo_url,
        match_score, status, verification_notes, verified_at, operator_type)
       VALUES (?, ?, 'nyc_guard_01', 'Ram Singh', '/captures/self-check.jpg', '/captures/master-face.jpg', ?, 'VERIFIED', ?, ?, 'Guard Self Check')`,
      [`gfl_nyc_${k}`, S, 90 + k, 'Hourly biometric vigilance check passed.', `2026-12-16 1${k}:15:00`]
    );
  }

  const staff: Array<[string, string, string, string, string]> = [
    ['Suresh Plumber', 'Plumbing Technician', '+91 98111 55001', 'suresh@newyorkcityindore.in', 'Morning'],
    ['Ramesh Electrician', 'Electrical Technician', '+91 98111 55002', 'ramesh@newyorkcityindore.in', 'Morning'],
    ['Ramesh Kumar', 'Pump Operator', '+91 98111 55003', 'pump@newyorkcityindore.in', 'Rotational'],
    ['Lata Bai', 'Housekeeping Supervisor', '+91 98111 55004', 'hk@newyorkcityindore.in', 'Morning'],
  ];
  let st = 0;
  for (const row of staff) {
    st += 1;
    await executeSql(
      `INSERT INTO society_staff (id, society_id, name, role, phone, email, status, shift)
       VALUES (?, ?, ?, ?, ?, ?, 'Active', ?)`,
      [`stf_nyc_${st}`, S, row[0], row[1], row[2], row[3], row[4]]
    );
  }

  const tanks: Array<[string, string, string, number, number, number, string]> = [
    ['ug_sump', 'Underground Master Sump', 'Sub-basement level 2 utility yard', 200000, 168000, 84, 'Ultrasonic MQTT'],
    ['oht_manhattan', 'Overhead Tank - Tower Manhattan', 'Tower Manhattan rooftop core', 50000, 44000, 88, 'Pressure Differential Gauge'],
    ['oht_brooklyn', 'Overhead Tank - Tower Brooklyn', 'Tower Brooklyn rooftop core', 50000, 47500, 95, 'Ultrasonic MQTT'],
    ['oht_queens', 'Overhead Tank - Tower Queens', 'Tower Queens rooftop core', 45000, 36000, 80, 'Ultrasonic MQTT'],
  ];
  for (const row of tanks) {
    await executeSql(
      `INSERT INTO water_tanks (id, society_id, name, location, capacity_litres, current_litres, level_percentage, sensor_type, sensor_health, last_sensor_ping, status)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'Optimal', 'Just now', ?)`,
      [`nyc_${row[0]}`, S, row[1], row[2], row[3], row[4], row[5], row[6], row[5] >= 95 ? 'high' : 'normal']
    );
  }

  const pumps: Array<[string, string, string, string, string, string, number, number, number]> = [
    ['borewell_1', 'Submersible Borewell Pump #1', 'High-Pressure Heavy Submersible', 'ug_sump', 'oht_manhattan', 'RUNNING', 210, 7.5, 418],
    ['booster_2', 'Transfer Booster Pump #2', 'Multi-Stage Centrifugal Booster', 'ug_sump', 'oht_brooklyn', 'AUTO_TRIPPED', 420, 5.5, 408],
    ['booster_3', 'Transfer Booster Pump #3', 'Multi-Stage Centrifugal Booster', 'ug_sump', 'oht_queens', 'IDLE', 380, 5.5, 412],
  ];
  for (const row of pumps) {
    await executeSql(
      `INSERT INTO water_pumps (id, society_id, name, type, source_tank_id, target_tank_id, state, flow_rate_lpm, power_kw, voltage_v, last_state_changed)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Just now')`,
      [`nyc_${row[0]}`, S, row[1], row[2], `nyc_${row[3]}`, `nyc_${row[4]}`, row[5], row[6], row[7], row[8]]
    );
  }

  const audit: Array<[string, string, string, number, string, string]> = [
    ['PUMP_LEVEL_ALARM', 'Transfer Booster Pump #2', 'Overhead Tank - Tower Brooklyn', 95, 'IoT Telemetry Sentinel', 'Threshold Event'],
    ['PUMP_ON', 'Transfer Booster Pump #2', 'Overhead Tank - Tower Brooklyn', 42, 'Ramesh Kumar (Pump Operator)', 'Manual Staff Switch'],
    ['PUMP_OFF', 'Submersible Borewell Pump #1', 'Underground Master Sump', 80, 'Ramesh Kumar (Pump Operator)', 'Manual Staff Switch'],
    ['AUTO_TRIP_SHUTOFF', 'Transfer Booster Pump #2', 'Overhead Tank - Tower Manhattan', 100, 'IoT Edge Relay Failsafe', 'IoT Automated Failsafe'],
    ['PUMP_ON', 'Transfer Booster Pump #3', 'Overhead Tank - Tower Queens', 61, 'Super-Admin Console', 'Remote Command'],
    ['PUMP_OFF', 'Submersible Borewell Pump #1', 'Overhead Tank - Tower Manhattan', 88, 'IoT Telemetry Sentinel', 'Capacity Reached'],
  ];
  let a = 0;
  for (const row of audit) {
    a += 1;
    await executeSql(
      `INSERT INTO water_audit_logs (id, society_id, action, pump_name, tank_name, level_percentage, operator, trigger_type, timestamp)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`log_nyc_${a}`, S, row[0], row[1], row[2], row[3], row[4], row[5], `2026-12-16 ${String(6 + a).padStart(2, '0')}:15:00`]
    );
  }

  const patrols: Array<[string, string, string, string, string, number]> = [
    ['Perimeter Sweep - North', '22:00', 'Daily', 'North wall to Gate 01 loop', 'FLIR + 4K optical', 60],
    ['Basement Parking B1/B2', '23:30', 'Daily', 'B1 ramp, B2 aisles, EV bays', 'FLIR thermal only', 25],
    ['Rooftop & Water Tank Watch', '02:00', 'Daily', 'Tower M, B, Q rooftops', 'Optical + LIDAR', 45],
  ];
  let p = 0;
  for (const row of patrols) {
    p += 1;
    await executeSql(
      `INSERT INTO drone_scheduled_patrols (id, society_id, patrol_name, patrol_time, frequency, flight_path, sensor_payload, altitude_m, status, last_run, next_run)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'Active', ?, ?)`,
      [`pat_nyc_${p}`, S, row[0], row[1], row[2], row[3], row[4], row[5], '2026-12-16 02:00', '2026-12-16 22:00']
    );
  }

  for (let f = 1; f <= 3; f += 1) {
    await executeSql(
      `INSERT INTO drone_flight_logs (id, society_id, mission_id, mission_type, trigger_source, drone_callsign, drone_model,
        start_time, end_time, duration_seconds, perimeter_zone, max_altitude_meters, avg_speed_kmh, battery_start_pct,
        battery_end_pct, threat_detected, threat_type, thermal_signature_detected, max_heat_temp_celsius,
        verification_status, gps_coordinates_path, video_archive_url, guard_alerted, rwa_reviewed, rwa_remarks, created_at)
       VALUES (?, ?, ?, 'PERIMETER_PATROL', 'Scheduled Patrol', 'NYC-SKY-01', 'AeroGuard 4K-FLIR',
        ?, ?, 640, ?, 60, 28, 96, 74, ?, ?, ?, ?, ?, ?, NULL, 1, 0, NULL, ?)`,
      [
        `fl_nyc_${f}`, S, `MSN-NYC-10${f}`, `2026-12-1${f} 22:00:00`, `2026-12-1${f} 22:11:00`,
        f === 1 ? 'North Wall' : f === 2 ? 'Basement B2' : 'Rooftops',
        f === 2 ? 1 : 0, f === 2 ? 'Human motion' : null, f === 2 ? 1 : 0, f === 2 ? 34.2 : 28.4,
        f === 2 ? 'FLAGGED' : 'CLEARED', '22.7531,75.8931 -> 22.7536,75.8942',
        `2026-12-1${f} 22:00:00`,
      ]
    );
  }
}

/**
 * Wipes and re-seeds the demo colony. Handy for a demo tenant that should
 * always look alive, and for repairing a partially seeded demo colony.
 */
export async function resetDemoColony(): Promise<void> {
  const tables = [
    'residents', 'utility_invoices', 'complaints', 'society_notices', 'facility_bookings',
    'deliveries', 'premises_visitors', 'visitor_invites', 'security_alerts', 'guard_checkpoints',
    'guard_duty_profiles', 'guard_shift_assignments', 'guard_face_verification_logs', 'society_staff',
    'water_tanks', 'water_pumps', 'water_audit_logs', 'drone_scheduled_patrols', 'drone_flight_logs',
    'cctv_cameras', 'drone_configs',
  ];
  for (const table of tables) {
    await executeSql(`DELETE FROM ${table} WHERE society_id = ?`, [DEMO_SOCIETY_ID]);
  }
  await executeSql(`DELETE FROM societies WHERE id = ?`, [DEMO_SOCIETY_ID]);
  await seedDemoColony();
  await ensureDroneConfig(DEMO_SOCIETY_ID);
  await ensureDemoCameras();
}

/* ------------------------------------------------------------------ *
 * drone + camera defaults
 * ------------------------------------------------------------------ */

const DEFAULT_ZONES = JSON.stringify([
  { id: 'z1', name: 'North Perimeter Wall', kind: 'patrol', radius: 180 },
  { id: 'z2', name: 'Basement Parking B1/B2', kind: 'restricted', radius: 90 },
  { id: 'z3', name: 'Tower Rooftops', kind: 'patrol', radius: 140 },
  { id: 'z4', name: 'Clubhouse & Pool Deck', kind: 'restricted', radius: 110 },
]);

const DEFAULT_ROUTES = JSON.stringify([
  { id: 'r1', name: 'Perimeter Sweep', waypoints: ['Gate 01', 'North Wall', 'STP Bay', 'Gate 02'], altitude: 60 },
  { id: 'r2', name: 'Basement Scan', waypoints: ['B1 Ramp', 'B2 Aisle 4', 'EV Bays'], altitude: 22 },
]);

export async function ensureDroneConfig(societyId: string): Promise<void> {
  const rows = await querySql(`SELECT id FROM drone_configs WHERE society_id = ?`, [societyId]);
  if (rows.length > 0) return;

  const isDemo = societyId === DEMO_SOCIETY_ID;
  const society = await querySql(`SELECT name, city, logo_emblem FROM societies WHERE id = ?`, [societyId]);
  const label = society.length > 0 ? String(society[0].name) : 'Colony';
  const emblem = society.length > 0 ? String(society[0].logo_emblem || 'SC') : 'SC';

  await executeSql(
    `INSERT INTO drone_configs (id, society_id, callsign, model, manufacturer, serial_number, protocol, stream_url,
      stream_type, home_lat, home_lng, home_label, geofence_radius_meters, max_altitude_meters, rth_altitude_meters,
      low_battery_pct, thermal_enabled, obstacle_avoidance, auto_dispatch, patrol_zones, patrol_routes, status)
     VALUES (?, ?, ?, 'AeroGuard 4K-FLIR Autonomous Quadcopter', 'AeroGuard Robotics', ?, 'MAVLink 2 / RTSP',
       ?, 'MP4', ?, ?, ?, 900, 120, 60, 25, 1, 1, 1, ?, ?, 'DOCKED_CHARGING')`,
    [
      `dc_${societyId}`,
      societyId,
      isDemo ? 'NYC-SKY-01' : `${emblem}-SKY-01`,
      isDemo ? 'AG4K-NYC-88214' : `AG4K-${emblem}-00001`,
      DEMO_STREAMS[3],
      isDemo ? 22.7533 : 12.9279,
      isDemo ? 75.8937 : 77.6828,
      isDemo ? 'Clubhouse helipad dock, New York City Indore' : `${label} helipad dock`,
      DEFAULT_ZONES,
      DEFAULT_ROUTES,
    ]
  );
}

export async function ensureDemoCameras(): Promise<void> {
  const existing = await querySql(`SELECT COUNT(*) as c FROM cctv_cameras WHERE society_id = ?`, [DEMO_SOCIETY_ID]);
  if (Number(existing[0]?.c || 0) > 0) return;

  const cameras: Array<[string, string, string, number]> = [
    ['Gate 01 Main Entrance', 'Gatehouse barrier, inward facing', 'Gate 01', 1],
    ['Tower Manhattan Lobby', 'Ground floor lift core', 'Tower Manhattan', 0],
    ['Clubhouse & Pool Deck', 'Pool deck wide angle', 'Clubhouse', 0],
    ['Basement Parking B1', 'B1 ramp and EV bays', 'Basement B1', 1],
    ['Perimeter Wall South-East', 'Corner watch pillar #4', 'Perimeter', 1],
    ['Aerial Sentinel Feed', 'Drone downlink, FLIR + optical', 'Airspace', 1],
  ];
  let order = 0;
  for (const row of cameras) {
    order += 1;
    await executeSql(
      `INSERT INTO cctv_cameras (id, society_id, name, location, zone, stream_url, stream_type, status, is_recording, resolution, ptz_enabled, sort_order, last_seen)
       VALUES (?, ?, ?, ?, ?, ?, 'MP4', 'ONLINE', ?, '1080p', ?, ?, ?)`,
      [
        `cam_nyc_${order}`, DEMO_SOCIETY_ID, row[0], row[1], row[2],
        DEMO_STREAMS[(order - 1) % DEMO_STREAMS.length], row[3], row[0].includes('Perimeter') ? 1 : 0,
        order, '2026-12-16 18:40:00',
      ]
    );
  }
}

/* ------------------------------------------------------------------ *
 * tokens + lookups
 * ------------------------------------------------------------------ */

export function colonyToken(societyId: string, accessCode: string): string {
  const digest = crypto
    .createHash('sha256')
    .update(`${societyId}:${accessCode}:${TOKEN_SECRET}`)
    .digest('hex')
    .slice(0, 32);
  return `${societyId}.${digest}`;
}

export async function lookupColony(code: string): Promise<ColonyRow | null> {
  const cleaned = String(code || '').trim().toUpperCase();
  if (!cleaned) return null;
  const rows = await querySql(
    `SELECT * FROM societies WHERE UPPER(colony_code) = ? OR UPPER(subdomain) = ? OR UPPER(id) = ? LIMIT 1`,
    [cleaned, cleaned.toLowerCase(), cleaned]
  );
  return rows.length > 0 ? rows[0] : null;
}

export async function unlockColony(
  code: string,
  accessCode: string,
  role: WireRole = 'admin'
): Promise<{ ok: boolean; society?: ColonyRow; token?: string; role?: ColonyRole; error?: string }> {
  const colony = await lookupColony(code);
  if (!colony) return { ok: false, error: 'COLONY_NOT_FOUND' };
  const expected = String(colony.access_code || '').trim().toUpperCase();
  const given = String(accessCode || '').trim().toUpperCase();

  // OWNER 17 Dec: the admin code is the only secret. A guard and a resident join with the
  // colony code alone, and the token they get now names THEIR role, so the server can hold
  // each device to its own features instead of handing everyone the admin's reach.
  if (role === 'admin' && (!expected || expected !== given)) {
    return { ok: false, error: 'INVALID_ACCESS_CODE' };
  }

  return {
    ok: true,
    society: colony,
    role: normalizeRole(role),
    token: issueColonyToken(String(colony.id), role, String(colony.access_code || '')),
  };
}


export async function colonyProfile(societyId: string): Promise<Record<string, unknown> | null> {
  const rows = await querySql(`SELECT * FROM societies WHERE id = ?`, [societyId]);
  if (rows.length === 0) return null;
  const society = rows[0];
  const counts = await querySql(
    `SELECT
       (SELECT COUNT(*) FROM residents WHERE society_id = ?) as residents,
       (SELECT COUNT(*) FROM utility_invoices WHERE society_id = ?) as invoices,
       (SELECT COUNT(*) FROM utility_invoices WHERE society_id = ? AND status = 'Pending') as pending_invoices,
       (SELECT COUNT(*) FROM complaints WHERE society_id = ? AND status <> 'Resolved') as open_complaints,
       (SELECT COUNT(*) FROM premises_visitors WHERE society_id = ? AND status = 'Inside') as visitors_inside,
       (SELECT COUNT(*) FROM cctv_cameras WHERE society_id = ?) as cameras,
       (SELECT COUNT(*) FROM security_alerts WHERE society_id = ? AND status = 'ACTIVE') as active_alerts,
       (SELECT COUNT(*) FROM water_tanks WHERE society_id = ?) as tanks,
       (SELECT COUNT(*) FROM water_pumps WHERE society_id = ?) as pumps`,
    [societyId, societyId, societyId, societyId, societyId, societyId, societyId, societyId, societyId]
  );
  const drone = await querySql(`SELECT * FROM drone_configs WHERE society_id = ?`, [societyId]);
  return {
    society,
    counts: counts[0] || {},
    drone: drone.length > 0 ? drone[0] : null,
    is_demo: Number(society.is_demo || 0) === 1,
    colony_code: society.colony_code,
  };
}

/* ------------------------------------------------------------------ *
 * Colony branding — the logo the society uploads for its own app
 * ------------------------------------------------------------------ */

const LOGO_DATA_RE = /^data:image\/(png|jpe?g|webp|svg\+xml);base64,[A-Za-z0-9+/=\s]+$/i;
const LOGO_URL_RE = /^https:\/\/[^\s]+$/i;
const LOGO_MAX_CHARS = 400_000; // ~300 KB image

export interface BrandingInput {
  logo?: string | null;
  emblem?: string | null;
  tagline?: string | null;
  primaryColor?: string | null;
  secondaryColor?: string | null;
}

/** Validates a logo as an inline data URL or an https URL. */
export function validateLogo(value: unknown): { ok: true; logo: string | null } | { ok: false; error: string } {
  if (value === null || value === undefined || value === '') return { ok: true, logo: null };
  const raw = String(value).trim();
  if (raw.length > LOGO_MAX_CHARS) {
    return { ok: false, error: 'Logo is too large. Please upload an image under 300 KB.' };
  }
  if (!LOGO_DATA_RE.test(raw) && !LOGO_URL_RE.test(raw)) {
    return { ok: false, error: 'Logo must be a PNG, JPG, WEBP or SVG image, or an https link.' };
  }
  return { ok: true, logo: raw };
}

function hexOrNull(value: unknown): string | null {
  if (value === null || value === undefined || value === '') return null;
  const raw = String(value).trim();
  return /^#[0-9a-f]{6}$/i.test(raw) ? raw.toUpperCase() : null;
}

export async function saveColonyBranding(societyId: string, input: BrandingInput): Promise<Record<string, unknown>> {
  const logoCheck = validateLogo(input.logo);
  if (!logoCheck.ok) throw new Error(logoCheck.error);

  const sets: string[] = [];
  const params: (string | number | null)[] = [];

  if (input.logo !== undefined) {
    sets.push('logo_url = ?');
    params.push(logoCheck.logo);
  }
  if (input.emblem !== undefined && input.emblem !== null) {
    const emblem = String(input.emblem).trim().toUpperCase().slice(0, 4);
    sets.push('logo_emblem = ?');
    params.push(emblem || 'SC');
  }
  if (input.tagline !== undefined && input.tagline !== null) {
    sets.push('tagline = ?');
    params.push(String(input.tagline).trim().slice(0, 160));
  }
  const primary = hexOrNull(input.primaryColor);
  if (primary) {
    sets.push('primary_color = ?');
    params.push(primary);
  }
  const secondary = hexOrNull(input.secondaryColor);
  if (secondary) {
    sets.push('secondary_color = ?');
    params.push(secondary);
  }

  if (sets.length === 0) throw new Error('Nothing to update');
  params.push(societyId);
  await executeSql(`UPDATE societies SET ${sets.join(', ')} WHERE id = ?`, params);
  const rows = await querySql(
    `SELECT id, name, colony_code, city, logo_emblem, logo_url, tagline, primary_color, secondary_color FROM societies WHERE id = ?`,
    [societyId]
  );
  return rows[0] || {};
}

export async function listColonies(): Promise<ColonyRow[]> {
  return querySql(
    `SELECT id, name, colony_code, city, logo_emblem, logo_url, is_demo, tagline, status FROM societies ORDER BY is_demo DESC, name ASC`
  );
}

export async function listCameras(societyId: string): Promise<ColonyRow[]> {
  return querySql(
    `SELECT * FROM cctv_cameras WHERE society_id = ? ORDER BY sort_order ASC, name ASC`,
    [societyId]
  );
}

export async function getDroneConfig(societyId: string): Promise<ColonyRow | null> {
  await ensureDroneConfig(societyId);
  const rows = await querySql(`SELECT * FROM drone_configs WHERE society_id = ?`, [societyId]);
  return rows.length > 0 ? rows[0] : null;
}
