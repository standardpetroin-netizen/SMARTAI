import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';
import '../widgets/live_feed.dart';

class DroneCommandScreen extends StatefulWidget {
  const DroneCommandScreen({super.key});

  @override
  State<DroneCommandScreen> createState() => _DroneCommandScreenState();
}

class _DroneCommandScreenState extends State<DroneCommandScreen> {
  late Future<_DroneData> _future = _load();
  String _zone = 'North Perimeter & Shrubbery Blindspots';
  bool _busy = false;

  static const _zones = [
    'North Perimeter & Shrubbery Blindspots',
    'Basement Parking B1 / B2',
    'Clubhouse Roof & Pool Deck',
    'Tower C-D Terrace Array',
    'Back Service Gate & Transformer Yard',
  ];

  Future<_DroneData> _load() async {
    final results = await Future.wait([
      Api.droneTelemetry(),
      Api.dronePatrols(),
      Api.droneLogs(),
      Api.droneConnection(),
      Api.droneConfig(),
      Api.colonyPolicy(),
      Api.notifications(limit: 8),
    ]);
    return _DroneData(
      telemetry: asMap(results[0]),
      patrols: asList(results[1]),
      logs: asList(results[2]),
      connection: asMap(results[3]),
      config: asMap(results[4]),
      policy: asMap(results[5]),
      feed: asMap(results[6]),
    );
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'Autonomous ATR sentinel',
      title: 'Drone command',
      subtitle: 'Live FLIR telemetry, breach dispatch inside five minutes, strobe deterrence and geo-stamped flight logs.',
      onBack: () => Navigator.of(context).pop(),
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.muted),
          tooltip: 'Refresh telemetry',
        ),
      ],
      body: AsyncView<_DroneData>(
        future: _future,
        onRetry: _refresh,
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TelemetryHero(telemetry: data.telemetry),
            const SizedBox(height: 14),
            SectionTitle(
              title: 'Aerial downlink',
              kicker: 'Live flight camera',
              subtitle: 'Configured by your colony admin',
              trailing: Pill(
                '${s(data.config, 'stream_url').isEmpty ? 'SIM FEED' : 'LIVE'}',
                color: s(data.config, 'stream_url').isEmpty ? AppColors.amber : AppColors.emerald,
                dense: true,
              ),
            ),
            const SizedBox(height: 10),
            LiveFeed(
              label: '${s(data.telemetry, 'callsign', 'SENTINEL')} · aerial',
              url: s(data.config, 'stream_url'),
              zone: s(data.telemetry, 'currentZone'),
              online: s(data.telemetry, 'status') != 'OFFLINE',
              overlayNote: s(data.telemetry, 'thermalMode', 'FLIR'),
            ),
            const SizedBox(height: 16),
            _TriggerModes(
              policy: data.policy,
              feed: data.feed,
              busy: _busy,
              onArmChanged: (armed) => _setAutoDrone(armed),
            ),
            const SizedBox(height: 16),
            if (ColonySession.isAdmin) ...[
              _FlightControls(
                busy: _busy,
                onCommand: (action) => _flightCommand(action),
                onDeterrent: (strobe, siren) => _deterrent(strobe: strobe, siren: siren),
                telemetry: data.telemetry,
              ),
              const SizedBox(height: 18),
              const SectionTitle(title: 'Rapid breach dispatch', kicker: 'Mission control', subtitle: 'Launch the sentinel to any blindspot in the township'),
              Glass(
                padding: const EdgeInsets.all(14),
                accent: AppColors.violet,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSelect(label: 'Target zone', value: _zone, options: _zones, onChanged: (v) => setState(() => _zone = v)),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Dispatch drone to zone',
                      icon: Icons.flight_takeoff_rounded,
                      gradient: AppGrad.violet,
                      expand: true,
                      busy: _busy,
                      onPressed: _busy ? null : () => _dispatch(),
                    ),
                  ],
                ),
              ),
            ] else
              const _ViewerNotice(),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Scheduled patrols',
              kicker: 'Nightly flight plan',
              trailing: Pill('${data.patrols.where((p) => s(p, 'status') == 'Active').length} active', color: AppColors.emerald, dense: true),
            ),
            ...data.patrols.map((patrol) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PatrolCard(
                    patrol: patrol,
                    onToggle: ColonySession.isAdmin ? () => _togglePatrol(patrol) : null,
                  ),
                )),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Flight audit log',
              kicker: 'Geo-stamped missions',
              trailing: Pill('${data.logs.length} missions', dense: true, color: AppColors.violet),
            ),
            ...data.logs.take(6).map((log) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _FlightLogCard(log: log, onReview: () => _reviewLog(log)),
                )),
            const SizedBox(height: 18),
            const SectionTitle(title: 'Airframe & dock link', kicker: 'Connection'),
            _ConnectionCard(connection: data.connection, onTest: _testConnection),
          ],
        ),
      ),
    );
  }

  Future<void> _setAutoDrone(bool armed) async {
    setState(() => _busy = true);
    try {
      await Api.setColonyPolicy({'autoDrone': armed});
      _refresh();
      if (mounted) {
        toastOk(
          context,
          armed
              ? 'Automatic response armed: theft or camera tamper launches the drone.'
              : 'Automatic response off: the drone only flies when you dispatch it.',
        );
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _flightCommand(String action) async {
    setState(() => _busy = true);
    try {
      final result = await Api.droneFlightControl(action, zone: _zone);
      _refresh();
      if (mounted) toastOk(context, s(result, 'message', 'Flight command $action accepted.'));
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deterrent({required bool strobe, required bool siren}) async {
    try {
      final result = await Api.droneDeterrent(strobe: strobe, siren: siren);
      _refresh();
      if (mounted) toastOk(context, s(result, 'message', 'Deterrent payload updated.'));
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  Future<void> _dispatch() async {
    setState(() => _busy = true);
    try {
      final result = await Api.droneDispatch(_zone, 'Manual dispatch from drone command');
      _refresh();
      if (mounted) {
        await showAppSheet<void>(
          context,
          title: 'Sentinel launched',
          subtitle: s(result, 'message', 'Drone en route to the selected zone.'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeyValue(label: 'Mission', value: s(result, 'mission_id', s(result, 'missionId', '—'))),
              KeyValue(label: 'Zone', value: _zone, mono: false),
              KeyValue(label: 'Callsign', value: s(asMap(result['telemetry']), 'callsign', 'SKY-SENTINEL-01')),
              const SizedBox(height: 14),
              AppButton(label: 'Done', expand: true, onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        );
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePatrol(dynamic patrol) async {
    final status = s(patrol, 'status', 'Active') == 'Active' ? 'Paused' : 'Active';
    try {
      await Api.dronePatrolStatus(s(patrol, 'id'), status);
      _refresh();
      if (mounted) toastOk(context, 'Patrol ${status.toLowerCase()}.');
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  Future<void> _reviewLog(dynamic log) async {
    final remarks = TextEditingController(text: 'Reviewed and verified by RWA Committee.');
    final ok = await showAppSheet<bool>(
      context,
      title: 'Review flight log',
      subtitle: '${s(log, 'mission_id', 'Mission')} · ${s(log, 'perimeter_zone', 'Zone')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppField(label: 'Committee remarks', controller: remarks, maxLines: 3),
          const SizedBox(height: 16),
          AppButton(
            label: 'Save review',
            icon: Icons.verified_rounded,
            expand: true,
            onPressed: () async {
              try {
                await Api.reviewFlightLog(s(log, 'id'), remarks.text.trim());
                if (context.mounted) Navigator.of(context).pop(true);
              } catch (err) {
                if (context.mounted) toastErr(context, '$err');
              }
            },
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      _refresh();
      toastOk(context, 'Flight log reviewed and archived.');
    }
  }

  Future<void> _testConnection() async {
    try {
      final result = await Api.droneConnectTest();
      if (mounted) {
        await showAppSheet<void>(
          context,
          title: 'Link test',
          subtitle: s(result, 'message', 'Handshake completed.'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeyValue(label: 'Status', value: s(result, 'connectionStatus', 'ONLINE')),
              KeyValue(label: 'Latency', value: '${numOf(result, 'pingLatencyMs', 18).round()} ms'),
              KeyValue(label: 'Signal', value: '${numOf(result, 'signalStrengthPct', 99).round()}%'),
              const SizedBox(height: 14),
              AppButton(label: 'Close', expand: true, onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        );
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }
}

class _DroneData {
  _DroneData({
    required this.telemetry,
    required this.patrols,
    required this.logs,
    required this.connection,
    required this.config,
    required this.policy,
    required this.feed,
  });
  final Map<String, dynamic> telemetry;
  final List<dynamic> patrols;
  final List<dynamic> logs;
  final Map<String, dynamic> connection;
  final Map<String, dynamic> config;
  final Map<String, dynamic> policy;
  final Map<String, dynamic> feed;
}

class _TelemetryHero extends StatelessWidget {
  const _TelemetryHero({required this.telemetry});
  final Map<String, dynamic> telemetry;

  @override
  Widget build(BuildContext context) {
    final battery = numOf(telemetry, 'batteryPct', 0);
    final status = s(telemetry, 'status', 'DOCKED');
    final sensors = listOf(telemetry, 'activeSensors');

    return Glass(
      padding: const EdgeInsets.all(16),
      accent: AppColors.violet,
      glow: true,
      child: Column(
        children: [
          Row(
            children: [
              Ring(
                value: battery / 100,
                size: 72,
                thickness: 7,
                color: battery > 40 ? AppColors.emerald : AppColors.amber,
                label: '${battery.round()}%',
                sub: 'BATTERY',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s(telemetry, 'callsign', 'SKY-SENTINEL-01'), style: AppText.h3.copyWith(fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(s(telemetry, 'model', 'AeroGuard Autonomous Quadcopter'),
                        style: AppText.bodySmall.copyWith(fontSize: 10.5), maxLines: 2),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Pill(status, color: AppColors.violet, dense: true),
                        const SizedBox(width: 6),
                        Pill(s(telemetry, 'thermalMode', 'FLIR'), color: AppColors.cyan, dense: true),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatChip(label: 'ALT', value: '${numOf(telemetry, 'altitudeMeters').toStringAsFixed(1)} m', color: AppColors.cyan, icon: Icons.height_rounded),
              StatChip(label: 'SPD', value: '${numOf(telemetry, 'speedKmh').toStringAsFixed(1)} km/h', color: AppColors.amber, icon: Icons.speed_rounded),
              StatChip(label: 'ZONE', value: s(telemetry, 'currentZone', 'Dock'), color: AppColors.violet, icon: Icons.place_rounded),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 110,
            child: CustomPaint(
              painter: _FlightDeckPainter(
                altitude: numOf(telemetry, 'altitudeMeters').toDouble(),
                strobe: boolOf(telemetry, 'strobeDeterrentActive'),
                siren: boolOf(telemetry, 'acousticSirenActive'),
              ),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: sensors
                  .map((sensor) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceHi,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Text('$sensor', style: AppText.monoStyle.copyWith(fontSize: 8.5, color: AppColors.muted)),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.flight_land_rounded, size: 12, color: AppColors.faint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(s(telemetry, 'dockStation', 'Autonomous weatherproof dock'),
                    style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FlightDeckPainter extends CustomPainter {
  _FlightDeckPainter({required this.altitude, required this.strobe, required this.siren});
  final double altitude;
  final bool strobe;
  final bool siren;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()
      ..shader = LinearGradient(
        colors: [AppColors.inkSoft, AppColors.surface.withValues(alpha: 0.9)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Offset.zero & size);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)), bg);

    // horizon lines
    final grid = Paint()
      ..color = AppColors.violet.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 1; i < 8; i++) {
      final x = size.width * i / 8;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }

    // drone
    final center = Offset(size.width * 0.5, size.height * 0.45);
    final drone = Paint()..color = AppColors.violet;
    canvas.drawCircle(center, 13, Paint()..color = AppColors.violet.withValues(alpha: 0.18));
    canvas.drawCircle(center, 6, drone);
    for (final offset in [const Offset(-16, -8), const Offset(16, -8), const Offset(-16, 8), const Offset(16, 8)]) {
      canvas.drawLine(center, center + offset, Paint()..color = AppColors.violet.withValues(alpha: 0.7)..strokeWidth = 1.6);
      canvas.drawCircle(center + offset, 4, Paint()..color = AppColors.cyan.withValues(alpha: 0.85));
    }

    if (strobe) {
      canvas.drawCircle(
        center,
        26,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = AppColors.amber.withValues(alpha: 0.6),
      );
    }
    if (siren) {
      for (var i = 1; i <= 3; i++) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 26 + i * 12),
          math.pi * 1.15,
          math.pi * 0.7,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = AppColors.red.withValues(alpha: 0.35 / i),
        );
      }
    }

    final label = TextPainter(
      text: TextSpan(
        text: 'ALT ${altitude.toStringAsFixed(1)} M · FLIR IRONBOW · LIVE LINK',
        style: TextStyle(
          fontFamily: AppText.mono,
          fontSize: 8.5,
          letterSpacing: 1,
          color: AppColors.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(12, size.height - 18));
  }

  @override
  bool shouldRepaint(covariant _FlightDeckPainter old) =>
      old.altitude != altitude || old.strobe != strobe || old.siren != siren;
}

class _FlightControls extends StatelessWidget {
  const _FlightControls({
    required this.busy,
    required this.onCommand,
    required this.onDeterrent,
    required this.telemetry,
  });

  final bool busy;
  final ValueChanged<String> onCommand;
  final void Function(bool strobe, bool siren) onDeterrent;
  final Map<String, dynamic> telemetry;

  @override
  Widget build(BuildContext context) {
    final strobe = boolOf(telemetry, 'strobeDeterrentActive');
    final siren = boolOf(telemetry, 'acousticSirenActive');

    return Glass(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('FLIGHT CONTROL', style: AppText.kicker.copyWith(color: AppColors.faint)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GhostButton(label: 'Takeoff patrol', icon: Icons.flight_takeoff_rounded, dense: true, color: AppColors.emerald, onPressed: busy ? null : () => onCommand('TAKEOFF')),
              GhostButton(label: 'Return home', icon: Icons.home_rounded, dense: true, color: AppColors.cyan, onPressed: busy ? null : () => onCommand('RTH')),
              GhostButton(label: 'Hold', icon: Icons.pause_rounded, dense: true, color: AppColors.amber, onPressed: busy ? null : () => onCommand('HOVER')),
              GhostButton(label: 'Land', icon: Icons.flight_land_rounded, dense: true, color: AppColors.violet, onPressed: busy ? null : () => onCommand('LAND')),
            ],
          ),
          const Divider(color: AppColors.lineSoft, height: 24),
          Text('DETERRENCE PAYLOAD', style: AppText.kicker.copyWith(color: AppColors.faint)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _DeterrentTile(
                  label: 'Strobe',
                  sub: '12,000 lumen',
                  active: strobe,
                  accent: AppColors.amber,
                  onTap: () => onDeterrent(!strobe, siren),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DeterrentTile(
                  label: 'Siren',
                  sub: '110 dB acoustic',
                  active: siren,
                  accent: AppColors.red,
                  onTap: () => onDeterrent(strobe, !siren),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeterrentTile extends StatelessWidget {
  const _DeterrentTile({
    required this.label,
    required this.sub,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final String sub;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.14) : AppColors.surfaceHi,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: active ? accent.withValues(alpha: 0.5) : AppColors.line),
        ),
        child: Row(
          children: [
            Icon(active ? Icons.flash_on_rounded : Icons.flash_off_rounded, size: 16, color: active ? accent : AppColors.faint),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppText.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: active ? accent : AppColors.textSoft)),
                  Text(sub, style: AppText.monoStyle.copyWith(fontSize: 8.5, color: AppColors.faint)),
                ],
              ),
            ),
            Pill(active ? 'Armed' : 'Off', color: active ? accent : AppColors.faint, dense: true),
          ],
        ),
      ),
    );
  }
}

class _PatrolCard extends StatelessWidget {
  const _PatrolCard({required this.patrol, this.onToggle});
  final dynamic patrol;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final active = s(patrol, 'status', 'Active') == 'Active';
    return Glass(
      padding: const EdgeInsets.all(13),
      accent: active ? AppColors.emerald : AppColors.amber,
      radius: AppRadius.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(s(patrol, 'patrol_name', 'Patrol'),
                    style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
              ),
              Pill(s(patrol, 'status', 'Active'), color: active ? AppColors.emerald : AppColors.amber, dense: true),
            ],
          ),
          const SizedBox(height: 7),
          Text(s(patrol, 'flight_path', 'Perimeter route'), style: AppText.bodySmall.copyWith(fontSize: 10.5, height: 1.4)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              StatChip(label: 'Time', value: s(patrol, 'patrol_time', '—'), color: AppColors.cyan, icon: Icons.schedule_rounded),
              StatChip(label: 'Alt', value: '${numOf(patrol, 'altitude_m').round()} m', color: AppColors.violet, icon: Icons.height_rounded),
              StatChip(label: 'Next', value: s(patrol, 'next_run', '—'), color: AppColors.amber, icon: Icons.update_rounded),
            ],
          ),
          const SizedBox(height: 10),
          GhostButton(
            label: active ? 'Pause patrol' : 'Resume patrol',
            icon: active ? Icons.pause_rounded : Icons.play_arrow_rounded,
            dense: true,
            color: active ? AppColors.amber : AppColors.emerald,
            onPressed: onToggle,
          ),
        ],
      ),
    );
  }
}

class _FlightLogCard extends StatelessWidget {
  const _FlightLogCard({required this.log, required this.onReview});
  final dynamic log;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final status = s(log, 'verification_status', 'REVIEW');
    final threat = boolOf(log, 'threat_detected');
    final accent = threat ? AppColors.red : AppColors.emerald;

    return Glass(
      padding: const EdgeInsets.all(13),
      accent: accent,
      radius: AppRadius.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(status, color: accent, dense: true),
              const Spacer(),
              Text(s(log, 'mission_id', 'MISSION'), style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
            ],
          ),
          const SizedBox(height: 7),
          Text(s(log, 'perimeter_zone', 'Zone'), style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
          const SizedBox(height: 3),
          Text('${s(log, 'mission_type', 'PATROL')} · ${s(log, 'trigger_source', 'Scheduled')}',
              style: AppText.bodySmall.copyWith(fontSize: 10.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              StatChip(label: 'Dur', value: '${numOf(log, 'duration_seconds').round()}s', color: AppColors.cyan, icon: Icons.timer_rounded),
              StatChip(label: 'Alt', value: '${numOf(log, 'max_altitude_meters').toStringAsFixed(0)} m', color: AppColors.violet, icon: Icons.height_rounded),
              StatChip(label: 'Battery', value: '${numOf(log, 'battery_start_pct').round()}→${numOf(log, 'battery_end_pct').round()}%', color: AppColors.amber, icon: Icons.battery_5_bar_rounded),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(
                  s(log, 'rwa_remarks', 'Awaiting committee review'),
                  style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted),
                  maxLines: 2,
                ),
              ),
              GhostButton(label: 'Review', icon: Icons.rate_review_rounded, dense: true, color: AppColors.cyan, onPressed: onReview),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.connection, required this.onTest});
  final Map<String, dynamic> connection;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final connected = boolOf(connection, 'isConnected', true);
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: connected ? AppColors.emerald : AppColors.red,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${s(connection, 'manufacturer', 'Autel')} ${s(connection, 'modelName', 'EVO Max 4T')}',
                    style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
              ),
              Pill(s(connection, 'connectionStatus', 'ONLINE'), color: connected ? AppColors.emerald : AppColors.red, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          KeyValue(label: 'Serial', value: s(connection, 'serialNumber', '—')),
          KeyValue(label: 'Protocol', value: s(connection, 'connectionProtocol', '—')),
          KeyValue(label: 'Firmware', value: s(connection, 'firmwareVersion', '—')),
          KeyValue(label: 'Latency', value: '${numOf(connection, 'pingLatencyMs', 18).round()} ms · ${numOf(connection, 'signalStrengthPct', 99).round()}% signal'),
          KeyValue(label: 'Dock', value: s(connection, 'dockStationId', '—')),
          const SizedBox(height: 12),
          GhostButton(label: 'Test link', icon: Icons.wifi_tethering_rounded, dense: true, color: AppColors.emerald, onPressed: onTest),
        ],
      ),
    );
  }
}

/// The two ways this colony's drone leaves the dock.
class _TriggerModes extends StatelessWidget {
  const _TriggerModes({
    required this.policy,
    required this.feed,
    required this.busy,
    required this.onArmChanged,
  });

  final Map<String, dynamic> policy;
  final Map<String, dynamic> feed;
  final bool busy;
  final ValueChanged<bool> onArmChanged;

  @override
  Widget build(BuildContext context) {
    final armed = policy['autoDrone'] == true;
    final drone = asMap(feed['drone']);
    final lastTrigger = drone['lastTrigger'] == null ? '' : '${drone['lastTrigger']}';
    final airborne = drone['airborne'] == true;

    return Glass(
      padding: const EdgeInsets.all(14),
      accent: armed ? AppColors.emerald : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('TWO WAYS IT FLIES', style: AppText.kicker.copyWith(fontSize: 9.5, color: AppColors.faint)),
              const Spacer(),
              Pill(
                airborne ? 'AIRBORNE' : (armed ? 'AUTO ARMED' : 'MANUAL ONLY'),
                color: airborne ? AppColors.red : (armed ? AppColors.emerald : AppColors.amber),
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ModeRow(
            icon: Icons.pan_tool_alt_rounded,
            title: '1 · Society admin triggers it',
            body: 'The admin dispatches the sentinel by hand from this terminal, any hour, any zone.',
            color: AppColors.violet,
            trailing: Pill('ADMIN', color: AppColors.violet, dense: true),
          ),
          const SizedBox(height: 10),
          _ModeRow(
            icon: Icons.sensors_rounded,
            title: '2 · It answers on its own',
            body: 'A theft attempt, forced entry, or any camera of this colony being disturbed (lens covered, view pushed, cable pulled) launches the drone automatically and alarms every resident.',
            color: armed ? AppColors.emerald : AppColors.amber,
            trailing: ColonySession.isAdmin
                ? Switch(
                    value: armed,
                    activeThumbColor: AppColors.emerald,
                    onChanged: busy ? null : onArmChanged,
                  )
                : Pill(armed ? 'ARMED' : 'OFF', color: armed ? AppColors.emerald : AppColors.amber, dense: true),
          ),
          if (lastTrigger.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.history_rounded, size: 13, color: AppColors.faint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Last launch: $lastTrigger',
                    style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.icon,
    required this.title,
    required this.body,
    required this.color,
    required this.trailing,
  });

  final IconData icon;
  final String title;
  final String body;
  final Color color;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.h3.copyWith(fontSize: 12)),
                const SizedBox(height: 3),
                Text(body, style: AppText.bodySmall.copyWith(fontSize: 10.5, height: 1.45)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _ViewerNotice extends StatelessWidget {
  const _ViewerNotice();

  @override
  Widget build(BuildContext context) {
    return Glass(
      accent: AppColors.cyan,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.visibility_rounded, size: 16, color: AppColors.cyan),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'You are watching this colony as a resident. Every reading, flight log and alarm is yours to see; steering the drone stays with the society admin.',
              style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5, color: AppColors.textSoft),
            ),
          ),
        ],
      ),
    );
  }
}
