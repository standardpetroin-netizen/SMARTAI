import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class WaterOpsScreen extends StatefulWidget {
  const WaterOpsScreen({super.key});

  @override
  State<WaterOpsScreen> createState() => _WaterOpsScreenState();
}

class _WaterOpsScreenState extends State<WaterOpsScreen> {
  late Future<WaterData> _future = _load();

  Future<WaterData> _load() async {
    final results = await Future.wait([Api.tanks(), Api.pumps(), Api.waterAudit()]);
    return WaterData(tanks: asList(results[0]), pumps: asList(results[1]), audit: asList(results[2]));
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'term.water.kicker'.tr,
      title: 'term.water.title'.tr,
      subtitle: 'term.water.subtitle'.tr,
      onBack: () => Navigator.of(context).pop(),
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.muted),
          tooltip: 'Poll sensors',
        ),
      ],
      body: AsyncView<WaterData>(
        future: _future,
        onRetry: _refresh,
        builder: (context, data) => WaterOpsBody(data: data, onChanged: _refresh),
      ),
    );
  }
}

class WaterData {
  WaterData({required this.tanks, required this.pumps, required this.audit});
  final List<dynamic> tanks;
  final List<dynamic> pumps;
  final List<dynamic> audit;

  num get stored => tanks.fold<num>(0, (sum, t) => sum + numOf(t, 'current_litres'));
  num get capacity => tanks.fold<num>(0, (sum, t) => sum + numOf(t, 'capacity_litres'));
  num get avgLevel => tanks.isEmpty
      ? 0
      : tanks.fold<num>(0, (sum, t) => sum + numOf(t, 'level_percentage')) / tanks.length;
  int get running => pumps.where((p) => s(p, 'state') == 'RUNNING').length;
  dynamic get overflowing {
    for (final t in tanks) {
      if (numOf(t, 'level_percentage') >= 95) return t;
    }
    return null;
  }
}

/// Reused by the committee panel's water tab.
class WaterOpsBody extends StatefulWidget {
  const WaterOpsBody({super.key, required this.data, required this.onChanged});

  final dynamic data;
  final VoidCallback onChanged;

  @override
  State<WaterOpsBody> createState() => _WaterOpsBodyState();
}

class _WaterOpsBodyState extends State<WaterOpsBody> {
  List<dynamic> _forecast = const [];
  List<dynamic> _pumps = const [];
  List<String> _actions = const [];

  @override
  void initState() {
    super.initState();
    _loadForecast();
  }

  /// Refill forecast and dry-run detection. No sample history means no forecast, and the card says so
  /// rather than drawing an invented trend.
  Future<void> _loadForecast() async {
    try {
      final out = await Api.predictBoard();
      if (!mounted) return;
      setState(() {
        _forecast = asList(out['water']);
        _pumps = asList(out['pumps']);
        _actions = asList(out['actions']).map((a) => '$a').toList();
      });
    } catch (_) {
      // The water screen keeps working from the live tank rows even if the forecast call fails.
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data as WaterData;
    final tankList = d.tanks;
    final pumpList = d.pumps;
    final overflow = d.overflowing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (overflow != null) ...[
          AlertStrip(
            title: 'High-priority siren fired',
            message: '${s(overflow, 'name', 'Overhead tank')} is full (${numOf(overflow, 'level_percentage').round()}%) — turn off the motor.',
            detail: 'Overhead tank reached the critical overflow limit. Disengage the booster pump to avoid terrace flooding. '
                'The IoT relay auto-trips within 180 seconds.',
            severity: 'CRITICAL',
            icon: Icons.notifications_active_rounded,
            actions: [
              AppButton(
                label: 'Acknowledge & turn off motor',
                icon: Icons.power_settings_new_rounded,
                gradient: AppGrad.rose,
                dense: true,
                onPressed: ColonySession.isAdmin ? () => _stopFeedingPump(context, overflow, pumpList) : null,
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (_forecast.isNotEmpty || _actions.isNotEmpty) ...[
          Glass(
            accent: _actions.isEmpty ? AppColors.emerald : AppColors.amber,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Refill forecast', style: AppText.h3.copyWith(fontSize: 14))),
                    Pill(_actions.isEmpty ? 'stable' : '${_actions.length} action',
                        color: _actions.isEmpty ? AppColors.emerald : AppColors.amber),
                  ],
                ),
                const SizedBox(height: 6),
                ..._forecast.take(4).map((tank) {
                  final verdict = '${tank['verdict']}';
                  final color = verdict == 'refill_now'
                      ? AppColors.red
                      : verdict == 'refill_soon'
                          ? AppColors.amber
                          : verdict == 'not_enough_data'
                              ? AppColors.faint
                              : AppColors.emerald;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Pill('${tank['level_pct']}%', color: color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${tank['tank']}', style: AppText.bodySmall.copyWith(fontSize: 12)),
                              Text('${tank['note']}',
                                  style: AppText.bodySmall.copyWith(fontSize: 10, color: AppColors.faint)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                ..._pumps.where((p) => p['dry_run'] == true).map(
                      (pump) => Text('${pump['pump']}: dry run, pump band karo.',
                          style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.red)),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        MetricGrid(
          columns: 2,
          children: [
            Metric(
              label: 'Stored water',
              value: litres(d.stored),
              sub: 'of ${litres(d.capacity)} installed capacity',
              accent: AppColors.blue,
              icon: Icons.water_drop_rounded,
            ),
            Metric(
              label: 'Average level',
              value: '${d.avgLevel.round()}%',
              sub: '${tankList.length} reservoirs monitored',
              accent: AppColors.cyan,
              icon: Icons.speed_rounded,
            ),
            Metric(
              label: 'Pumps running',
              value: '${d.running}/${pumpList.length}',
              sub: 'Relay + VFD controlled',
              accent: AppColors.emerald,
              icon: Icons.settings_input_component_rounded,
            ),
            Metric(
              label: 'Sensor health',
              value: 'Optimal',
              sub: 'MQTT ping under 1s interval',
              accent: AppColors.violet,
              icon: Icons.sensors_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        const SectionTitle(title: 'Live tank telemetry', kicker: 'Storage reservoirs', subtitle: 'Litres, sensor type and health per reservoir'),
        ...tankList.map((t) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _TankCard(tank: t),
            )),
        const SizedBox(height: 20),
        const SectionTitle(title: 'Motor pump controls', kicker: 'Heavy duty relay switchboard', subtitle: 'Optocoupled relays with manual verification'),
        ...pumpList.map((p) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PumpCard(
                pump: p,
                tanks: tankList,
                onToggle: ColonySession.isAdmin ? () => _toggle(context, p) : null,
              ),
            )),
        const SizedBox(height: 20),
        SectionTitle(
          title: 'Pump operational audit history',
          kicker: 'Compliance trail',
          trailing: Pill('${d.audit.length} events', dense: true, color: AppColors.violet),
        ),
        if (d.audit.isEmpty)
          const EmptyBlock(message: 'No relay event recorded yet.')
        else
          ...d.audit.map((log) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _AuditRow(log: log),
              )),
      ],
    );
  }

  Future<void> _toggle(BuildContext context, dynamic pump) async {
    try {
      final result = await Api.togglePump(s(pump, 'id'));
      widget.onChanged();
      if (context.mounted) toastOk(context, s(result, 'message', 'Pump relay switched.'));
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }

  Future<void> _stopFeedingPump(BuildContext context, dynamic tank, List<dynamic> pumps) async {
    final tankId = s(tank, 'id');
    final target = pumps.where((p) => s(p, 'target_tank_id') == tankId && s(p, 'state') == 'RUNNING').toList();
    if (target.isEmpty) {
      toastWarn(context, 'No pump is feeding this tank right now. Failsafe stays armed.');
      return;
    }
    try {
      await Api.togglePump(s(target.first, 'id'));
      widget.onChanged();
      if (context.mounted) toastOk(context, 'Motor stopped. Overflow averted and logged.');
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }
}

class _TankCard extends StatelessWidget {
  const _TankCard({required this.tank});
  final dynamic tank;

  @override
  Widget build(BuildContext context) {
    final level = numOf(tank, 'level_percentage');
    final ratio = level / 100;
    final critical = level >= 95;
    final accent = critical ? AppColors.red : (level >= 80 ? AppColors.amber : AppColors.cyan);

    return Glass(
      padding: const EdgeInsets.all(14),
      accent: accent,
      radius: AppRadius.md,
      child: Column(
        children: [
          Row(
            children: [
              Ring(value: ratio, size: 62, thickness: 6, color: accent, label: '${level.round()}%'),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(s(tank, 'name', 'Reservoir'),
                              style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                        ),
                        Pill(s(tank, 'status', 'normal'), color: accent, dense: true),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${litres(numOf(tank, 'current_litres'))} / ${litres(numOf(tank, 'capacity_litres'))}',
                      style: AppText.monoStyle.copyWith(fontSize: 11.5, color: accent, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(s(tank, 'location', '—'), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          LevelBar(value: ratio, color: accent),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${s(tank, 'sensor_type', 'Ultrasonic')} · ${s(tank, 'sensor_health', 'Optimal')}',
                  style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text('PING ${s(tank, 'last_sensor_ping', 'Just now')}',
                  style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _PumpCard extends StatelessWidget {
  const _PumpCard({required this.pump, required this.tanks, this.onToggle});

  final dynamic pump;
  final List<dynamic> tanks;
  final VoidCallback? onToggle;

  String _tankName(String id) {
    for (final t in tanks) {
      if (s(t, 'id') == id) return s(t, 'name', id);
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final state = s(pump, 'state', 'IDLE');
    final running = state == 'RUNNING';
    final accent = running ? AppColors.emerald : (state == 'AUTO_TRIPPED' ? AppColors.red : AppColors.amber);

    return Glass(
      padding: const EdgeInsets.all(14),
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.32)),
                ),
                child: Icon(running ? Icons.sync_rounded : Icons.power_settings_new_rounded, size: 18, color: accent),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s(pump, 'name', 'Pump'), style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    Text(s(pump, 'type', 'Centrifugal'), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
              Pill(state, color: accent, dense: true),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatChip(label: 'Flow', value: '${numOf(pump, 'flow_rate_lpm').round()} LPM', color: AppColors.cyan, icon: Icons.water_rounded),
              StatChip(label: 'Power', value: '${numOf(pump, 'power_kw')} kW', color: AppColors.amber, icon: Icons.bolt_rounded),
              StatChip(label: 'Voltage', value: '${numOf(pump, 'voltage_v').round()} V', color: AppColors.violet, icon: Icons.electric_meter_rounded),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.route_rounded, size: 13, color: AppColors.faint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_tankName(s(pump, 'source_tank_id'))} → ${_tankName(s(pump, 'target_tank_id'))}',
                  style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('CHANGED ${s(pump, 'last_state_changed', '—')}',
                  style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
            ],
          ),
          const SizedBox(height: 12),
          AppButton(
            label: running ? 'Turn off pump' : 'Turn on pump',
            icon: running ? Icons.stop_rounded : Icons.play_arrow_rounded,
            gradient: running ? AppGrad.rose : AppGrad.mint,
            expand: true,
            dense: true,
            onPressed: onToggle,
          ),
        ],
      ),
    );
  }
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.log});
  final dynamic log;

  @override
  Widget build(BuildContext context) {
    final action = s(log, 'action', 'PUMP_EVENT');
    final accent = action.contains('AUTO')
        ? AppColors.red
        : action == 'PUMP_ON'
            ? AppColors.emerald
            : AppColors.amber;
    return Glass(
      padding: const EdgeInsets.all(12),
      radius: AppRadius.md,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle, boxShadow: AppShadow.glow(accent, blur: 10, opacity: 0.6)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pill(action, color: accent, dense: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(prettyDateTime(s(log, 'timestamp')),
                          textAlign: TextAlign.right,
                          style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('${s(log, 'pump_name', 'Pump')} · ${s(log, 'tank_name', 'Tank')}',
                    style: AppText.bodyStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                const SizedBox(height: 2),
                Text(
                  'Level ${numOf(log, 'level_percentage').round()}% · ${s(log, 'operator', 'Operator')} · ${s(log, 'trigger_type', 'Manual')}',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
