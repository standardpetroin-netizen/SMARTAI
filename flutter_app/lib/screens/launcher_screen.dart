import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';
import 'main_helpers.dart';

class SocietyModule {
  const SocietyModule({
    required this.id,
    required this.title,
    required this.kicker,
    required this.blurb,
    required this.icon,
    required this.accent,
    required this.gradient,
  });

  final String id;
  final String title;
  final String kicker;
  final String blurb;
  final IconData icon;
  final Color accent;
  final List<Color> gradient;
}

const modules = <SocietyModule>[
  SocietyModule(
    id: 'resident',
    title: 'mod.resident',
    kicker: 'Owner & tenant portal',
    blurb: 'mod.resident.blurb',
    icon: Icons.apartment_rounded,
    accent: AppColors.cyan,
    gradient: AppGrad.cyan,
  ),
  SocietyModule(
    id: 'gate',
    title: 'mod.gate',
    kicker: 'Guard terminal · Gate 02',
    blurb: 'mod.gate.blurb',
    icon: Icons.shield_rounded,
    accent: AppColors.emerald,
    gradient: AppGrad.mint,
  ),
  SocietyModule(
    id: 'drone',
    title: 'mod.drone',
    kicker: 'ATR sentinel',
    blurb: 'mod.drone.blurb',
    icon: Icons.flight_rounded,
    accent: AppColors.violet,
    gradient: AppGrad.violet,
  ),
  SocietyModule(
    id: 'water',
    title: 'mod.water',
    kicker: 'Sump · overhead · relays',
    blurb: 'mod.water.blurb',
    icon: Icons.water_drop_rounded,
    accent: AppColors.blue,
    gradient: AppGrad.cyan,
  ),
  SocietyModule(
    id: 'cctv',
    title: 'mod.cctv',
    kicker: 'COLONY EYES',
    blurb: 'mod.cctv.blurb',
    icon: Icons.videocam_rounded,
    accent: AppColors.violet,
    gradient: AppGrad.violet,
  ),
  SocietyModule(
    id: 'devices',
    title: 'mod.devices',
    kicker: 'IoT · biometric · CCTV · drone',
    blurb: 'mod.devices.blurb',
    icon: Icons.sensors_rounded,
    accent: AppColors.emerald,
    gradient: AppGrad.mint,
  ),
  SocietyModule(
    id: 'committee',
    title: 'mod.committee',
    kicker: 'RWA committee panel',
    blurb: 'mod.committee.blurb',
    icon: Icons.groups_rounded,
    accent: AppColors.amber,
    gradient: AppGrad.sun,
  ),
  SocietyModule(
    id: 'master',
    title: 'mod.master',
    kicker: 'Site admin · cluster',
    blurb: 'mod.master.blurb',
    icon: Icons.terminal_rounded,
    accent: AppColors.red,
    gradient: AppGrad.rose,
  ),
];

class LauncherScreen extends StatefulWidget {
  const LauncherScreen({super.key});

  @override
  State<LauncherScreen> createState() => _LauncherScreenState();
}

class _LauncherScreenState extends State<LauncherScreen> {
  late Future<_LauncherData> _boot = _load();
  Timer? _live;

  @override
  void initState() {
    super.initState();
    // Live ledger pulse: the launcher numbers refresh on their own.
    _live = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _boot = _load());
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  Future<_LauncherData> _load() async {
    // OWNER 17 Dec: the launcher used to ask for the treasury, the drone and the tanks no
    // matter who was holding the phone. The server now refuses those for a guard and a
    // resident, so asking would only paint errors - each role loads its own pulse.
    if (ColonySession.isAdmin) {
      final results = await Future.wait([
        Api.stats(),
        Api.society(),
        Api.droneTelemetry(),
        Api.tanks(),
        Api.alerts(),
      ]);
      return _LauncherData(
        stats: asMap(results[0]),
        society: asMap(results[1]),
        drone: asMap(results[2]),
        tanks: asList(results[3]),
        alerts: asList(results[4]),
      );
    }
    final results = await Future.wait([
      Api.society(),
      Api.alerts(),
    ]);
    return _LauncherData(
      stats: const <String, dynamic>{},
      society: asMap(results[0]),
      drone: const <String, dynamic>{},
      tanks: const <dynamic>[],
      alerts: asList(results[1]),
    );
  }

  void _open(SocietyModule module) {
    // A deep link or an old bookmark must not walk past the role either.
    if (!ColonySession.canOpen(module.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('home.role_blocked'.tr)),
      );
      return;
    }
    Navigator.of(context).pushNamed('/${module.id}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: AppBackdrop(
        child: SafeArea(
          child: RefreshIndicator(
            color: AppColors.cyan,
            backgroundColor: AppColors.surfaceHi,
            onRefresh: () async => setState(() => _boot = _load()),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
              children: [
                const _BrandBar(),
                const SizedBox(height: 26),
                Text('home.hero'.tr, style: AppText.h1),
                const SizedBox(height: 14),
                Text(
                  'home.intro'.tr,
                  style: AppText.bodyStyle.copyWith(height: 1.6, color: AppColors.muted),
                ),
                const SizedBox(height: 20),
                AsyncView<_LauncherData>(
                  future: _boot,
                  onRetry: () => setState(() => _boot = _load()),
                  loading: const LoadingBlock(height: 90),
                  builder: (context, data) => _LiveStrip(data: data),
                ),
                const SizedBox(height: 14),
                const _ColonyStrip(),
                const SizedBox(height: 26),
                Row(
                  children: [
                    Text('home.choose'.tr, style: AppText.kicker.copyWith(color: AppColors.faint)),
                    const SizedBox(width: 10),
                    const Expanded(child: Divider(color: AppColors.lineSoft, height: 1)),
                    const SizedBox(width: 10),
                    Text('07 LIVE', style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.cyan)),
                  ],
                ),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, constraints) {
                  final wide = constraints.maxWidth > 720;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: modules
                        .where((m) => ColonySession.canOpen(m.id))
                        .map((module) {
                      final width = wide ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
                      return SizedBox(width: width, child: _ModuleCard(module: module, onTap: () => _open(module)));
                    }).toList(),
                  );
                }),
                const SizedBox(height: 26),
                Glass(
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.hub_rounded, size: 16, color: AppColors.cyan),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Every terminal writes to the same society ledger on smartaisociety.com. '
                          'Guard, drone, water and committee actions are audit logged.',
                          style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'smartaisociety · Smart Living OS · v2.0',
                    style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint, letterSpacing: 1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LauncherData {
  _LauncherData({required this.stats, required this.society, required this.drone, required this.tanks, required this.alerts});
  final Map<String, dynamic> stats;
  final Map<String, dynamic> society;
  final Map<String, dynamic> drone;
  final List<dynamic> tanks;
  final List<dynamic> alerts;

  num get pending => numOf(asMap(stats['invoices']), 'pending_amount');
  num get collected => numOf(asMap(stats['invoices']), 'collected_amount');
  int get flats => numOf(stats, 'total_residents').toInt();
  int get openTickets => numOf(asMap(stats['complaints']), 'open_count').toInt();
  int get visitorsInside => numOf(stats, 'visitors_inside').toInt();
  num get waterAvg => numOf(stats, 'water_avg_percentage');
  int get activeAlerts => alerts.where((a) => s(a, 'status') == 'ACTIVE').length;
  num get battery => numOf(drone, 'batteryPct');
  String get droneStatus => s(drone, 'status', 'OFFLINE');
  String get societyName =>
      s(society, 'name', ColonySession.colony.value?.name ?? 'Society');
  String get emblem =>
      s(society, 'logo_emblem', ColonySession.colony.value?.emblem ?? 'SC');
}

class _BrandBar extends StatelessWidget {
  const _BrandBar();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ColonyLogo(
          emblem: ColonySession.colony.value?.emblem ?? 'SC',
          url: ColonySession.colony.value?.logoUrl ?? '',
          size: 42,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('smartaisociety', style: AppText.h3.copyWith(fontSize: 16, letterSpacing: -0.3)),
              Text('SMART LIVING OS', style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 2, color: AppColors.faint)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.emerald.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.emerald.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PulseDot(size: 6),
              const SizedBox(width: 6),
              Text('LIVE', style: AppText.monoStyle.copyWith(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.emerald)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'c.change_language'.tr,
          child: GestureDetector(
            onTap: () => L10n.openPicker(context),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.surfaceHi,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.line),
              ),
              child: const Icon(Icons.language_rounded, size: 17, color: AppColors.textSoft),
            ),
          ),
        ),
      ],
    );
  }
}

class _LiveStrip extends StatelessWidget {
  const _LiveStrip({required this.data});
  final _LauncherData data;

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.cyan.withValues(alpha: 0.3)),
                ),
                alignment: Alignment.center,
                child: Text(data.emblem, style: AppText.monoStyle.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.cyan)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(data.societyName, style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    Text('LIVE LEDGER · SYNCED', style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1.2, color: AppColors.faint)),
                  ],
                ),
              ),
              if (data.activeAlerts > 0) Pill('${data.activeAlerts} alert', color: AppColors.red, dense: true),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (ColonySession.isAdmin) ...[
                StatChip(label: 'home.flats'.tr, value: '${data.flats}', color: AppColors.cyan, icon: Icons.home_work_rounded),
                StatChip(label: 'home.pending'.tr, value: compactMoney(data.pending), color: AppColors.amber, icon: Icons.receipt_long_rounded),
                StatChip(label: 'home.tickets'.tr, value: '${data.openTickets} open', color: AppColors.red, icon: Icons.support_agent_rounded),
                StatChip(label: 'home.inside'.tr, value: '${data.visitorsInside}', color: AppColors.violet, icon: Icons.directions_walk_rounded),
                StatChip(label: 'home.water'.tr, value: '${data.waterAvg.round()}%', color: AppColors.blue, icon: Icons.water_drop_rounded),
                StatChip(label: 'home.drone'.tr, value: '${data.battery.round()}%', color: AppColors.emerald, icon: Icons.flight_rounded),
              ] else
                StatChip(
                  label: ColonySession.isGuard ? 'home.inside'.tr : 'home.alerts'.tr,
                  value: ColonySession.isGuard ? '${data.activeAlerts} alert' : '${data.activeAlerts}',
                  color: AppColors.red,
                  icon: ColonySession.isGuard ? Icons.directions_walk_rounded : Icons.notifications_active_rounded,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.module, required this.onTap});
  final SocietyModule module;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              module.accent.withValues(alpha: 0.16),
              AppColors.surface.withValues(alpha: 0.94),
              AppColors.inkSoft,
            ],
            stops: const [0, 0.55, 1],
          ),
          border: Border.all(color: module.accent.withValues(alpha: 0.26)),
          boxShadow: [
            const BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 14)),
            BoxShadow(color: module.accent.withValues(alpha: 0.14), blurRadius: 30, spreadRadius: -8),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: AppGrad.of(module.gradient),
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: AppShadow.glow(module.accent, blur: 18, opacity: 0.35),
                  ),
                  child: Icon(module.icon, size: 20, color: const Color(0xFF04121A)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(module.title.tr, style: AppText.h3.copyWith(fontSize: 16)),
                      const SizedBox(height: 2),
                      Text(
                        module.kicker.toUpperCase(),
                        style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1.1, color: module.accent),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(module.blurb.tr, style: AppText.bodySmall.copyWith(height: 1.5, fontSize: 11.5)),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: module.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: module.accent.withValues(alpha: 0.32)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'OPEN TERMINAL',
                        style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 0.8, fontWeight: FontWeight.w800, color: module.accent),
                      ),
                      const SizedBox(width: 5),
                      Icon(Icons.arrow_forward_rounded, size: 11, color: module.accent),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows which colony the app is unlocked into, with a way to switch.
class _ColonyStrip extends StatelessWidget {
  const _ColonyStrip();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ColonyInfo?>(
      valueListenable: ColonySession.colony,
      builder: (context, colony, _) {
        if (colony == null) return const SizedBox.shrink();
        return Glass(
          padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
          accent: colony.isDemo ? AppColors.amber : AppColors.cyan,
          child: Row(
            children: [
              EmblemBadge(
                text: colony.emblem,
                size: 38,
                accent: colony.isDemo ? AppColors.amber : AppColors.cyan,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            colony.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStyle.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        if (colony.isDemo) ...[
                          const SizedBox(width: 6),
                          Pill('DEMO', color: AppColors.amber, dense: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${colony.code}${colony.city.isEmpty ? '' : ' · ${colony.city}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => switchColony(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHi,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.swap_horiz_rounded, size: 13, color: AppColors.muted),
                      const SizedBox(width: 5),
                      Text(
                        'Switch',
                        style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
