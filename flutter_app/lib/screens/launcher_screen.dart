import 'package:flutter/material.dart';

import '../main.dart';
import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class LauncherScreen extends StatefulWidget {
  const LauncherScreen({super.key});

  @override
  State<LauncherScreen> createState() => _LauncherScreenState();
}

class _LauncherScreenState extends State<LauncherScreen> {
  late Future<List<dynamic>> _boot;

  static const modules = <SocietyModule>[
    SocietyModule(
      id: 'resident',
      title: 'Resident Mobile App',
      kicker: 'Unit A-101 · Owner portal',
      blurb: 'Maintenance ledger, 1-tap UPI payment, helpdesk tickets, circulars and visitor OTP passes.',
      icon: Icons.apartment_rounded,
      accent: AppColors.cyan,
    ),
    SocietyModule(
      id: 'gate',
      title: 'Smart Gate Security',
      kicker: 'Gate 01 · Guard terminal',
      blurb: 'Geofenced checkpoint rounds, courier OTP clearance, panic alerts and duty handover.',
      icon: Icons.shield_rounded,
      accent: AppColors.amber,
    ),
    SocietyModule(
      id: 'drone',
      title: 'Autonomous Drone Command',
      kicker: 'SKY-SENTINEL-01 · Air sentinel',
      blurb: 'Live FLIR telemetry, rapid breach dispatch, strobe deterrence and flight audit logs.',
      icon: Icons.flight_rounded,
      accent: AppColors.violet,
    ),
    SocietyModule(
      id: 'water',
      title: 'Automated IoT Water Ops',
      kicker: 'Sump + overhead · Ultrasonic',
      blurb: 'Tank levels in litres, pump relay switching, overflow failsafe and operator audit trail.',
      icon: Icons.water_drop_rounded,
      accent: Color(0xFF22D3EE),
    ),
    SocietyModule(
      id: 'committee',
      title: 'Society Admin Panel',
      kicker: 'RWA committee · Operations',
      blurb: 'Flats roster, collection health, complaint SLAs, notice broadcasts and staff roster.',
      icon: Icons.groups_rounded,
      accent: AppColors.emerald,
    ),
    SocietyModule(
      id: 'master',
      title: 'Site Admin Master Console',
      kicker: 'Multi-tenant · Super admin',
      blurb: 'Cluster diagnostics, table row counts, SQL runner and full database dump export.',
      icon: Icons.terminal_rounded,
      accent: Color(0xFF60A5FA),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _boot = _load();
    // Deep links: /app/#/drone, /app/#/gate, /app/#/water, /app/#/committee,
    // /app/#/master, /app/#/resident open that terminal directly.
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([Api.health(), Api.stats()]);
    return results;
  }

  void _open(SocietyModule module) {
    // Named routes keep deep links working: /app/#/drone opens drone command.
    Navigator.of(context).pushNamed('/${module.id}');
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final wide = width >= 980;
    final columns = wide ? 3 : (width >= 680 ? 2 : 1);
    final gap = wide ? 16.0 : 12.0;
    final cardWidth = (MediaQuery.of(context).size.width.clamp(0, wide ? 1180 : 720) -
            (wide ? 56 : 36) -
            gap * (columns - 1)) /
        columns;

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.8, -1.1),
                  radius: 1.5,
                  colors: [AppColors.cyan.withValues(alpha: 0.18), AppColors.ink],
                ),
              ),
            ),
          ),
          SafeArea(
            child: RefreshIndicator(
              color: AppColors.cyan,
              backgroundColor: AppColors.surfaceHi,
              onRefresh: () async {
                setState(() => _boot = _load());
                await _boot;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 18, vertical: 18),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _BrandBar(),
                          const SizedBox(height: 22),
                          Text('SMART LIVING OS · ALL TERMINALS', style: AppText.kicker),
                          const SizedBox(height: 10),
                          Text(
                            'One app.\nEvery society terminal.',
                            style: AppText.h1.copyWith(fontSize: wide ? 46 : 32),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Text(
                              'Residents, gate security, autonomous drone command, IoT water operations, the RWA committee panel and the master console — one installable app, live against the same SQL ledger as your society website.',
                              style: AppText.bodyStyle.copyWith(fontSize: wide ? 14.5 : 13),
                            ),
                          ),
                          const SizedBox(height: 20),
                          AsyncView<List<dynamic>>(
                            future: _boot,
                            onRetry: () => setState(() => _boot = _load()),
                            builder: (data) {
                              final health = data[0] as Map<String, dynamic>;
                              final stats = data[1] as Map<String, dynamic>;
                              return _LiveStrip(health: health, stats: stats);
                            },
                          ),
                          const SizedBox(height: 24),
                          Row(
                            children: [
                              Expanded(child: Text('CHOOSE A TERMINAL', style: AppText.kicker.copyWith(color: AppColors.muted))),
                              Text('$columns · GRID', style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint)),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final module in modules)
                                SizedBox(
                                  width: cardWidth,
                                  child: _ModuleCard(module: module, onTap: () => _open(module)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 26),
                          const _FooterNote(),
                          const SizedBox(height: 30),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: AppColors.cyanGrad),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(color: AppColors.cyan.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          child: const Icon(Icons.blur_on_rounded, color: AppColors.ink, size: 22),
        ),
        const SizedBox(width: 11),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('smartaisociety', style: AppText.h3.copyWith(fontSize: 15)),
            Text('Smart Living OS', style: AppText.monoStyle.copyWith(fontSize: 9.5, letterSpacing: 1.4, color: AppColors.muted)),
          ],
        ),
        const Spacer(),
        const Pill('Live', color: AppColors.emerald, icon: Icons.sensors_rounded),
      ],
    );
  }
}

class _LiveStrip extends StatelessWidget {
  const _LiveStrip({required this.health, required this.stats});
  final Map<String, dynamic> health;
  final Map<String, dynamic> stats;

  @override
  Widget build(BuildContext context) {
    final invoices = (stats['invoices'] as Map?)?.cast<String, dynamic>() ?? const {};
    final complaints = (stats['complaints'] as Map?)?.cast<String, dynamic>() ?? const {};
    final tables = (health['tables'] as Map?)?.cast<String, dynamic>() ?? const {};

    final tiles = <Widget>[
      StatTile(
        label: 'SQL engine',
        value: text(health['production_ready']) == 'true' ? 'Online' : 'Ready',
        icon: Icons.storage_rounded,
        caption: '${tables['residents_count'] ?? 0} flats · ${tables['tanks_count'] ?? 0} tanks synced',
        accent: AppColors.emerald,
      ),
      StatTile(
        label: 'Pending dues',
        value: inr(number(invoices['pending_amount'])),
        icon: Icons.receipt_long_rounded,
        caption: '${invoices['pending_count'] ?? 0} open invoices',
        accent: AppColors.amber,
      ),
      StatTile(
        label: 'Open tickets',
        value: text(complaints['open_count'], '0'),
        icon: Icons.build_rounded,
        caption: '${complaints['resolved_count'] ?? 0} resolved this cycle',
        accent: AppColors.cyan,
      ),
      StatTile(
        label: 'Visitors inside',
        value: text(stats['visitors_inside'], '0'),
        icon: Icons.door_front_door_rounded,
        caption: 'Water avg ${text(stats['water_avg_percentage'], '0')}%',
        accent: AppColors.violet,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760 ? 4 : 2;
        final gap = 10.0;
        final w = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

class _ModuleCard extends StatefulWidget {
  const _ModuleCard({required this.module, required this.onTap});
  final SocietyModule module;
  final VoidCallback onTap;

  @override
  State<_ModuleCard> createState() => _ModuleCardState();
}

class _ModuleCardState extends State<_ModuleCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.module;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
        child: Panel(
          accent: _hover ? m.accent : null,
          glow: _hover,
          onTap: widget.onTap,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [m.accent, m.accent.withValues(alpha: 0.55)]),
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(color: m.accent.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 5)),
                      ],
                    ),
                    child: Icon(m.icon, size: 19, color: AppColors.ink),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      m.title,
                      style: AppText.h3.copyWith(fontSize: 14.5),
                      maxLines: 2,
                    ),
                  ),
                  Icon(Icons.arrow_outward_rounded, size: 16, color: m.accent),
                ],
              ),
              const SizedBox(height: 12),
              Text(m.kicker.toUpperCase(), style: AppText.kicker.copyWith(color: m.accent, fontSize: 9)),
              const SizedBox(height: 8),
              Text(m.blurb, style: AppText.bodySmall.copyWith(height: 1.5)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: m.accent, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text('OPEN TERMINAL', style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.2, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.emerald),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'Every terminal writes to the same society ledger on smartaisociety.com. Guard, drone and water actions are audit logged.',
              style: AppText.bodySmall.copyWith(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}
