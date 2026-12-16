import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class WaterOpsScreen extends StatefulWidget {
  const WaterOpsScreen({super.key});

  @override
  State<WaterOpsScreen> createState() => _WaterOpsScreenState();
}

class _WaterOpsScreenState extends State<WaterOpsScreen> {
  late Future<List<dynamic>> _data;
  String? _toggling;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([Api.waterTanks(), Api.waterPumps()]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _toggle(Map<String, dynamic> pump) async {
    final id = text(pump['id']);
    setState(() => _toggling = id);
    try {
      await Api.togglePump(id);
      if (!mounted) return;
      toast(context, '${text(pump['name'])} relay switched');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Relay switch failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _toggling = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      kicker: 'IoT water operations',
      title: 'Reservoirs,\npumps & failsafes.',
      subtitle: 'Ultrasonic level sensing on every sump and overhead tank, with manual relay control and an operator audit trail.',
      onBack: () => Navigator.of(context).pop(),
      accent: const Color(0xFF22D3EE),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _reload,
          icon: const Icon(Icons.refresh_rounded, size: 19, color: AppColors.muted),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
        children: [
          AsyncView<List<dynamic>>(
            future: _data,
            loadingLabel: 'Reading ultrasonic sensors',
            onRetry: _reload,
            builder: (data) {
              final tanks = data[0] as List<Map<String, dynamic>>;
              final pumps = data[1] as List<Map<String, dynamic>>;

              final totalLitres = tanks.fold<num>(0, (s, t) => s + number(t['current_litres']));
              final totalCapacity = tanks.fold<num>(0, (s, t) => s + number(t['capacity_litres']));
              final avg = totalCapacity == 0 ? 0 : (totalLitres / totalCapacity) * 100;
              final running = pumps.where((p) => text(p['state']).toUpperCase() == 'RUNNING').length;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Stored water',
                          value: '${(totalLitres / 1000).toStringAsFixed(1)}k',
                          unit: 'L',
                          accent: avg < 35 ? AppColors.red : AppColors.emerald,
                          icon: Icons.water_drop_rounded,
                          caption: '${avg.toStringAsFixed(0)}% of ${(totalCapacity / 1000).toStringAsFixed(0)}k L',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Pumps running',
                          value: '$running/${pumps.length}',
                          accent: running > 0 ? AppColors.cyan : AppColors.muted,
                          icon: Icons.settings_input_component_rounded,
                          caption: 'Relay + VFD controlled',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('TANK LEVELS', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (tanks.isEmpty) const EmptyNote('No tanks provisioned.'),
                  for (final tank in tanks) ...[
                    _TankCard(tank: tank),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 8),
                  Text('PUMP RELAY CONTROL', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  for (final pump in pumps) ...[
                    Panel(
                      padding: const EdgeInsets.all(13),
                      accent: text(pump['state']).toUpperCase() == 'RUNNING' ? AppColors.emerald : null,
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: (text(pump['state']).toUpperCase() == 'RUNNING' ? AppColors.emerald : AppColors.faint)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.settings_input_component_rounded,
                              size: 17,
                              color: text(pump['state']).toUpperCase() == 'RUNNING' ? AppColors.emerald : AppColors.muted,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(text(pump['name']), style: AppText.h3.copyWith(fontSize: 12.5)),
                                const SizedBox(height: 3),
                                Text(
                                  '${text(pump['flow_rate_lpm'], '0')} L/min · ${text(pump['power_kw'], '0')} kW · ${text(pump['voltage_v'], '415')}V',
                                  style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${text(pump['source_tank_id'])} → ${text(pump['target_tank_id'])} · ${text(pump['last_state_changed'], 'just now')}',
                                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppButton(
                            label: text(pump['state']).toUpperCase() == 'RUNNING' ? 'Stop' : 'Start',
                            dense: true,
                            busy: _toggling == text(pump['id']),
                            ghost: text(pump['state']).toUpperCase() == 'RUNNING',
                            colors: AppColors.mintGrad,
                            onPressed: () => _toggle(pump),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Panel(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Icon(Icons.shield_moon_rounded, size: 16, color: AppColors.emerald),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Overflow failsafe armed: pumps trip automatically after a 3 minute dry run or 100% tank level. Every switch is audit logged.',
                            style: AppText.bodySmall.copyWith(fontSize: 11),
                          ),
                        ),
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

class _TankCard extends StatelessWidget {
  const _TankCard({required this.tank});
  final Map<String, dynamic> tank;

  @override
  Widget build(BuildContext context) {
    final pct = number(tank['level_percentage']).toDouble();
    final accent = pct < 35 ? AppColors.red : (pct < 60 ? AppColors.amber : AppColors.emerald);

    return Panel(
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text(tank['name']), style: AppText.h3.copyWith(fontSize: 13.5)),
                    const SizedBox(height: 3),
                    Text(text(tank['location']), style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Text('${pct.toStringAsFixed(0)}%', style: AppText.metric.copyWith(fontSize: 22, color: accent)),
            ],
          ),
          const SizedBox(height: 10),
          Meter(value: pct / 100, colors: pct < 35 ? AppColors.dangerGrad : AppColors.mintGrad),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '${number(tank['current_litres']).toStringAsFixed(0)} / ${number(tank['capacity_litres']).toStringAsFixed(0)} L',
                style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted),
              ),
              const Spacer(),
              Pill('${text(tank['sensor_health'], 'Optimal')} sensor', color: signalFor(text(tank['sensor_health']))),
            ],
          ),
        ],
      ),
    );
  }
}
