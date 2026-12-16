import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';
import 'admin/dues_tab.dart';
import 'admin/flats_tab.dart';
import 'admin/helpdesk_tab.dart';
import 'admin/notices_tab.dart';
import 'admin/overview_tab.dart';
import 'admin/security_tab.dart';
import 'admin/shifts_tab.dart';
import 'admin/water_tab.dart';

class AdminData {
  AdminData({
    required this.society,
    required this.stats,
    required this.residents,
    required this.invoices,
    required this.complaints,
    required this.notices,
    required this.alerts,
    required this.roster,
    required this.verifications,
    required this.shifts,
    required this.checkpoints,
    required this.staff,
    required this.tanks,
    required this.pumps,
    required this.audit,
    required this.drone,
    required this.dronePatrols,
    required this.droneLogs,
    required this.visitors,
  });

  final Map<String, dynamic> society;
  final Map<String, dynamic> stats;
  final List<dynamic> residents;
  final List<dynamic> invoices;
  final List<dynamic> complaints;
  final List<dynamic> notices;
  final List<dynamic> alerts;
  final List<dynamic> roster;
  final List<dynamic> verifications;
  final List<dynamic> shifts;
  final List<dynamic> checkpoints;
  final List<dynamic> staff;
  final List<dynamic> tanks;
  final List<dynamic> pumps;
  final List<dynamic> audit;
  final Map<String, dynamic> drone;
  final List<dynamic> dronePatrols;
  final List<dynamic> droneLogs;
  final List<dynamic> visitors;

  num get collected => numOf(asMap(stats['invoices']), 'collected_amount');
  num get pending => numOf(asMap(stats['invoices']), 'pending_amount');
  num get billed => collected + pending;
  num get efficiency => billed == 0 ? 0 : collected / billed * 100;
  int get flats => numOf(stats, 'total_residents').toInt();
  int get owners => residents.where((r) => s(r, 'resident_type') == 'Owner').length;
  int get tenants => residents.where((r) => s(r, 'resident_type') == 'Tenant').length;
  int get openTickets => complaints.where((c) => s(c, 'status') == 'Open').length;
  int get inProgress => complaints.where((c) => s(c, 'status') == 'In Progress').length;
  int get resolved => complaints.where((c) => s(c, 'status') == 'Resolved').length;
  num get waterAvg => numOf(stats, 'water_avg_percentage');
  int get visitorsInside => numOf(stats, 'visitors_inside').toInt();
  List<dynamic> get activeAlerts => alerts.where((a) => s(a, 'status') == 'ACTIVE').toList();
  List<dynamic> get pendingInvoices => invoices.where((i) => s(i, 'status') != 'Paid').toList();
}

class SocietyAdminScreen extends StatefulWidget {
  const SocietyAdminScreen({super.key});

  @override
  State<SocietyAdminScreen> createState() => _SocietyAdminScreenState();
}

class _SocietyAdminScreenState extends State<SocietyAdminScreen> {
  static const _tabs = [
    'Overview',
    'Flats',
    'Dues',
    'Helpdesk',
    'Notices',
    'Security',
    'Shifts',
    'Water',
    'Drone',
  ];

  int _tab = 0;
  late Future<AdminData> _future = _load();

  Future<AdminData> _load() async {
    final results = await Future.wait([
      Api.society(),
      Api.stats(),
      Api.residents(),
      Api.invoices(),
      Api.complaints(),
      Api.notices(),
      Api.alerts(),
      Api.guardRoster(),
      Api.guardVerifications(),
      Api.guardShifts(),
      Api.checkpoints(),
      Api.staff(),
      Api.tanks(),
      Api.pumps(),
      Api.waterAudit(),
      Api.droneTelemetry(),
      Api.dronePatrols(),
      Api.droneLogs(),
      Api.visitors(),
    ]);
    return AdminData(
      society: asMap(results[0]),
      stats: asMap(results[1]),
      residents: asList(results[2]),
      invoices: asList(results[3]),
      complaints: asList(results[4]),
      notices: asList(results[5]),
      alerts: asList(results[6]),
      roster: asList(results[7]),
      verifications: asList(results[8]),
      shifts: asList(results[9]),
      checkpoints: asList(results[10]),
      staff: asList(results[11]),
      tanks: asList(results[12]),
      pumps: asList(results[13]),
      audit: asList(results[14]),
      drone: asMap(results[15]),
      dronePatrols: asList(results[16]),
      droneLogs: asList(results[17]),
      visitors: asList(results[18]),
    );
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'RWA committee · ERP command',
      title: 'Society admin panel',
      subtitle: 'Collection health, flats directory, dues ledger, SLA helpdesk, circulars, guard shifts, water and drone operations.',
      onBack: () => Navigator.of(context).pop(),
      maxWidth: 1240,
      headerExtra: AsyncView<AdminData>(
        future: _future,
        onRetry: _refresh,
        loading: const SizedBox.shrink(),
        builder: (context, data) => _SocietyHeader(data: data, onRefresh: _refresh, onOpenTab: (i) => setState(() => _tab = i)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AdminTabs(index: _tab, onChanged: (i) => setState(() => _tab = i)),
          const SizedBox(height: 16),
          AsyncView<AdminData>(
            future: _future,
            onRetry: _refresh,
            builder: (context, data) {
              switch (_tab) {
                case 1:
                  return FlatsTab(data: data, onChanged: _refresh);
                case 2:
                  return DuesTab(data: data, onChanged: _refresh);
                case 3:
                  return HelpdeskTab(data: data, onChanged: _refresh);
                case 4:
                  return NoticesTab(data: data, onChanged: _refresh);
                case 5:
                  return SecurityTab(data: data, onChanged: _refresh);
                case 6:
                  return ShiftsTab(data: data, onChanged: _refresh);
                case 7:
                  return WaterTab(data: data, onChanged: _refresh);
                case 8:
                  return _DroneTab(data: data, onChanged: _refresh);
                default:
                  return OverviewTab(data: data, onChanged: _refresh, onOpenTab: (i) => setState(() => _tab = i));
              }
            },
          ),
        ],
      ),
    );
  }
}

class _SocietyHeader extends StatelessWidget {
  const _SocietyHeader({required this.data, required this.onRefresh, required this.onOpenTab});

  final AdminData data;
  final VoidCallback onRefresh;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final society = data.society;
    return Glass(
      padding: const EdgeInsets.all(15),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: AppGrad.of(AppGrad.sun),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: AppShadow.glow(AppColors.amber, blur: 18, opacity: 0.35),
                ),
                alignment: Alignment.center,
                child: Text(
                  s(society, 'logo_emblem', 'PG'),
                  style: AppText.monoStyle.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: const Color(0xFF04121A)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s(society, 'name', 'Palm Greens Residency RWA'),
                        style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w800, color: AppColors.text, fontSize: 13.5),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      '${s(society, 'registration_number', 'BLR/RWA')} · ${s(society, 'city', 'Bengaluru')}',
                      style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint),
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text('${s(society, 'admin_name', 'Committee')} · ${s(society, 'admin_role', 'President')}',
                        style: AppText.bodySmall.copyWith(fontSize: 10.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Pill('ERP live', color: AppColors.emerald, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GhostButton(label: 'Sync SQL', icon: Icons.sync_rounded, dense: true, onPressed: onRefresh),
              GhostButton(label: 'Enrol flat', icon: Icons.add_home_rounded, dense: true, color: AppColors.emerald, onPressed: () => onOpenTab(1)),
              GhostButton(label: 'Run invoices', icon: Icons.receipt_long_rounded, dense: true, color: AppColors.amber, onPressed: () => onOpenTab(2)),
              GhostButton(label: 'Circular', icon: Icons.campaign_rounded, dense: true, color: AppColors.violet, onPressed: () => onOpenTab(4)),
              GhostButton(label: 'Roster', icon: Icons.badge_rounded, dense: true, color: AppColors.cyan, onPressed: () => onOpenTab(6)),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdminTabs extends StatelessWidget {
  const _AdminTabs({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _SocietyAdminScreenState._tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, i) {
          final active = i == index;
          return GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: active ? AppGrad.of(AppGrad.sun, opacity: 0.18) : null,
                color: active ? null : AppColors.surface.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: active ? AppColors.amber.withValues(alpha: 0.55) : AppColors.line),
              ),
              child: Text(
                _SocietyAdminScreenState._tabs[i],
                style: AppText.bodySmall.copyWith(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                  color: active ? AppColors.amber : AppColors.muted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DroneTab extends StatelessWidget {
  const _DroneTab({required this.data, required this.onChanged});
  final AdminData data;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final telemetry = data.drone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MetricGrid(
          columns: 2,
          children: [
            Metric(label: 'Callsign', value: s(telemetry, 'callsign', '—'), sub: s(telemetry, 'model', 'AeroGuard'), accent: AppColors.violet, icon: Icons.flight_rounded),
            Metric(label: 'Battery', value: '${numOf(telemetry, 'batteryPct').round()}%', sub: 'Sentinel endurance', accent: AppColors.emerald, icon: Icons.battery_5_bar_rounded),
            Metric(label: 'Status', value: s(telemetry, 'status', 'DOCKED').replaceAll('_', ' '), sub: s(telemetry, 'currentZone', 'Dock'), accent: AppColors.cyan, icon: Icons.sensors_rounded),
            Metric(label: 'Patrols', value: '${data.dronePatrols.where((p) => s(p, 'status') == 'Active').length} active', sub: '${data.droneLogs.length} flight logs', accent: AppColors.amber, icon: Icons.event_note_rounded),
          ],
        ),
        const SizedBox(height: 16),
        ActionCard(
          icon: Icons.flight_takeoff_rounded,
          title: 'Open drone command terminal',
          subtitle: 'Rapid dispatch, deterrent payload, patrol planner and flight review',
          accent: AppColors.violet,
          onTap: () => Navigator.of(context).pushNamed('/drone'),
        ),
        const SizedBox(height: 16),
        SectionTitle(title: 'Recent missions', kicker: 'Flight audit'),
        ...data.droneLogs.take(4).map((log) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.all(12),
                radius: AppRadius.md,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s(log, 'perimeter_zone', 'Zone'), style: AppText.bodyStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                          Text('${s(log, 'mission_id', '—')} · ${prettyDateTime(s(log, 'start_time'))}',
                              style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                        ],
                      ),
                    ),
                    Pill(s(log, 'verification_status', 'REVIEW'), dense: true),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}
