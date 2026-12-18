/**
 * Device fabric: the connection layer between a colony and real hardware that is
 * sold and serviced across India — water level controllers, pump relays,
 * biometric attendance/access terminals, CCTV cameras and NVRs, inspection
 * drones, gate barriers, energy meters and the IoT gateways that bridge them.
 *
 * Every device row carries the protocol it speaks, the address it answers on and
 * a per-device ingest token, so a physical unit can push telemetry in over HTTPS
 * (eSSL ADMS, ZKTeco push, Tuya/Shelly webhooks) or be polled out over the local
 * network (Modbus TCP, ONVIF, ISAPI, RTSP, MQTT, MAVLink UDP).
 */
import crypto from 'crypto';
import net from 'net';
import { querySql, executeSql } from './db.js';
import { recordLevel } from './predict.js';

export const DEMO_SOCIETY_ID = 'soc_nyc_indore';

/* ------------------------------------------------------------------ *
 * Catalog — hardware available across India
 * ------------------------------------------------------------------ */

export type DeviceCategory =
  | 'water'
  | 'biometric'
  | 'cctv'
  | 'drone'
  | 'access'
  | 'energy'
  | 'gateway';

export interface CatalogEntry {
  catalogId: string;
  category: DeviceCategory;
  brand: string;
  model: string;
  protocol: string;
  transport: 'http' | 'tcp' | 'mqtt' | 'udp' | 'rtsp' | 'inbound';
  defaultPort: number | null;
  availability: string;
  priceInr: string;
  whatItDoes: string;
  integration: string;
  fields: Array<{ key: string; label: string; required: boolean; placeholder?: string }>;
  notes?: string;
}

const F = (key: string, label: string, required = true, placeholder?: string) => ({
  key,
  label,
  required,
  placeholder,
});

export const DEVICE_CATALOG: CatalogEntry[] = [
  /* ---------------- water ---------------- */
  {
    catalogId: 'water-trueterral-wlc',
    category: 'water',
    brand: 'Trueterral',
    model: 'Automatic Water Level Controller WLC-4',
    protocol: 'Modbus TCP (via RS485 gateway)',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India, Amazon / IndiaMART, 2-3 day dispatch',
    priceInr: '₹6,850',
    whatItDoes: 'Starts and stops the pump on overhead/sump level, dry-run and overflow cut-off.',
    integration: 'RS485 Modbus RTU on the controller, bridged by an ESP32/Modbus TCP gateway on port 502.',
    fields: [F('host', 'Gateway IP', true, '192.168.1.50'), F('port', 'Modbus port', false, '502')],
  },
  {
    catalogId: 'water-aquasense-ultrasonic',
    category: 'water',
    brand: 'Aquasense',
    model: 'IoT Ultrasonic Tank Level Sensor',
    protocol: 'MQTT 3.1.1 over TLS',
    transport: 'mqtt',
    defaultPort: 8883,
    availability: 'Pan-India, ships from Pune / Bengaluru',
    priceInr: '₹4,400',
    whatItDoes: 'Non-contact ultrasonic level in litres and percent, overflow and leak alerts.',
    integration: 'Device publishes to the broker you point it at; we subscribe per society topic.',
    fields: [
      F('host', 'Broker host', true, 'mqtt.aquasense.in'),
      F('port', 'Broker port', false, '8883'),
      F('auth_user', 'Broker username', false),
      F('auth_secret', 'Broker password', false),
    ],
  },
  {
    catalogId: 'water-robokits-jsn',
    category: 'water',
    brand: 'Robokits India',
    model: 'JSN-SR04T Ultrasonic Level Node (ESP32)',
    protocol: 'MQTT / HTTP push',
    transport: 'mqtt',
    defaultPort: 1883,
    availability: 'Pan-India, Robokits Ahmedabad same-week',
    priceInr: '₹1,300',
    whatItDoes: 'DIY-grade ultrasonic level node, waterproof probe, ideal for sump and overhead tanks.',
    integration: 'Flashed ESP32 posts JSON to /api/iot/ingest with the device token.',
    fields: [F('host', 'Broker or device IP', false), F('port', 'Port', false, '1883')],
  },
  {
    catalogId: 'water-shelly-pump',
    category: 'water',
    brand: 'Shelly',
    model: 'Plus 1PM (pump relay + power metering)',
    protocol: 'Shelly HTTP RPC / MQTT',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Amazon, 1-2 day',
    priceInr: '₹2,950',
    whatItDoes: 'Switches the pump contactor and reports live watts, so dry-run shows up as low current.',
    integration: 'Gen2 RPC: /rpc/Switch.Set, /rpc/Switch.GetStatus, /rpc/Shelly.GetStatus.',
    fields: [F('host', 'Device IP', true, '192.168.1.61'), F('auth_user', 'Web admin user', false)],
  },
  {
    catalogId: 'water-shelly-pro-1pm',
    category: 'water',
    brand: 'Shelly',
    model: 'Pro 1PM (DIN-rail pump relay + metering)',
    protocol: 'Shelly HTTP RPC / MQTT',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Amazon / Shelly dealers, 2-3 day',
    priceInr: '₹4,000',
    whatItDoes: 'DIN-rail contactor control for the pump with live current and kWh, so a dry run trips on low current.',
    integration: 'Gen2 RPC: /rpc/Switch.Set, /rpc/Switch.GetStatus, /rpc/Shelly.GetStatus on the pump-house LAN.',
    fields: [F('host', 'Device IP', true, '192.168.1.62'), F('auth_user', 'Web admin user', false)],
  },
  {
    catalogId: 'water-sonoff-th',
    category: 'water',
    brand: 'Sonoff',
    model: 'TH Elite (tank temperature + relay)',
    protocol: 'eWeLink cloud / Tasmota HTTP',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Amazon / Robu',
    priceInr: '₹1,450',
    whatItDoes: 'Relay plus DS18B20 probe, used for overhead tank temperature and pump thermal cut-off.',
    integration: 'Tasmota HTTP: /cm?cmnd=Power%20On, or eWeLink cloud webhook.',
    fields: [F('host', 'Device IP', true, '192.168.1.62')],
  },
  {
    catalogId: 'water-lt-panel',
    category: 'water',
    brand: 'L&T Electrical',
    model: 'Motor Starter Panel with MPCB (pump house)',
    protocol: 'Dry contact → Modbus gateway',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India dealer network',
    priceInr: '₹12,850',
    whatItDoes: 'The actual pump starter in most Indian pump rooms; relay feedback and trip status.',
    integration: 'Aux contacts wired to a Modbus IO module; we read coils for RUN/TRIP.',
    fields: [F('host', 'IO gateway IP', true), F('port', 'Modbus port', false, '502')],
  },

  /* ---------------- biometric ---------------- */
  {
    catalogId: 'bio-essl-x990',
    category: 'biometric',
    brand: 'eSSL',
    model: 'X990 Fingerprint + Card Terminal',
    protocol: 'eSSL ADMS push (HTTP)',
    transport: 'inbound',
    defaultPort: null,
    availability: 'Pan-India, eSSL dealers in every metro',
    priceInr: '₹15,250',
    whatItDoes: 'Guard and staff attendance, fingerprint + RFID, relay for door lock.',
    integration: 'Point the device server to our ingest URL; punches arrive as /iclock/cdata.',
    fields: [F('serial_number', 'Device serial', true, 'CQZ7220100123')],
  },
  {
    catalogId: 'bio-zkteco-speedface',
    category: 'biometric',
    brand: 'ZKTeco',
    model: 'SpeedFace-V5L (face + palm)',
    protocol: 'ZKTeco PUSH SDK / ADMS',
    transport: 'inbound',
    defaultPort: null,
    availability: 'Pan-India, ZKTeco channel partners',
    priceInr: '₹29,400',
    whatItDoes: 'Touchless face and palm verification for the gate and clubhouse.',
    integration: 'ADMS push to our ingest URL, or poll via PUSH SDK on port 4370 from the LAN.',
    fields: [F('serial_number', 'Device serial', true)],
  },
  {
    catalogId: 'bio-realtime-t304',
    category: 'biometric',
    brand: 'Realtime',
    model: 'T304F Fingerprint Terminal',
    protocol: 'Realtime push (HTTP)',
    transport: 'inbound',
    defaultPort: null,
    availability: 'Pan-India, Realtime biometrics network',
    priceInr: '₹12,350',
    whatItDoes: 'Budget attendance terminal widely installed in Indian societies and offices.',
    integration: 'Push to ingest URL; we normalise its punch payload to the guard roster.',
    fields: [F('serial_number', 'Device serial', true)],
  },
  {
    catalogId: 'bio-matrix-cosec',
    category: 'biometric',
    brand: 'Matrix',
    model: 'COSEC VEGA FAX (face + card)',
    protocol: 'OSDP v2 / COSEC REST API',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Matrix channel',
    priceInr: '₹38,850',
    whatItDoes: 'Enterprise-grade face reader with anti-spoof, used at main gates.',
    integration: 'COSEC REST API for user sync and event pull, or OSDP over the controller.',
    fields: [F('host', 'Controller IP', true), F('auth_user', 'API user'), F('auth_secret', 'API password')],
  },
  {
    catalogId: 'bio-hikvision-face',
    category: 'biometric',
    brand: 'Hikvision',
    model: 'DS-K1T341AMF Face Terminal',
    protocol: 'ISAPI + ONVIF',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Hikvision distributors',
    priceInr: '₹23,100',
    whatItDoes: 'Face access terminal that doubles as a camera feed for the gate terminal.',
    integration: 'ISAPI /ISAPI/AccessControl/UserInfo and /ISAPI/Event/notification/alertStream.',
    fields: [F('host', 'Device IP', true, '192.168.1.71'), F('auth_user', 'admin'), F('auth_secret', 'password')],
  },
  {
    catalogId: 'bio-suprema-biostation',
    category: 'biometric',
    brand: 'Suprema',
    model: 'BioStation 2',
    protocol: 'REST API / Suprema BioStar',
    transport: 'http',
    defaultPort: 51211,
    availability: 'Pan-India, Suprema partners',
    priceInr: '₹42,000',
    whatItDoes: 'High-throughput fingerprint terminal for large guard pools.',
    integration: 'BioStation REST endpoints for users, log search and door control.',
    fields: [F('host', 'Device IP', true), F('auth_user', 'API user'), F('auth_secret', 'API password')],
  },

  /* ---------------- CCTV ---------------- */
  {
    catalogId: 'cctv-hikvision-dome',
    category: 'cctv',
    brand: 'Hikvision',
    model: 'DS-2CD2143G2-I 4MP Dome',
    protocol: 'ONVIF Profile S + ISAPI + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, largest CCTV install base in Indian societies',
    priceInr: '₹5,350',
    whatItDoes: 'Gate, lobby and parking coverage with motion and line-crossing events.',
    integration: 'RTSP sub-stream for the wall, ISAPI for events, ONVIF for discovery.',
    fields: [
      F('host', 'Camera IP', true, '192.168.1.81'),
      F('auth_user', 'admin'),
      F('auth_secret', 'password'),
      F('endpoint_url', 'RTSP stream', false, 'rtsp://user:pass@ip:554/Streaming/Channels/102'),
    ],
  },
  {
    catalogId: 'cctv-cpplus-dome',
    category: 'cctv',
    brand: 'CP Plus',
    model: 'CP-UNC-DA41PL3 4MP Dome',
    protocol: 'ONVIF Profile S + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, CP Plus channel, same week',
    priceInr: '₹3,800',
    whatItDoes: 'Lobby and corridor coverage with 30 m IR, motion and tamper events.',
    integration: 'ONVIF discovery for events, RTSP main/sub stream for the live view and drone-verified stills.',
    fields: [F('host', 'Camera IP', true, '192.168.1.71'), F('auth_user', 'ONVIF user', false), F('auth_secret', 'ONVIF password', false)],
  },
  {
    catalogId: 'cctv-hikvision-bullet',
    category: 'cctv',
    brand: 'Hikvision',
    model: 'DS-2CD2T47G2-L 4MP Bullet',
    protocol: 'ONVIF Profile S + ISAPI + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, Hikvision channel, same week',
    priceInr: '₹4,400',
    whatItDoes: 'Perimeter and boundary wall coverage with 60 m IR and colour night imaging.',
    integration: 'ISAPI line-crossing and intrusion events drive alarms; RTSP for live view and evidence stills.',
    fields: [F('host', 'Camera IP', true, '192.168.1.72'), F('auth_user', 'ISAPI user', false), F('auth_secret', 'ISAPI password', false)],
  },
  {
    catalogId: 'cctv-hik-anpr',
    category: 'cctv',
    brand: 'Hikvision',
    model: 'iDS-2CD7A46G0/P-IZHS ANPR',
    protocol: 'ISAPI + ONVIF + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, project supply 1-2 weeks',
    priceInr: '₹18,900',
    whatItDoes: 'Reads number plates at the gate and opens the barrier for registered vehicles.',
    integration: 'ISAPI /ISAPI/Traffic/channels/1/vehicleDetect pushes plate + photo to the gate log.',
    fields: [F('host', 'Camera IP', true, '192.168.1.73'), F('auth_user', 'ISAPI user', false), F('auth_secret', 'ISAPI password', false)],
  },
  {
    catalogId: 'cctv-cpplus-bullet',
    category: 'cctv',
    brand: 'CP Plus',
    model: 'CP-UNC-DA21PL3 2MP Bullet',
    protocol: 'ONVIF + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, CP Plus is the volume leader in Indian RWA tenders',
    priceInr: '₹3,550',
    whatItDoes: 'Perimeter wall and street-facing coverage, IR night vision.',
    integration: 'RTSP main/sub stream, ONVIF events to the gate terminal.',
    fields: [
      F('host', 'Camera IP', true, '192.168.1.82'),
      F('auth_user', 'admin'),
      F('auth_secret', 'password'),
    ],
  },
  {
    catalogId: 'cctv-dahua-ptz',
    category: 'cctv',
    brand: 'Dahua',
    model: 'SD22404T-GN 4MP PTZ',
    protocol: 'ONVIF Profile S/T + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India',
    priceInr: '₹18,900',
    whatItDoes: 'Pan-tilt-zoom for the main gate and perimeter corner sweep.',
    integration: 'ONVIF PTZ service for presets, RTSP for video.',
    fields: [F('host', 'Camera IP', true), F('auth_user', 'admin'), F('auth_secret', 'password')],
  },
  {
    catalogId: 'cctv-ezviz-c6n',
    category: 'cctv',
    brand: 'EZVIZ',
    model: 'C6N 2MP Indoor Pan/Tilt',
    protocol: 'RTSP + EZVIZ Cloud',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, Amazon',
    priceInr: '₹4,000',
    whatItDoes: 'Clubhouse, creche and lift-lobby indoor coverage.',
    integration: 'Enable RTSP in the app, then stream at rtsp://admin:code@ip:554/h264/ch1/main/av_stream.',
    fields: [F('host', 'Camera IP', true), F('auth_secret', 'Verification code')],
  },
  {
    catalogId: 'cctv-tplink-tapo',
    category: 'cctv',
    brand: 'TP-Link',
    model: 'Tapo C220 / C325WB',
    protocol: 'ONVIF + RTSP',
    transport: 'rtsp',
    defaultPort: 554,
    availability: 'Pan-India, Amazon same-day in metros',
    priceInr: '₹3,900',
    whatItDoes: 'Budget Wi-Fi camera for basements and service corridors.',
    integration: 'Create a camera account, then RTSP on port 554 with ONVIF enabled.',
    fields: [F('host', 'Camera IP', true), F('auth_user', 'Camera account'), F('auth_secret', 'Password')],
  },
  {
    catalogId: 'cctv-nvr-hik',
    category: 'cctv',
    brand: 'Hikvision',
    model: 'DS-7608NI-K2 8-ch NVR',
    protocol: 'ISAPI + ONVIF',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India',
    priceInr: '₹13,150',
    whatItDoes: 'Records every camera channel, 30-day retention on 2x4TB purple drives.',
    integration: 'ISAPI /ISAPI/ContentMgmt/search for playback and /ISAPI/System/status for health.',
    fields: [F('host', 'NVR IP', true), F('auth_user', 'admin'), F('auth_secret', 'password')],
  },

  /* ---------------- drone ---------------- */
  {
    catalogId: 'drone-dji-mavic3t',
    category: 'drone',
    brand: 'DJI',
    model: 'Mavic 3T (thermal)',
    protocol: 'DJI Cloud API + RTMP + MAVLink bridge',
    transport: 'http',
    defaultPort: 443,
    availability: 'Pan-India, DJI enterprise dealers',
    priceInr: '₹3,78,000',
    whatItDoes: 'Thermal + 4K inspection drone for perimeter patrols and night watch.',
    integration: 'DJI Cloud API (Pilot 2 / Dock) with RTMP live and waypoint tasks.',
    fields: [
      F('host', 'Cloud API host', true, 'https://es-flight-api-cn.djigate.com'),
      F('serial_number', 'Aircraft serial', true),
      F('auth_secret', 'Cloud API key', false),
    ],
  },
  {
    catalogId: 'drone-ideaforge-q4i',
    category: 'drone',
    brand: 'ideaForge',
    model: 'Q4i / NETRA R-1 (Indian-made)',
    protocol: 'MAVLink 2 over UDP',
    transport: 'udp',
    defaultPort: 14550,
    availability: 'Pan-India, made in India (Make-in-India defence grade)',
    priceInr: '₹12,60,000',
    whatItDoes: 'Long-endurance Indian surveillance drone used by police and large townships.',
    integration: 'MAVLink heartbeat, telemetry and mission upload on UDP 14550.',
    fields: [F('host', 'Datalink IP', true, '10.0.0.12'), F('port', 'UDP port', false, '14550')],
  },
  {
    catalogId: 'drone-garuda-droni',
    category: 'drone',
    brand: 'Garuda Aerospace',
    model: 'Droni surveillance kit',
    protocol: 'MAVLink 2 / RTMP',
    transport: 'udp',
    defaultPort: 14550,
    availability: 'Pan-India, Chennai based',
    priceInr: '₹7,08,750',
    whatItDoes: 'Compact Indian inspection drone for gated communities.',
    integration: 'MAVLink telemetry plus RTMP video relay.',
    fields: [F('host', 'Datalink IP', true), F('port', 'UDP port', false, '14550')],
  },
  {
    catalogId: 'drone-dock-dji',
    category: 'drone',
    brand: 'DJI',
    model: 'Dock 2 (automated hangar)',
    protocol: 'DJI Cloud API',
    transport: 'http',
    defaultPort: 443,
    availability: 'Pan-India, DJI enterprise',
    priceInr: '₹4,72,500',
    whatItDoes: 'Weatherproof dock that charges and launches the drone on schedule.',
    integration: 'Cloud API dock tasks: flighttask_prepare → execute, live RTMP, media upload.',
    fields: [F('host', 'Cloud API host', true), F('serial_number', 'Dock serial', true)],
  },

  /* ---------------- gate / access ---------------- */
  {
    catalogId: 'access-hik-barrier',
    category: 'access',
    brand: 'Hikvision',
    model: 'DS-K3B501 Boom Barrier',
    protocol: 'ISAPI + dry contact',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India',
    priceInr: '₹54,600',
    whatItDoes: 'Vehicle boom at the gate, opened by the guard app or an approved visitor OTP.',
    integration: 'ISAPI /ISAPI/AccessControl/RemoteControl/door for open, status for loop detection.',
    fields: [F('host', 'Barrier controller IP', true), F('auth_user', 'admin'), F('auth_secret', 'password')],
  },
  {
    catalogId: 'access-faac-gate',
    category: 'access',
    brand: 'FAAC',
    model: '620 standard swing gate operator',
    protocol: 'Dry contact relay',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India, FAAC dealers',
    priceInr: '₹80,350',
    whatItDoes: 'Main pedestrian/vehicle swing gate, relay pulsed from the gate terminal.',
    integration: 'Relay module on the gate panel, pulsed through a Modbus IO board.',
    fields: [F('host', 'IO gateway IP', true), F('port', 'Modbus port', false, '502')],
  },
  {
    catalogId: 'access-osdp-reader',
    category: 'access',
    brand: 'HID / Rosslare',
    model: 'OSDP v2 reader (Wiegand legacy)',
    protocol: 'OSDP v2 / Wiegand 26',
    transport: 'tcp',
    defaultPort: 4059,
    availability: 'Pan-India',
    priceInr: '₹6,550',
    whatItDoes: 'Card and PIN reader at the pedestrian gate.',
    integration: 'OSDP over RS485 via a controller; Wiegand 26 fallback for legacy panels.',
    fields: [F('host', 'Controller IP', true), F('port', 'OSDP port', false, '4059')],
  },
  {
    catalogId: 'access-matrix-osdp',
    category: 'access',
    brand: 'Matrix',
    model: 'COSEC ATOMSR / OSDP v2 reader',
    protocol: 'OSDP v2 over RS485',
    transport: 'tcp',
    defaultPort: 4059,
    availability: 'Pan-India, Matrix channel, same week',
    priceInr: '₹10,000',
    whatItDoes: 'Card and PIN reader at the pedestrian gate and lobby doors.',
    integration: 'OSDP v2 secure channel through the COSEC controller, or the controller REST API.',
    fields: [F('host', 'Controller IP', true), F('port', 'OSDP port', false, '4059')],
  },

  /* ---------------- energy ---------------- */
  {
    catalogId: 'energy-secure-meter',
    category: 'energy',
    brand: 'Secure Meters',
    model: 'Premier 300 / 3-phase smart meter',
    protocol: 'Modbus RTU / DLMS',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India utility grade',
    priceInr: '₹7,550',
    whatItDoes: 'Common-area and pump-house consumption, DG vs grid split.',
    integration: 'Modbus holding registers for kWh, kW, PF via an RS485 gateway.',
    fields: [F('host', 'Gateway IP', true), F('port', 'Modbus port', false, '502')],
  },
  {
    catalogId: 'energy-lt-em',
    category: 'energy',
    brand: 'L&T',
    model: 'EM 3010 panel energy meter',
    protocol: 'Modbus RTU',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India',
    priceInr: '₹7,100',
    whatItDoes: 'Sub-metering per tower riser and clubhouse.',
    integration: 'Modbus RTU over RS485 into the same gateway as the pump panel.',
    fields: [F('host', 'Gateway IP', true), F('port', 'Modbus port', false, '502')],
  },

  /* ---------------- gateways ---------------- */
  {
    catalogId: 'gw-esp32',
    category: 'gateway',
    brand: 'Espressif',
    model: 'ESP32 DevKit / ESP32-S3',
    protocol: 'MQTT / HTTPS push',
    transport: 'mqtt',
    defaultPort: 1883,
    availability: 'Pan-India, Robu / Robokits, cheapest path to any relay or sensor',
    priceInr: '₹650',
    whatItDoes: 'Bridges RS485 Modbus, relays and sensors into the platform over Wi-Fi.',
    integration: 'Flashed with the SMARTAI bridge sketch; posts JSON to /api/iot/ingest.',
    fields: [F('host', 'Device IP', true, '192.168.1.90'), F('serial_number', 'MAC address', false)],
  },
  {
    catalogId: 'gw-shelly-plus',
    category: 'gateway',
    brand: 'Shelly',
    model: 'Plus 2 / Plus Uni (universal bridge)',
    protocol: 'HTTP RPC / MQTT',
    transport: 'http',
    defaultPort: 80,
    availability: 'Pan-India, Amazon',
    priceInr: '₹2,900',
    whatItDoes: 'Converts any dry contact or analog sensor into a network device.',
    integration: 'Shelly RPC over LAN, or MQTT with the SMARTAI topic prefix.',
    fields: [F('host', 'Device IP', true)],
  },
  {
    catalogId: 'gw-tuya-zigbee',
    category: 'gateway',
    brand: 'Tuya',
    model: 'Zigbee 3.0 multi-gateway',
    protocol: 'Tuya Cloud API',
    transport: 'http',
    defaultPort: 443,
    availability: 'Pan-India, Amazon / local hardware',
    priceInr: '₹2,200',
    whatItDoes: 'Pairs Zigbee leak, door and PIR sensors across the colony.',
    integration: 'Tuya Cloud project credentials, device ids mapped per sensor.',
    fields: [F('host', 'Tuya endpoint', false, 'https://openapi.tuyain.com'), F('auth_user', 'Access ID'), F('auth_secret', 'Access secret')],
  },
  {
    catalogId: 'gw-advantech',
    category: 'gateway',
    brand: 'Advantech',
    model: 'WISE-4012 IO module',
    protocol: 'Modbus TCP / MQTT',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India, industrial channel',
    priceInr: '₹19,950',
    whatItDoes: 'Industrial-grade digital IO for pump panels and gate relays.',
    integration: 'Modbus TCP coils and discrete inputs, or MQTT publish.',
    fields: [F('host', 'Module IP', true), F('port', 'Modbus port', false, '502')],
  },
  {
    catalogId: 'gw-advantech-4g',
    category: 'gateway',
    brand: 'Advantech',
    model: 'WISE-6610 industrial 4G gateway',
    protocol: 'Modbus TCP / MQTT bridge over 4G',
    transport: 'tcp',
    defaultPort: 502,
    availability: 'Pan-India, industrial channel, 1-2 weeks',
    priceInr: '₹8,950',
    whatItDoes: 'Bridges RS485 pump-panel and meter data onto the network with a 4G fallback when broadband is down.',
    integration: 'Modbus RTU to Modbus TCP on port 502, or MQTT publish to the broker we subscribe to.',
    fields: [F('host', 'Gateway IP or DDNS', true), F('port', 'Modbus port', false, '502'), F('serial_number', 'IMEI / serial', false)],
  },
];

/* ------------------------------------------------------------------ *
 * Schema
 * ------------------------------------------------------------------ */

export async function ensureDeviceLayer(): Promise<void> {
  await executeSql(`
    CREATE TABLE IF NOT EXISTS iot_devices (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      name TEXT NOT NULL,
      category TEXT NOT NULL,
      brand TEXT,
      model TEXT,
      catalog_id TEXT,
      protocol TEXT,
      transport TEXT,
      host TEXT,
      port INTEGER,
      endpoint_url TEXT,
      auth_user TEXT,
      auth_secret TEXT,
      serial_number TEXT,
      location TEXT,
      zone TEXT,
      linked_entity TEXT,
      mode TEXT DEFAULT 'live',
      status TEXT DEFAULT 'PAIRING',
      ingest_token TEXT,
      firmware TEXT,
      latency_ms INTEGER,
      last_seen TEXT,
      last_error TEXT,
      config_json TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP,
      updated_at TEXT DEFAULT CURRENT_TIMESTAMP,
      FOREIGN KEY (society_id) REFERENCES societies(id)
    )
  `);

  await executeSql(`
    CREATE TABLE IF NOT EXISTS iot_device_events (
      id TEXT PRIMARY KEY,
      society_id TEXT NOT NULL,
      device_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      summary TEXT,
      payload_json TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    )
  `);

  await executeSql(
    `CREATE INDEX IF NOT EXISTS idx_iot_devices_society ON iot_devices(society_id)`
  );
  await executeSql(
    `CREATE INDEX IF NOT EXISTS idx_iot_events_device ON iot_device_events(device_id)`
  );
}

/* ------------------------------------------------------------------ *
 * Helpers
 * ------------------------------------------------------------------ */

const CATEGORY_LABEL: Record<DeviceCategory, string> = {
  water: 'Water & pumps',
  biometric: 'Biometric',
  cctv: 'CCTV',
  drone: 'Drone',
  access: 'Gate & access',
  energy: 'Energy',
  gateway: 'Gateway',
};

export function categoryLabel(category: string): string {
  return CATEGORY_LABEL[category as DeviceCategory] || category;
}

function token(): string {
  return crypto.randomBytes(12).toString('hex');
}

function nowIso(): string {
  return new Date().toISOString().slice(0, 19).replace('T', ' ');
}

async function logEvent(
  societyId: string,
  deviceId: string,
  kind: string,
  summary: string,
  payload: unknown
): Promise<void> {
  await executeSql(
    `INSERT INTO iot_device_events (id, society_id, device_id, kind, summary, payload_json)
     VALUES (?, ?, ?, ?, ?, ?)`,
    [`evt_${crypto.randomBytes(8).toString('hex')}`, societyId, deviceId, kind, summary, JSON.stringify(payload ?? {})]
  );
}

/* ------------------------------------------------------------------ *
 * Reads
 * ------------------------------------------------------------------ */

export async function listDevices(societyId: string): Promise<Record<string, unknown>[]> {
  const rows = await querySql(
    `SELECT * FROM iot_devices WHERE society_id = ? ORDER BY category, name`,
    [societyId]
  );
  return rows.map((row) => ({
    ...row,
    category_label: categoryLabel(String(row.category)),
    ingest_url: `/api/iot/ingest/${row.ingest_token}`,
    auth_secret: row.auth_secret ? '••••••' : null,
  }));
}

export async function deviceSummary(societyId: string): Promise<Record<string, unknown>> {
  const rows = await querySql(
    `SELECT category, status, COUNT(*) AS c FROM iot_devices WHERE society_id = ? GROUP BY category, status`,
    [societyId]
  );
  const byCategory: Record<string, { total: number; online: number }> = {};
  let total = 0;
  let online = 0;
  for (const row of rows) {
    const category = String(row.category);
    const count = Number(row.c || 0);
    byCategory[category] = byCategory[category] || { total: 0, online: 0 };
    byCategory[category].total += count;
    if (String(row.status) === 'ONLINE') {
      byCategory[category].online += count;
      online += count;
    }
    total += count;
  }
  return {
    total,
    online,
    offline: total - online,
    by_category: Object.entries(byCategory).map(([category, value]) => ({
      category,
      label: categoryLabel(category),
      ...value,
    })),
    catalog_size: DEVICE_CATALOG.length,
    checked_at: nowIso(),
  };
}

export async function listEvents(societyId: string, deviceId?: string, limit = 40) {
  const rows = deviceId
    ? await querySql(
        `SELECT * FROM iot_device_events WHERE society_id = ? AND device_id = ? ORDER BY created_at DESC LIMIT ${limit}`,
        [societyId, deviceId]
      )
    : await querySql(
        `SELECT * FROM iot_device_events WHERE society_id = ? ORDER BY created_at DESC LIMIT ${limit}`,
        [societyId]
      );
  return rows.map((row) => {
    let payload: unknown = {};
    try {
      payload = JSON.parse(String(row.payload_json || '{}'));
    } catch {
      payload = {};
    }
    return { ...row, payload };
  });
}

export async function getDevice(societyId: string, id: string) {
  const rows = await querySql(`SELECT * FROM iot_devices WHERE society_id = ? AND id = ?`, [societyId, id]);
  return rows[0] || null;
}

/* ------------------------------------------------------------------ *
 * Writes
 * ------------------------------------------------------------------ */

function defaultProtocolFor(category: DeviceCategory): string {
  switch (category) {
    case 'water':
      return 'Modbus TCP';
    case 'biometric':
    case 'access':
      return 'HTTP / ISAPI';
    case 'cctv':
      return 'RTSP';
    case 'drone':
      return 'MAVLink UDP';
    case 'energy':
      return 'Modbus TCP';
    default:
      return 'MQTT';
  }
}

function transportForProtocol(protocol: string): CatalogEntry['transport'] {
  const p = protocol.toLowerCase();
  if (p.includes('rtsp')) return 'rtsp';
  if (p.includes('modbus tcp') || p.includes('tcp')) return 'tcp';
  if (p.includes('mavlink') || p.includes('udp')) return 'udp';
  if (p.includes('mqtt')) return 'mqtt';
  if (p.includes('inbound') || p.includes('push')) return 'inbound';
  return 'http';
}

function defaultPortFor(protocol: string): number | null {
  const p = protocol.toLowerCase();
  if (p.includes('rtsp')) return 554;
  if (p.includes('modbus')) return 502;
  if (p.includes('mqtt')) return 1883;
  if (p.includes('mavlink')) return 14550;
  if (p.includes('https')) return 443;
  if (p.includes('http')) return 80;
  return null;
}

export async function createDevice(
  societyId: string,
  input: Record<string, unknown>
): Promise<Record<string, unknown>> {
  const catalogId = String(input.catalog_id || input.catalogId || '');
  let entry = DEVICE_CATALOG.find((item) => item.catalogId === catalogId) as CatalogEntry | undefined;

  // Every colony brings its own hardware. A brand/model we have never seen is
  // still a first-class device: the colony types the unique bits (model number,
  // serial, IP) and we drive it over the protocol that category speaks.
  if (!entry) {
    const category = String(input.category || '').trim() as DeviceCategory;
    const brand = String(input.brand || '').trim();
    const model = String(input.model || '').trim();
    const known = DEVICE_CATALOG.map((item) => item.category);
    if (!category || !brand || !model) {
      throw new Error('Pick a category, brand and model number, or choose a model from the catalog');
    }
    if (!known.includes(category)) throw new Error(`Unknown device category: ${category}`);
    const protocol = String(input.protocol || defaultProtocolFor(category));
    entry = {
      catalogId: `custom-${category}-${brand.toLowerCase().replace(/[^a-z0-9]+/g, '-')}-${Date.now().toString(36)}`,
      category,
      brand,
      model,
      protocol,
      transport: transportForProtocol(protocol),
      defaultPort: input.port ? Number(input.port) : defaultPortFor(protocol),
      availability: 'Added by this colony',
      priceInr: '—',
      whatItDoes: `Colony-managed ${categoryLabel(category).toLowerCase()} device.`,
      integration: protocol,
      fields: [],
    };
  }

  // The colony types the model number printed on the unit; that is the unique
  // bit, so it wins over the catalog label when both are present.
  const modelNumber = input.model ? String(input.model).trim().slice(0, 160) || entry.model : entry.model;
  const name = String(input.name || `${entry.brand} ${modelNumber}`).slice(0, 120);
  const host = input.host ? String(input.host) : null;
  const port = input.port ? Number(input.port) : entry.defaultPort;

  if (entry.transport !== 'inbound' && !host && !input.endpoint_url) {
    throw new Error(`${entry.brand} ${entry.model} needs a host or endpoint to connect to`);
  }

  const id = `dev_${crypto.randomBytes(6).toString('hex')}`;
  const ingest = token();
  const mode = String(input.mode || (societyId === DEMO_SOCIETY_ID ? 'simulated' : 'live'));
  const status = mode === 'simulated' ? 'ONLINE' : 'PAIRING';

  await executeSql(
    `INSERT INTO iot_devices (id, society_id, name, category, brand, model, catalog_id, protocol, transport,
      host, port, endpoint_url, auth_user, auth_secret, serial_number, location, zone, linked_entity,
      mode, status, ingest_token, firmware, latency_ms, last_seen, config_json)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      societyId,
      name,
      entry.category,
      entry.brand,
      modelNumber,
      entry.catalogId,
      entry.protocol,
      entry.transport,
      host,
      port,
      input.endpoint_url ? String(input.endpoint_url) : null,
      input.auth_user ? String(input.auth_user) : null,
      input.auth_secret ? String(input.auth_secret) : null,
      input.serial_number ? String(input.serial_number) : null,
      input.location ? String(input.location) : null,
      input.zone ? String(input.zone) : null,
      input.linked_entity ? String(input.linked_entity) : null,
      mode,
      status,
      ingest,
      input.firmware ? String(input.firmware) : null,
      mode === 'simulated' ? 18 : null,
      mode === 'simulated' ? nowIso() : null,
      JSON.stringify(input.config || {}),
    ]
  );

  await logEvent(societyId, id, 'pair', `${name} registered on ${entry.protocol}`, {
    catalog_id: entry.catalogId,
    mode,
  });

  const created = await getDevice(societyId, id);
  return { ...created, ingest_url: `/api/iot/ingest/${ingest}`, category_label: categoryLabel(entry.category) };
}

export async function updateDevice(
  societyId: string,
  id: string,
  patch: Record<string, unknown>
): Promise<Record<string, unknown> | null> {
  const existing = await getDevice(societyId, id);
  if (!existing) return null;

  const allowed = [
    'name',
    'host',
    'port',
    'endpoint_url',
    'auth_user',
    'auth_secret',
    'serial_number',
    'location',
    'zone',
    'linked_entity',
    'mode',
    'status',
    'firmware',
  ];
  const sets: string[] = [];
  const values: Array<string | number | null> = [];
  for (const key of allowed) {
    if (patch[key] !== undefined) {
      sets.push(`${key} = ?`);
      const raw = patch[key];
      values.push(raw === null || raw === undefined ? null : (raw as string | number));
    }
  }
  if (sets.length === 0) return existing;
  sets.push(`updated_at = ?`);
  values.push(nowIso());
  values.push(societyId, id);
  await executeSql(`UPDATE iot_devices SET ${sets.join(', ')} WHERE society_id = ? AND id = ?`, values);
  await logEvent(societyId, id, 'config', `${existing.name} settings updated`, patch);
  return getDevice(societyId, id);
}

export async function deleteDevice(societyId: string, id: string): Promise<boolean> {
  const existing = await getDevice(societyId, id);
  if (!existing) return false;
  await executeSql(`DELETE FROM iot_devices WHERE society_id = ? AND id = ?`, [societyId, id]);
  await logEvent(societyId, id, 'unpair', `${existing.name} disconnected`, {});
  return true;
}

/* ------------------------------------------------------------------ *
 * Protocol probes — real network calls with short timeouts
 * ------------------------------------------------------------------ */

interface ProbeResult {
  ok: boolean;
  status: string;
  latency_ms: number | null;
  detail: string;
}

function tcpProbe(host: string, port: number, timeout = 2500): Promise<ProbeResult> {
  return new Promise((resolve) => {
    const started = Date.now();
    const socket = new net.Socket();
    let settled = false;
    const done = (result: ProbeResult) => {
      if (settled) return;
      settled = true;
      socket.destroy();
      resolve(result);
    };
    socket.setTimeout(timeout);
    socket.once('connect', () =>
      done({ ok: true, status: 'ONLINE', latency_ms: Date.now() - started, detail: `TCP ${host}:${port} reachable` })
    );
    socket.once('timeout', () =>
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: `No response from ${host}:${port} within ${timeout}ms` })
    );
    socket.once('error', (err: Error) =>
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: `${host}:${port} — ${err.message}` })
    );
    try {
      socket.connect(port, host);
    } catch (err) {
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: String(err) });
    }
  });
}

async function httpProbe(url: string, auth?: { user?: string | null; secret?: string | null }): Promise<ProbeResult> {
  const started = Date.now();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);
  try {
    const headers: Record<string, string> = {};
    if (auth?.user) {
      headers.Authorization = `Basic ${Buffer.from(`${auth.user}:${auth.secret || ''}`).toString('base64')}`;
    }
    const res = await fetch(url, { method: 'GET', headers, signal: controller.signal });
    return {
      ok: res.status < 500,
      status: res.status < 500 ? 'ONLINE' : 'DEGRADED',
      latency_ms: Date.now() - started,
      detail: `HTTP ${res.status} from ${url}`,
    };
  } catch (err) {
    return {
      ok: false,
      status: 'OFFLINE',
      latency_ms: null,
      detail: `${url} unreachable — ${(err as Error).message}`,
    };
  } finally {
    clearTimeout(timer);
  }
}

/** Reads one Modbus holding register to prove the gateway is answering. */
function modbusProbe(host: string, port: number): Promise<ProbeResult> {
  return new Promise((resolve) => {
    const started = Date.now();
    const socket = new net.Socket();
    let settled = false;
    const done = (result: ProbeResult) => {
      if (settled) return;
      settled = true;
      socket.destroy();
      resolve(result);
    };
    socket.setTimeout(3000);
    socket.once('connect', () => {
      // MBAP: txid, proto 0, length 6, unit 1, fc 3, addr 0, qty 1
      const frame = Buffer.from([0x00, 0x01, 0x00, 0x00, 0x00, 0x06, 0x01, 0x03, 0x00, 0x00, 0x00, 0x01]);
      socket.write(frame);
    });
    socket.once('data', (buf: Buffer) => {
      const exception = buf.length > 7 && (buf[7] & 0x80) !== 0;
      done({
        ok: !exception,
        status: exception ? 'DEGRADED' : 'ONLINE',
        latency_ms: Date.now() - started,
        detail: exception
          ? `Modbus exception ${buf[8]} — gateway answered, check slave id / register map`
          : `Modbus holding register read in ${Date.now() - started}ms`,
      });
    });
    socket.once('timeout', () =>
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: 'Modbus gateway did not answer in 3s' })
    );
    socket.once('error', (err: Error) =>
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: `Modbus ${host}:${port} — ${err.message}` })
    );
    try {
      socket.connect(port, host);
    } catch (err) {
      done({ ok: false, status: 'OFFLINE', latency_ms: null, detail: String(err) });
    }
  });
}

export async function probeDevice(societyId: string, id: string): Promise<Record<string, unknown> | null> {
  const device = await getDevice(societyId, id);
  if (!device) return null;

  let result: ProbeResult;
  if (String(device.mode) === 'simulated') {
    result = {
      ok: true,
      status: 'ONLINE',
      latency_ms: 12 + Math.floor(Math.random() * 22),
      detail: 'Simulated link — demo colony hardware is virtual until a live unit is registered',
    };
  } else if (String(device.transport) === 'inbound') {
    result = {
      ok: true,
      status: 'ONLINE',
      latency_ms: null,
      detail: `Push device — point it at ${'/api/iot/ingest/' + String(device.ingest_token)}`,
    };
  } else if (String(device.transport) === 'tcp') {
    result = await modbusProbe(String(device.host || ''), Number(device.port || 502));
  } else if (String(device.transport) === 'udp') {
    result = await tcpProbe(String(device.host || ''), Number(device.port || 14550), 1500);
  } else if (String(device.transport) === 'mqtt' || String(device.transport) === 'rtsp') {
    result = await tcpProbe(String(device.host || ''), Number(device.port || 1883));
  } else {
    const url =
      String(device.endpoint_url || '') ||
      `http://${device.host}${device.port && Number(device.port) !== 80 ? `:${device.port}` : ''}/`;
    result = await httpProbe(url, {
      user: device.auth_user ? String(device.auth_user) : null,
      secret: device.auth_secret ? String(device.auth_secret) : null,
    });
  }

  await executeSql(
    `UPDATE iot_devices SET status = ?, latency_ms = ?, last_seen = ?, last_error = ?, updated_at = ? WHERE society_id = ? AND id = ?`,
    [
      result.status,
      result.latency_ms,
      result.ok ? nowIso() : (device.last_seen as string | null),
      result.ok ? null : result.detail,
      nowIso(),
      societyId,
      id,
    ]
  );
  await logEvent(societyId, id, result.ok ? 'health' : 'error', result.detail, result);
  return { ...result, device_id: id };
}

/* ------------------------------------------------------------------ *
 * Commands
 * ------------------------------------------------------------------ */

const COMMANDS: Record<DeviceCategory, Array<{ key: string; label: string }>> = {
  water: [
    { key: 'pump_on', label: 'Start pump' },
    { key: 'pump_off', label: 'Stop pump' },
    { key: 'read_level', label: 'Read tank level' },
  ],
  biometric: [
    { key: 'sync_users', label: 'Sync residents' },
    { key: 'unlock_door', label: 'Pulse door relay' },
    { key: 'pull_logs', label: 'Pull punch logs' },
  ],
  cctv: [
    { key: 'snapshot', label: 'Capture snapshot' },
    { key: 'ptz_preset', label: 'Go to preset 1' },
    { key: 'toggle_recording', label: 'Toggle recording' },
  ],
  drone: [
    { key: 'dispatch', label: 'Dispatch patrol' },
    { key: 'strobe', label: 'Strobe deterrent' },
    { key: 'rth', label: 'Return to dock' },
  ],
  access: [
    { key: 'open', label: 'Open gate' },
    { key: 'close', label: 'Close gate' },
    { key: 'status', label: 'Read loop status' },
  ],
  energy: [{ key: 'read_meter', label: 'Read kWh' }],
  gateway: [
    { key: 'reboot', label: 'Reboot bridge' },
    { key: 'status', label: 'Read bridge status' },
  ],
};

export function commandsFor(category: string) {
  return COMMANDS[category as DeviceCategory] || [];
}

export async function runDeviceCommand(
  societyId: string,
  id: string,
  command: string
): Promise<Record<string, unknown> | null> {
  const device = await getDevice(societyId, id);
  if (!device) return null;

  const allowed = commandsFor(String(device.category)).map((c) => c.key);
  if (!allowed.includes(command)) throw new Error(`Command ${command} not supported by ${device.category}`);

  const simulated = String(device.mode) === 'simulated';
  let detail = '';
  let liveOk = true;

  if (!simulated) {
    const url = String(device.endpoint_url || '');
    if (String(device.category) === 'water' && (command === 'pump_on' || command === 'pump_off')) {
      // Shelly Gen2 RPC
      if (url || device.host) {
        const target = url || `http://${device.host}/rpc/Switch.Set?id=0&on=${command === 'pump_on'}`;
        const res = await httpProbe(target, {
          user: device.auth_user ? String(device.auth_user) : null,
          secret: device.auth_secret ? String(device.auth_secret) : null,
        });
        liveOk = res.ok;
        detail = res.detail;
      }
    } else if (url) {
      const res = await httpProbe(`${url}${url.includes('?') ? '&' : '?'}cmd=${command}`, {
        user: device.auth_user ? String(device.auth_user) : null,
        secret: device.auth_secret ? String(device.auth_secret) : null,
      });
      liveOk = res.ok;
      detail = res.detail;
    } else {
      detail = 'No endpoint configured for live control';
      liveOk = false;
    }
  }

  // Keep the terminals in step with the hardware that was just driven.
  if (String(device.category) === 'water' && (command === 'pump_on' || command === 'pump_off')) {
    await executeSql(
      `UPDATE water_pumps SET state = ?, last_state_changed = ? WHERE society_id = ?`,
      [command === 'pump_on' ? 'RUNNING' : 'IDLE', nowIso(), societyId]
    );
  }
  if (String(device.category) === 'cctv' && command === 'toggle_recording') {
    await executeSql(
      `UPDATE cctv_cameras SET is_recording = CASE WHEN is_recording = 1 THEN 0 ELSE 1 END WHERE society_id = ?`,
      [societyId]
    );
  }
  if (String(device.category) === 'drone' && (command === 'strobe' || command === 'dispatch')) {
    await executeSql(
      `UPDATE drone_configs SET status = ? WHERE society_id = ?`,
      [command === 'dispatch' ? 'AIRBORNE_PATROL' : 'DETERRENT_ACTIVE', societyId]
    );
  }

  const summary = simulated
    ? `${command.replace(/_/g, ' ')} acknowledged by simulated ${device.brand} ${device.model}`
    : `${command.replace(/_/g, ' ')} → ${detail}`;

  await executeSql(
    `UPDATE iot_devices SET last_seen = ?, status = ?, last_error = ?, updated_at = ? WHERE society_id = ? AND id = ?`,
    [nowIso(), liveOk ? 'ONLINE' : 'DEGRADED', liveOk ? null : detail, nowIso(), societyId, id]
  );
  await logEvent(societyId, id, 'command', summary, { command, simulated, detail });

  return { ok: liveOk, command, simulated, summary, detail, device_id: id };
}

/* ------------------------------------------------------------------ *
 * Ingest — hardware pushes telemetry in
 * ------------------------------------------------------------------ */

export async function ingestDevicePayload(
  ingestToken: string,
  payload: Record<string, unknown>,
  sourceHint?: string
): Promise<{
  ok: boolean;
  device?: string;
  category?: string;
  error?: string;
  tamper?: { kind: string; location: string };
}> {
  const rows = await querySql(`SELECT * FROM iot_devices WHERE ingest_token = ?`, [ingestToken]);
  if (rows.length === 0) return { ok: false, error: 'Unknown device token' };
  const device = rows[0];
  const societyId = String(device.society_id);
  const id = String(device.id);
  const category = String(device.category);

  const body = payload || {};
  const levelPct =
    body.level_pct ?? body.level ?? body.tank_level ?? (body.data as Record<string, unknown> | undefined)?.level_pct;
  const relay = body.relay ?? body.pump ?? body.relay_state;

  if (category === 'water' && levelPct !== undefined) {
    const pct = Math.max(0, Math.min(100, Number(levelPct)));
    // Keep the reading as a sample so the refill forecast has a real series to work from. The tank
    // the ingest route updates is the first tank of the society, so the sample is attributed to it.
    const tankRow = await querySql(`SELECT id FROM water_tanks WHERE society_id = ? ORDER BY id LIMIT 1`, [societyId]);
    recordLevel({ societyId, tankId: String(tankRow[0]?.id || ''), levelPct: pct, pumpRunning: false }).catch(
      () => undefined
    );
    await executeSql(
      `UPDATE water_tanks SET level_percentage = ?, current_litres = CAST(capacity_litres * ? / 100 AS INTEGER),
         last_sensor_ping = ?, sensor_health = 'Optimal'
       WHERE society_id = ? AND id = (SELECT id FROM water_tanks WHERE society_id = ? ORDER BY id LIMIT 1)`,
      [pct, pct, nowIso(), societyId, societyId]
    );
  }
  if (category === 'water' && relay !== undefined) {
    await executeSql(
      `UPDATE water_pumps SET state = ?, last_state_changed = ? WHERE society_id = ?`,
      [relay ? 'RUNNING' : 'IDLE', nowIso(), societyId]
    );
  }
  if (category === 'biometric' && (body.user_id || body.employee_no || body.pin)) {
    await executeSql(
      `INSERT INTO guard_face_verification_logs (id, society_id, guard_id, guard_name, captured_photo_url,
         master_photo_url, match_score, status, verification_notes, verified_at, operator_type)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'VERIFIED', ?, ?, 'BIOMETRIC_TERMINAL_PUSH')`,
      [
        `bio_${crypto.randomBytes(6).toString('hex')}`,
        societyId,
        String(body.user_id || body.employee_no || body.pin),
        String(body.name || body.guard_name || 'Biometric punch'),
        String(body.photo_url || ''),
        String(body.master_photo_url || ''),
        Number(body.similarity || 0.96),
        sourceHint || 'biometric_push',
        nowIso(),
      ]
    );
  }

  // A camera or sensor can report that it has been disturbed. The caller turns
  // that into a colony incident so the alarm and the drone response fire.
  const tamper = body.tamper ?? body.tamper_detected ?? body.obstructed;
  if (tamper) {
    const kind = String(body.tamper_kind || body.event || 'VIEW_OBSTRUCTED');
    await executeSql(
      `UPDATE iot_devices SET status = 'TAMPERED', last_error = ?, last_seen = ?, updated_at = ? WHERE id = ?`,
      [`Tamper detected: ${kind}`, nowIso(), nowIso(), id]
    );
    await logEvent(societyId, id, 'error', `${device.name} reported tamper (${kind})`, body);
    return {
      ok: true,
      device: String(device.name),
      category,
      tamper: { kind, location: String(device.location || device.zone || '') },
    };
  }

  await executeSql(
    `UPDATE iot_devices SET status = 'ONLINE', last_seen = ?, last_error = NULL, updated_at = ? WHERE id = ?`,
    [nowIso(), nowIso(), id]
  );
  await logEvent(
    societyId,
    id,
    'telemetry',
    `${device.name} pushed telemetry${sourceHint ? ` via ${sourceHint}` : ''}`,
    body
  );

  return { ok: true, device: String(device.name), category };
}

/* ------------------------------------------------------------------ *
 * Demo seed — the full fabric, connected and reporting
 * ------------------------------------------------------------------ */

const DEMO_DEVICES: Array<{
  catalogId: string;
  name: string;
  host?: string;
  port?: number;
  serial?: string;
  location: string;
  zone: string;
  linked?: string;
  status?: string;
}> = [
  { catalogId: 'water-trueterral-wlc', name: 'Overhead tank controller (Tower Manhattan)', host: '10.20.4.11', port: 502, location: 'Pump room, Tower Manhattan', zone: 'Water', linked: 'tank_oh_manhattan', status: 'ONLINE' },
  { catalogId: 'water-aquasense-ultrasonic', name: 'Sump ultrasonic level (Tower Brooklyn)', host: '10.20.4.12', port: 8883, location: 'Sump, Tower Brooklyn', zone: 'Water', linked: 'tank_sump_brooklyn', status: 'ONLINE' },
  { catalogId: 'water-shelly-pump', name: 'Pump relay + power meter (Pump house A)', host: '10.20.4.13', port: 80, location: 'Pump house A', zone: 'Water', linked: 'pump_1', status: 'ONLINE' },
  { catalogId: 'bio-essl-x990', name: 'Guard attendance terminal (Main gate)', serial: 'CQZ7220100123', location: 'Gate 01 cabin', zone: 'Security', status: 'ONLINE' },
  { catalogId: 'bio-zkteco-speedface', name: 'Face + palm reader (Clubhouse)', serial: 'ZK-V5L-88214', location: 'Clubhouse entry', zone: 'Security', status: 'ONLINE' },
  { catalogId: 'bio-realtime-t304', name: 'Staff attendance (Service yard)', serial: 'RT-T304-5512', location: 'Service yard', zone: 'Security', status: 'DEGRADED' },
  { catalogId: 'cctv-hikvision-dome', name: 'Gate 01 main entrance camera', host: '10.20.5.21', port: 554, location: 'Gatehouse barrier', zone: 'Gate 01', linked: 'cam_nyc_1', status: 'ONLINE' },
  { catalogId: 'cctv-cpplus-bullet', name: 'Perimeter wall south-east camera', host: '10.20.5.22', port: 554, location: 'Corner watch pillar #4', zone: 'Perimeter', linked: 'cam_nyc_5', status: 'ONLINE' },
  { catalogId: 'cctv-dahua-ptz', name: 'Clubhouse PTZ camera', host: '10.20.5.23', port: 554, location: 'Pool deck wide angle', zone: 'Clubhouse', linked: 'cam_nyc_3', status: 'ONLINE' },
  { catalogId: 'cctv-nvr-hik', name: 'NVR 8-channel recorder', host: '10.20.5.20', port: 80, location: 'Security room rack', zone: 'Security', status: 'ONLINE' },
  { catalogId: 'drone-dji-mavic3t', name: 'Aerial sentinel (thermal)', host: 'es-flight-api-cn.djigate.com', port: 443, serial: 'AG4K-NYC-88214', location: 'Clubhouse helipad dock', zone: 'Airspace', linked: 'dc_soc_nyc_indore', status: 'ONLINE' },
  { catalogId: 'drone-ideaforge-q4i', name: 'Night patrol drone (Indian-made)', host: '10.20.6.12', port: 14550, location: 'Dock north roof', zone: 'Airspace', status: 'ONLINE' },
  { catalogId: 'access-hik-barrier', name: 'Vehicle boom barrier (Gate 01)', host: '10.20.7.31', port: 80, location: 'Gate 01 inbound lane', zone: 'Gate 01', status: 'ONLINE' },
  { catalogId: 'energy-secure-meter', name: 'Pump house energy meter', host: '10.20.4.14', port: 502, location: 'Pump house A panel', zone: 'Utilities', status: 'ONLINE' },
  { catalogId: 'gw-esp32', name: 'RS485 Modbus bridge (pump room)', host: '10.20.4.10', port: 1883, serial: 'A4:CF:12:88:21:0B', location: 'Pump room A', zone: 'Utilities', status: 'ONLINE' },
  { catalogId: 'gw-shelly-plus', name: 'Dry-contact bridge (gate relays)', host: '10.20.7.30', port: 80, location: 'Gate 01 panel', zone: 'Gate 01', status: 'ONLINE' },
];

export async function ensureDemoDevices(): Promise<void> {
  const existing = await querySql(`SELECT COUNT(*) AS c FROM iot_devices WHERE society_id = ?`, [DEMO_SOCIETY_ID]);
  if (Number(existing[0]?.c || 0) > 0) return;

  for (const item of DEMO_DEVICES) {
    const entry = DEVICE_CATALOG.find((row) => row.catalogId === item.catalogId);
    if (!entry) continue;
    const id = `dev_${crypto.randomBytes(6).toString('hex')}`;
    await executeSql(
      `INSERT INTO iot_devices (id, society_id, name, category, brand, model, catalog_id, protocol, transport,
        host, port, serial_number, location, zone, linked_entity, mode, status, ingest_token, firmware,
        latency_ms, last_seen)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'simulated', ?, ?, ?, ?, ?)`,
      [
        id,
        DEMO_SOCIETY_ID,
        item.name,
        entry.category,
        entry.brand,
        entry.model,
        entry.catalogId,
        entry.protocol,
        entry.transport,
        item.host || null,
        item.port || entry.defaultPort,
        item.serial || null,
        item.location,
        item.zone,
        item.linked || null,
        item.status || 'ONLINE',
        token(),
        'v2.4.1',
        12 + Math.floor(Math.random() * 26),
        nowIso(),
      ]
    );
  }

  await logEvent(
    DEMO_SOCIETY_ID,
    'dev_fabric',
    'pair',
    `${DEMO_DEVICES.length} devices connected across water, biometric, CCTV, drone, gate and energy`,
    { seeded: DEMO_DEVICES.length }
  );
}

/* ------------------------------------------------------------------ *
 * Palm Greens runs a different stack on purpose: every society picks
 * the hardware it wants, and one colony's devices never appear in
 * another colony's fabric.
 * ------------------------------------------------------------------ */

const PALM_GREENS_DEVICES: Array<{
  catalogId: string;
  name: string;
  host?: string;
  port?: number;
  serial?: string;
  location: string;
  zone: string;
  linked?: string;
  status?: string;
}> = [
  { catalogId: 'water-robokits-jsn', name: 'Sump level sensor (Basement 2)', host: '10.40.4.11', port: 502, location: 'Basement 2 sump', zone: 'Water', status: 'ONLINE' },
  { catalogId: 'water-sonoff-th', name: 'Booster pump relay (Block C)', host: '10.40.4.12', port: 80, location: 'Block C pump niche', zone: 'Water', status: 'ONLINE' },
  { catalogId: 'bio-matrix-cosec', name: 'Staff biometric (Service gate)', serial: 'MX-COSEC-77120', location: 'Service gate', zone: 'Security', status: 'ONLINE' },
  { catalogId: 'bio-suprema-biostation', name: 'Resident face entry (Clubhouse)', serial: 'SUP-BS2-3391', location: 'Clubhouse lobby', zone: 'Security', status: 'ONLINE' },
  { catalogId: 'cctv-cpplus-bullet', name: 'Tower A lift lobby camera', host: '10.40.5.21', port: 554, location: 'Tower A lift lobby', zone: 'Towers', status: 'ONLINE' },
  { catalogId: 'cctv-ezviz-c6n', name: 'Children play area camera', host: '10.40.5.22', port: 554, location: 'Play area', zone: 'Amenities', status: 'ONLINE' },
  { catalogId: 'cctv-tplink-tapo', name: 'Visitor parking camera', host: '10.40.5.23', port: 554, location: 'Visitor parking', zone: 'Parking', status: 'ONLINE' },
  { catalogId: 'drone-garuda-droni', name: 'Patrol drone (Garuda)', host: '10.40.6.11', port: 14550, location: 'Clubhouse roof dock', zone: 'Airspace', status: 'ONLINE' },
  { catalogId: 'access-faac-gate', name: 'Pedestrian swing gate (Gate 02)', host: '10.40.7.21', port: 80, location: 'Gate 02 pedestrian lane', zone: 'Gate 02', status: 'ONLINE' },
  { catalogId: 'access-osdp-reader', name: 'OSDP card reader (Tower B)', host: '10.40.7.22', port: 80, location: 'Tower B entrance', zone: 'Towers', status: 'ONLINE' },
  { catalogId: 'energy-lt-em', name: 'LT energy meter (Common area)', host: '10.40.4.13', port: 502, location: 'LT panel, Block A', zone: 'Utilities', status: 'ONLINE' },
  { catalogId: 'gw-tuya-zigbee', name: 'Zigbee gateway (clubhouse)', host: '10.40.8.11', port: 6668, location: 'Clubhouse ceiling', zone: 'Utilities', status: 'ONLINE' },
];

const PALM_GREENS_SOCIETY_ID = 'soc_pg_982';

export async function ensureColonyDevices(): Promise<void> {
  const existing = await querySql(`SELECT COUNT(*) AS c FROM iot_devices WHERE society_id = ?`, [PALM_GREENS_SOCIETY_ID]);
  if (Number(existing[0]?.c || 0) > 0) return;

  for (const item of PALM_GREENS_DEVICES) {
    const entry = DEVICE_CATALOG.find((row) => row.catalogId === item.catalogId);
    if (!entry) continue;
    await executeSql(
      `INSERT INTO iot_devices (id, society_id, name, category, brand, model, catalog_id, protocol, transport,
        host, port, serial_number, location, zone, linked_entity, mode, status, ingest_token, firmware,
        latency_ms, last_seen)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'simulated', ?, ?, ?, ?, ?)`,
      [
        `dev_${crypto.randomBytes(6).toString('hex')}`,
        PALM_GREENS_SOCIETY_ID,
        item.name,
        entry.category,
        entry.brand,
        entry.model,
        entry.catalogId,
        entry.protocol,
        entry.transport,
        item.host || null,
        item.port || entry.defaultPort,
        item.serial || null,
        item.location,
        item.zone,
        item.linked || null,
        item.status || 'ONLINE',
        token(),
        'v1.9.4',
        14 + Math.floor(Math.random() * 22),
        nowIso(),
      ]
    );
  }

  await logEvent(
    PALM_GREENS_SOCIETY_ID,
    'dev_fabric',
    'pair',
    `${PALM_GREENS_DEVICES.length} devices connected on Palm Greens' own chosen stack`,
    { seeded: PALM_GREENS_DEVICES.length }
  );
}
