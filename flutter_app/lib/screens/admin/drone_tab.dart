import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../../widgets/live_feed.dart';
import '../society_admin_screen.dart';

/// Colony admin: full drone configuration plus live aerial feed.
class DroneAdminTab extends StatefulWidget {
  const DroneAdminTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  State<DroneAdminTab> createState() => _DroneAdminTabState();
}

class _DroneAdminTabState extends State<DroneAdminTab> {
  late Future<Map<String, dynamic>> _config = Api.droneConfig();
  bool _saving = false;

  final _callsign = TextEditingController();
  final _model = TextEditingController();
  final _manufacturer = TextEditingController();
  final _serial = TextEditingController();
  final _protocol = TextEditingController();
  final _stream = TextEditingController();
  final _homeLabel = TextEditingController();
  final _geofence = TextEditingController();
  final _maxAlt = TextEditingController();
  final _rthAlt = TextEditingController();
  final _lowBattery = TextEditingController();

  bool _thermal = true;
  bool _obstacle = true;
  bool _autoDispatch = true;
  bool _filled = false;

  @override
  void dispose() {
    for (final c in [_callsign, _model, _manufacturer, _serial, _protocol, _stream, _homeLabel, _geofence, _maxAlt, _rthAlt, _lowBattery]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Map<String, dynamic> cfg) {
    if (_filled) return;
    _filled = true;
    _callsign.text = s(cfg, 'callsign');
    _model.text = s(cfg, 'model');
    _manufacturer.text = s(cfg, 'manufacturer');
    _serial.text = s(cfg, 'serial_number');
    _protocol.text = s(cfg, 'protocol');
    _stream.text = s(cfg, 'stream_url');
    _homeLabel.text = s(cfg, 'home_label');
    _geofence.text = '${numOf(cfg, 'geofence_radius_meters').round()}';
    _maxAlt.text = '${numOf(cfg, 'max_altitude_meters').round()}';
    _rthAlt.text = '${numOf(cfg, 'rth_altitude_meters').round()}';
    _lowBattery.text = '${numOf(cfg, 'low_battery_pct').round()}';
    _thermal = '${cfg['thermal_enabled'] ?? 1}' == '1';
    _obstacle = '${cfg['obstacle_avoidance'] ?? 1}' == '1';
    _autoDispatch = '${cfg['auto_dispatch'] ?? 1}' == '1';
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Api.saveDroneConfig({
        'callsign': _callsign.text.trim(),
        'model': _model.text.trim(),
        'manufacturer': _manufacturer.text.trim(),
        'serial_number': _serial.text.trim(),
        'protocol': _protocol.text.trim(),
        'stream_url': _stream.text.trim(),
        'stream_type': _stream.text.trim().contains('.m3u8') ? 'HLS' : 'MP4',
        'home_label': _homeLabel.text.trim(),
        'geofence_radius_meters': num.tryParse(_geofence.text.trim()) ?? 600,
        'max_altitude_meters': num.tryParse(_maxAlt.text.trim()) ?? 120,
        'rth_altitude_meters': num.tryParse(_rthAlt.text.trim()) ?? 60,
        'low_battery_pct': num.tryParse(_lowBattery.text.trim()) ?? 25,
        'thermal_enabled': _thermal,
        'obstacle_avoidance': _obstacle,
        'auto_dispatch': _autoDispatch,
      });
      if (mounted) {
        toastOk(context, 'Drone configuration saved for this colony');
        setState(() => _config = Api.droneConfig());
        widget.onChanged();
      }
    } on ApiException catch (err) {
      if (mounted) toastErr(context, err.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final telemetry = widget.data.drone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetricGrid(
          columns: 2,
          children: [
            Metric(label: 'CALLSIGN', value: s(telemetry, 'callsign', '—'), sub: s(telemetry, 'model', 'Drone'), accent: AppColors.violet, icon: Icons.flight_rounded),
            Metric(label: 'BATTERY', value: '${numOf(telemetry, 'batteryPct').round()}%', sub: 'Endurance', accent: AppColors.emerald, icon: Icons.battery_5_bar_rounded),
            Metric(label: 'STATUS', value: s(telemetry, 'status', 'DOCKED').replaceAll('_', ' '), sub: s(telemetry, 'currentZone', 'Dock'), accent: AppColors.cyan, icon: Icons.sensors_rounded),
            Metric(label: 'PATROLS', value: '${widget.data.dronePatrols.where((p) => s(p, 'status') == 'Active').length} active', sub: '${widget.data.droneLogs.length} flight logs', accent: AppColors.amber, icon: Icons.event_note_rounded),
          ],
        ),
        const SizedBox(height: 16),
        AsyncView<Map<String, dynamic>>(
          future: _config,
          onRetry: () => setState(() => _config = Api.droneConfig()),
          builder: (context, cfg) {
            _fill(cfg);
            final zones = _decode(cfg['patrol_zones']);
            final routes = _decode(cfg['patrol_routes']);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(kicker: 'AERIAL FEED', title: 'Drone live downlink', subtitle: 'This is the exact feed the gate and master console see.'),
                const SizedBox(height: 10),
                LiveFeed(
                  label: '${s(cfg, 'callsign', 'DRONE')} · aerial',
                  url: s(cfg, 'stream_url'),
                  zone: s(cfg, 'home_label'),
                  online: s(telemetry, 'status') != 'OFFLINE',
                  overlayNote: 'FLIR + 4K',
                ),
                const SizedBox(height: 18),
                SectionTitle(kicker: 'CONFIGURATION', title: 'Drone & flight envelope', subtitle: 'Everything the drone does in this colony is driven from here.'),
                const SizedBox(height: 10),
                Glass(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppField(label: 'Callsign', controller: _callsign, hint: 'NYC-SKY-01'),
                      const SizedBox(height: 12),
                      AppField(label: 'Model', controller: _model, hint: 'AeroGuard 4K-FLIR'),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: AppField(label: 'Manufacturer', controller: _manufacturer, hint: 'AeroGuard Robotics')),
                          const SizedBox(width: 10),
                          Expanded(child: AppField(label: 'Serial', controller: _serial, hint: 'AG4K-00001')),
                        ],
                      ),
                      const SizedBox(height: 12),
                      AppField(label: 'Protocol', controller: _protocol, hint: 'MAVLink 2 / RTSP'),
                      const SizedBox(height: 12),
                      AppField(label: 'Video stream URL', controller: _stream, hint: 'https://…/aerial.m3u8 or .mp4'),
                      const SizedBox(height: 12),
                      AppField(label: 'Dock / home point', controller: _homeLabel, hint: 'Clubhouse helipad dock'),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: AppField(label: 'Geofence (m)', controller: _geofence, keyboard: TextInputType.number)),
                          const SizedBox(width: 10),
                          Expanded(child: AppField(label: 'Max alt (m)', controller: _maxAlt, keyboard: TextInputType.number)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: AppField(label: 'RTH alt (m)', controller: _rthAlt, keyboard: TextInputType.number)),
                          const SizedBox(width: 10),
                          Expanded(child: AppField(label: 'Low battery %', controller: _lowBattery, keyboard: TextInputType.number)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _ToggleRow(label: 'Thermal FLIR payload', value: _thermal, onChanged: (v) => setState(() => _thermal = v)),
                      _ToggleRow(label: 'Obstacle avoidance', value: _obstacle, onChanged: (v) => setState(() => _obstacle = v)),
                      _ToggleRow(label: 'Auto dispatch on breach', value: _autoDispatch, onChanged: (v) => setState(() => _autoDispatch = v)),
                      const SizedBox(height: 14),
                      AppButton(label: 'Save drone configuration', icon: Icons.save_rounded, busy: _saving, onPressed: _saving ? null : _save),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SectionTitle(kicker: 'AIRSPACE', title: 'Patrol zones', subtitle: '${zones.length} zones mapped for this colony'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final zone in zones)
                      Pill(
                        '${zone['name'] ?? 'Zone'}${zone['kind'] == 'restricted' ? ' · restricted' : ''}',
                        color: zone['kind'] == 'restricted' ? AppColors.red : AppColors.cyan,
                        dense: true,
                      ),
                    if (zones.isEmpty) Pill('No zones yet', color: AppColors.muted, dense: true),
                  ],
                ),
                const SizedBox(height: 18),
                SectionTitle(kicker: 'ROUTES', title: 'Saved flight routes', subtitle: '${routes.length} routes ready to fly'),
                const SizedBox(height: 10),
                for (final route in routes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Glass(
                      padding: const EdgeInsets.all(12),
                      radius: AppRadius.md,
                      child: Row(
                        children: [
                          const Icon(Icons.route_rounded, size: 15, color: AppColors.violet),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${route['name'] ?? 'Route'}', style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.text, fontWeight: FontWeight.w600)),
                                Text(
                                  '${(route['waypoints'] as List?)?.join(' → ') ?? ''} · ${route['altitude'] ?? 45} m',
                                  style: AppText.bodySmall.copyWith(fontSize: 10, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                ActionCard(
                  icon: Icons.flight_takeoff_rounded,
                  title: 'Open drone command terminal',
                  subtitle: 'Rapid dispatch, deterrent payload, patrol planner and flight review',
                  accent: AppColors.violet,
                  onTap: () => Navigator.of(context).pushNamed('/drone'),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _decode(dynamic raw) {
    if (raw == null) return const [];
    try {
      final value = raw is String ? jsonDecode(raw) : raw;
      if (value is List) return value.map(asMap).toList();
    } catch (_) {}
    return const [];
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({required this.label, required this.value, required this.onChanged});

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.textSoft))),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: AppColors.cyan,
          inactiveThumbColor: AppColors.faint,
          inactiveTrackColor: AppColors.surfaceHi,
        ),
      ],
    );
  }
}
