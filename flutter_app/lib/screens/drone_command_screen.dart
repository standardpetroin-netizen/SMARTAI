import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class DroneCommandScreen extends StatefulWidget {
  const DroneCommandScreen({super.key});

  @override
  State<DroneCommandScreen> createState() => _DroneCommandScreenState();
}

class _DroneCommandScreenState extends State<DroneCommandScreen> {
  late Future<List<dynamic>> _data;
  bool _dispatching = false;
  bool _deterring = false;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([
      Api.droneTelemetry(),
      Api.dronePatrols(),
      Api.droneLogs(),
      Api.droneConnection(),
    ]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _dispatch() async {
    setState(() => _dispatching = true);
    try {
      await Api.dispatchDrone();
      if (!mounted) return;
      toast(context, 'Rapid dispatch launched · ETA under 5 minutes');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Dispatch failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _dispatching = false);
    }
  }

  Future<void> _deter() async {
    setState(() => _deterring = true);
    try {
      await Api.droneDeterrent();
      if (!mounted) return;
      toast(context, 'Strobe + 110dB siren armed on the airframe');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Deterrent failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _deterring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      kicker: 'Autonomous air sentinel',
      title: 'Drone command\n& aerial patrol.',
      subtitle: 'FLIR thermal detection, breach dispatch inside five minutes, strobe deterrence and geo-stamped flight logs.',
      onBack: () => Navigator.of(context).pop(),
      accent: AppColors.violet,
      actions: [
        IconButton(
          tooltip: 'Refresh telemetry',
          onPressed: _reload,
          icon: const Icon(Icons.refresh_rounded, size: 19, color: AppColors.muted),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
        children: [
          AsyncView<List<dynamic>>(
            future: _data,
            loadingLabel: 'Linking to airframe',
            onRetry: _reload,
            builder: (data) {
              final telemetry = data[0] as Map<String, dynamic>;
              final patrols = data[1] as List<Map<String, dynamic>>;
              final logs = data[2] as List<Map<String, dynamic>>;
              final connection = data[3] as Map<String, dynamic>;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TelemetryCard(telemetry: telemetry),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Rapid dispatch',
                          icon: Icons.rocket_launch_rounded,
                          busy: _dispatching,
                          colors: AppColors.violetGrad,
                          onPressed: _dispatch,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppButton(
                          label: 'Strobe + siren',
                          icon: Icons.flashlight_on_rounded,
                          busy: _deterring,
                          ghost: true,
                          onPressed: _deter,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('SCHEDULED PATROLS', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (patrols.isEmpty) const EmptyNote('No patrol routes configured.'),
                  for (final p in patrols) ...[
                    Panel(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(text(p['patrol_name']), style: AppText.h3.copyWith(fontSize: 12.5))),
                              Pill(text(p['status'], 'Active'), color: signalFor(text(p['status']))),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${text(p['patrol_time'])} · ${text(p['frequency'])} · ${text(p['altitude_m'], '45')}m AGL',
                            style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted),
                          ),
                          const SizedBox(height: 6),
                          Text(text(p['flight_path']), style: AppText.bodySmall.copyWith(fontSize: 11)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.sensors_rounded, size: 12, color: AppColors.violet),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(text(p['sensor_payload']), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Text('FLIGHT AUDIT LOG', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (logs.isEmpty) const EmptyNote('No missions flown yet.'),
                  for (final log in logs.take(8)) ...[
                    Panel(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  text(log['mission_id']),
                                  style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.violet),
                                ),
                              ),
                              Pill(text(log['mission_type'], 'Patrol').replaceAll('_', ' '), color: AppColors.violet),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '${text(log['perimeter_zone'])} · ${text(log['start_time'])}',
                            style: AppText.bodySmall.copyWith(fontSize: 11),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${text(log['duration_seconds'], '0')}s flight · ${text(log['drone_callsign'])} · ${text(log['verification_status'], 'LOGGED').replaceAll('_', ' ')}',
                            style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Panel(
                    accent: AppColors.violet,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AIRFRAME BINDING', style: AppText.kicker.copyWith(color: AppColors.violet)),
                        const SizedBox(height: 8),
                        KeyValueRow(label: 'Manufacturer', value: text(connection['manufacturer'], 'Not paired')),
                        KeyValueRow(label: 'Model', value: text(connection['modelName'], '—')),
                        KeyValueRow(label: 'Serial', value: text(connection['serialNumber'], '—'), mono: true),
                        KeyValueRow(label: 'Protocol', value: text(connection['connectionProtocol'], '—'), mono: true),
                        KeyValueRow(label: 'Stream', value: text(connection['rtspVideoStreamUrl'], '—'), mono: true),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TelemetryCard extends StatelessWidget {
  const _TelemetryCard({required this.telemetry});
  final Map<String, dynamic> telemetry;

  @override
  Widget build(BuildContext context) {
    final status = text(telemetry['status'], 'DOCKED');
    final battery = number(telemetry['batteryPct'], 0).toDouble();
    final strobe = telemetry['strobeDeterrentActive'] == true;
    final siren = telemetry['acousticSirenActive'] == true;
    final sensors = (telemetry['activeSensors'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];

    return Panel(
      accent: AppColors.violet,
      glow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: AppColors.violetGrad),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.flight_rounded, color: AppColors.ink, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text(telemetry['callsign'], 'SKY-SENTINEL-01'), style: AppText.h3.copyWith(fontSize: 15)),
                    Text(text(telemetry['model'], 'Autonomous quadcopter'), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
              Pill(status.replaceAll('_', ' '), color: signalFor(status)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _Mini(label: 'Battery', value: '${battery.round()}%', accent: battery < 30 ? AppColors.red : AppColors.emerald)),
              Expanded(child: _Mini(label: 'Altitude', value: '${number(telemetry['altitudeMeters']).toStringAsFixed(0)}m', accent: AppColors.cyan)),
              Expanded(child: _Mini(label: 'Speed', value: '${number(telemetry['speedKmh']).toStringAsFixed(1)}', accent: AppColors.amber)),
              Expanded(
                child: _Mini(
                  label: 'Deterrent',
                  value: strobe || siren ? 'ARMED' : 'SAFE',
                  accent: strobe || siren ? AppColors.red : AppColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Meter(value: battery / 100, colors: battery < 30 ? AppColors.dangerGrad : AppColors.violetGrad),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.place_rounded, size: 13, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${text(telemetry['currentZone'], 'Docked')} · ${text(telemetry['latitude'])}°N ${text(telemetry['longitude'])}°E',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                ),
              ),
            ],
          ),
          if (sensors.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in sensors) Pill(s, color: AppColors.violet),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.value, required this.accent});
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1, color: AppColors.faint)),
        const SizedBox(height: 3),
        Text(value, style: AppText.h3.copyWith(fontSize: 15, color: accent)),
      ],
    );
  }
}
