/**
 * Hardware price book.
 *
 * Every `price` below is the final landed price a colony is quoted, including
 * freight, warranty handling and our service margin. Never derive, label or
 * expose a component of this number in the UI: prospects see one number per
 * unit and that is the price.
 */
export interface HardwareItem {
  id: string;
  name: string;
  brand: string;
  group: 'Water' | 'Access & gate' | 'CCTV' | 'Drone' | 'Power & network';
  spec: string;
  unit: string;
  price: number;
  /** Suggested quantity for a 250-flat society. */
  defaultQty: number;
}

export const HARDWARE_ITEMS: HardwareItem[] = [
  // ---- water ----
  {
    id: 'water-controller',
    name: 'Automatic water level controller',
    brand: 'Trueterral',
    group: 'Water',
    spec: 'WLC-4 · 4 tank inputs, dry-run cutoff, Modbus RS485',
    unit: 'unit',
    price: 6850,
    defaultQty: 1,
  },
  {
    id: 'water-ultrasonic',
    name: 'Ultrasonic tank level sensor',
    brand: 'Aquasense',
    group: 'Water',
    spec: 'Non-contact, 0.3–6 m range, IP67, litre-accurate',
    unit: 'unit',
    price: 4400,
    defaultQty: 2,
  },
  {
    id: 'water-relay',
    name: 'Pump relay with power metering',
    brand: 'Shelly',
    group: 'Water',
    spec: 'Pro 1PM · 16 A, kWh logging, Wi-Fi + LAN',
    unit: 'unit',
    price: 4000,
    defaultQty: 2,
  },
  // ---- access & gate ----
  {
    id: 'biometric-essl',
    name: 'Biometric guard terminal',
    brand: 'eSSL',
    group: 'Access & gate',
    spec: 'X990 · fingerprint + card, ADMS push, 3000 users',
    unit: 'unit',
    price: 15250,
    defaultQty: 2,
  },
  {
    id: 'face-terminal',
    name: 'Face recognition terminal',
    brand: 'ZKTeco',
    group: 'Access & gate',
    spec: 'SpeedFace V5L · mask detection, 8" touch, PoE',
    unit: 'unit',
    price: 29400,
    defaultQty: 1,
  },
  {
    id: 'osdp-reader',
    name: 'OSDP card reader',
    brand: 'Matrix',
    group: 'Access & gate',
    spec: 'COSEC · secure channel, 5000 cards, IP65',
    unit: 'unit',
    price: 10000,
    defaultQty: 2,
  },
  {
    id: 'boom-barrier',
    name: 'Boom barrier with loop detector',
    brand: 'Hikvision',
    group: 'Access & gate',
    spec: '3 m arm, 1.5 s open, vehicle loop + manual release',
    unit: 'unit',
    price: 54600,
    defaultQty: 2,
  },
  // ---- cctv ----
  {
    id: 'cctv-dome',
    name: '4 MP dome camera',
    brand: 'CP Plus',
    group: 'CCTV',
    spec: 'ONVIF + RTSP, IR 30 m, tamper + motion events',
    unit: 'unit',
    price: 3800,
    defaultQty: 12,
  },
  {
    id: 'cctv-bullet',
    name: '4 MP bullet camera',
    brand: 'Hikvision',
    group: 'CCTV',
    spec: 'ONVIF + RTSP, IR 60 m, perimeter coverage',
    unit: 'unit',
    price: 4400,
    defaultQty: 6,
  },
  {
    id: 'cctv-anpr',
    name: 'ANPR gate camera',
    brand: 'Hikvision',
    group: 'CCTV',
    spec: 'Number-plate capture, 4 MP, night colour',
    unit: 'unit',
    price: 18900,
    defaultQty: 1,
  },
  {
    id: 'cctv-nvr',
    name: '8-channel NVR with 1 TB',
    brand: 'Hikvision',
    group: 'CCTV',
    spec: '8 PoE ports, 30-day retention, ISAPI events',
    unit: 'unit',
    price: 13150,
    defaultQty: 1,
  },
  // ---- drone ----
  {
    id: 'drone-mavic',
    name: 'Patrol drone with thermal payload',
    brand: 'DJI',
    group: 'Drone',
    spec: 'Mavic 3T · 45 min flight, thermal + zoom, MAVLink telemetry',
    unit: 'unit',
    price: 378000,
    defaultQty: 1,
  },
  {
    id: 'drone-dock',
    name: 'Autonomous drone dock',
    brand: 'DJI',
    group: 'Drone',
    spec: 'Dock 2 · weatherproof, auto charge, scheduled + alarm sorties',
    unit: 'unit',
    price: 472500,
    defaultQty: 0,
  },
  // ---- power & network ----
  {
    id: 'energy-meter',
    name: 'Three-phase energy meter',
    brand: 'Secure',
    group: 'Power & network',
    spec: 'Modbus RTU, CT operated, pump-room load profiling',
    unit: 'unit',
    price: 7550,
    defaultQty: 1,
  },
  {
    id: 'iot-gateway',
    name: 'Industrial IoT gateway',
    brand: 'Advantech',
    group: 'Power & network',
    spec: 'RS485 + LAN, 4G fallback, MQTT bridge for Modbus devices',
    unit: 'unit',
    price: 8950,
    defaultQty: 2,
  },
  {
    id: 'net-cabling',
    name: 'Cabling, conduit and point termination',
    brand: 'Site material',
    group: 'Power & network',
    spec: 'Per camera / sensor point, CAT6 + power, labelled',
    unit: 'point',
    price: 1250,
    defaultQty: 20,
  },
];

export const HARDWARE_GROUPS: HardwareItem['group'][] = [
  'Water',
  'Access & gate',
  'CCTV',
  'Drone',
  'Power & network',
];

/** Commercial plan: one-time installation + per-resident monthly. */
export const INSTALLATION_FEE = 100000;
export const PER_USER_MONTHLY = 200;

export const inr = (value: number): string => `₹${value.toLocaleString('en-IN')}`;
