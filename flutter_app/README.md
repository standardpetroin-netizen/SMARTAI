# smartaisociety · all-in-one app (Flutter)

One Flutter codebase, one installable app, six terminals — all on the smartaisociety.com
theme (ink `#05070D`, cyan `#06B6D4`, brand blue `#2563EB`, Outfit + Plus Jakarta Sans +
JetBrains Mono).

| Terminal | Screen | Route | What it covers |
| --- | --- | --- | --- |
| Resident Mobile App | `lib/screens/resident_screen.dart` | `/#/resident` | utility ledger, 1-tap UPI payment, helpdesk tickets, circulars, visitor OTP pass with QR |
| Smart Gate Security | `lib/screens/gate_terminal_screen.dart` | `/#/gate` | guard duty card, NFC/QR checkpoint rounds with geofence scan, courier OTP clearance, incident log + SOS |
| Autonomous Drone Command | `lib/screens/drone_command_screen.dart` | `/#/drone` | live telemetry, rapid dispatch, strobe/siren deterrent, scheduled patrols, flight audit log, airframe binding |
| Automated IoT Water Ops | `lib/screens/water_ops_screen.dart` | `/#/water` | tank levels in litres, pump relay start/stop, overflow failsafe |
| Society Admin Panel | `lib/screens/society_admin_screen.dart` | `/#/committee` | collection health, flats roster search, complaint SLA actions, notice broadcast, staff roster, bulk invoice generation |
| Site Admin Master Console | `lib/screens/site_admin_screen.dart` | `/#/master` | VPS/cluster diagnostics, table inventory, ad-hoc SQL runner, full SQL dump export, tenant list |

## Run

```bash
cd flutter_app
flutter pub get
flutter run -d chrome            # local dev
```

## Build the web bundle that the Express app serves at /app

```bash
cd flutter_app
flutter build web --release --base-href /app/
rm -rf web_build && mkdir -p web_build
cp -r build/web/. web_build/ && rm -rf web_build/canvaskit
```

`web_build/` is committed and mounted by `server.ts` at `https://smartaisociety.com/app`.
Canvaskit loads from the Flutter CDN, so the folder is dropped from the bundle.

## Native builds

```bash
flutter build apk --release      # Android
flutter build ios --release      # iOS (needs macOS + Xcode)
```

The API base URL resolves automatically: relative `/api` on web (same origin), and
`https://smartaisociety.com` on mobile. Override with
`--dart-define=API_BASE=https://your-host`.
