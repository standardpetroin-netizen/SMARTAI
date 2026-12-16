import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class SiteAdminScreen extends StatefulWidget {
  const SiteAdminScreen({super.key});

  @override
  State<SiteAdminScreen> createState() => _SiteAdminScreenState();
}

class _SiteAdminScreenState extends State<SiteAdminScreen> {
  static const _tabs = ['Summary', 'Tenants'];

  int _tab = 0;
  late Future<_MasterData> _future = _load();

  Future<_MasterData> _load() async {
    final results = await Future.wait([
      Api.vpsMetrics(),
      Api.allSocieties(),
      Api.health(),
    ]);
    return _MasterData(
      vps: asMap(results[0]),
      societies: asList(results[1]),
      health: asMap(results[2]),
    );
  }

  void _refresh() => setState(() => _future = _load());


  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'term.master.kicker'.tr,
      title: 'term.master.title'.tr,
      subtitle: 'term.master.subtitle'.tr,
      onBack: () => Navigator.of(context).pop(),
      maxWidth: 1240,
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.muted),
          tooltip: 'Re-run diagnostics',
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TabBar(index: _tab, onChanged: (i) => setState(() => _tab = i)),
          const SizedBox(height: 16),
          AsyncView<_MasterData>(
            future: _future,
            onRetry: _refresh,
            builder: (context, data) {
              switch (_tab) {
                case 1:
                  return _TenantsTab(data: data);
                default:
                  return _SummaryTab(data: data);
              }
            },
          ),
        ],
      ),
    );
  }

}

class _MasterData {
  _MasterData({required this.vps, required this.societies, required this.health});
  final Map<String, dynamic> vps;
  final List<dynamic> societies;
  final Map<String, dynamic> health;

  int get onlineUnits => societies.fold<int>(0, (sum, s) => sum + (numOf(s, 'total_flats').toInt() > 0 ? 1 : 0));
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _SiteAdminScreenState._tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final active = i == index;
          return GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: active ? AppGrad.of(AppGrad.rose, opacity: 0.18) : null,
                color: active ? null : AppColors.surface.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: active ? AppColors.red.withValues(alpha: 0.55) : AppColors.line),
              ),
              child: Text(
                _SiteAdminScreenState._tabs[i],
                style: AppText.bodySmall.copyWith(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                  color: active ? AppColors.red : AppColors.muted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.data});
  final _MasterData data;

  @override
  Widget build(BuildContext context) {
    final vps = data.vps;
    final specs = asMap(vps['specs']);
    final runtime = asMap(vps['runtime']);
    final engine = asMap(vps['sql_engine']);
    final uptime = numOf(runtime, 'uptime_seconds').toInt();
    final uptimeText = uptime > 3600 ? '${(uptime / 3600).toStringAsFixed(1)} h' : '${(uptime / 60).toStringAsFixed(0)} min';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Glass(
          padding: const EdgeInsets.all(16),
          accent: AppColors.red,
          glow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('CLUSTER DIAGNOSTICS', style: AppText.kicker.copyWith(color: AppColors.faint)),
                  const Spacer(),
                  Pill(s(data.health, 'status', 'healthy'), color: AppColors.emerald, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              Text(s(vps, 'vps_plan', 'Hostinger VPS KVM 2 Plan'), style: AppText.h3.copyWith(fontSize: 17)),
              const SizedBox(height: 3),
              Text(s(vps, 'virtualization', 'Kernel-based Virtual Machine'), style: AppText.bodySmall.copyWith(fontSize: 11)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatChip(label: 'vCPU', value: s(specs, 'vCpu', '—'), color: AppColors.cyan, icon: Icons.memory_rounded),
                  StatChip(label: 'RAM', value: s(specs, 'ram', '—'), color: AppColors.violet, icon: Icons.storage_rounded),
                  StatChip(label: 'NVMe', value: s(specs, 'nvme_disk', '—'), color: AppColors.amber, icon: Icons.save_rounded),
                  StatChip(label: 'Port', value: s(specs, 'network_speed', '—'), color: AppColors.emerald, icon: Icons.speed_rounded),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Colonies', value: '${data.societies.length}', sub: 'live on this cluster', accent: AppColors.cyan, icon: Icons.apartment_rounded),
            Metric(label: 'Service', value: s(engine, 'status', 'Online'), sub: 'ledger sync running', accent: AppColors.emerald, icon: Icons.dns_rounded),
            Metric(label: 'Node runtime', value: s(runtime, 'node_version', 'v22'), sub: 'uptime $uptimeText · ${numOf(runtime, 'memory_usage_mb').round()} MB', accent: AppColors.violet, icon: Icons.terminal_rounded),
          ],
        ),
        const SizedBox(height: 18),
        const SizedBox(height: 18),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('LEDGER HEALTH', style: AppText.kicker.copyWith(color: AppColors.faint)),
              const SizedBox(height: 10),
              KeyValue(label: 'Status', value: s(data.health, 'status', 'healthy')),
              KeyValue(label: 'Runtime', value: s(runtime, 'node_version', 'v22')),
              KeyValue(label: 'Production ready', value: boolOf(data.health, 'production_ready', true) ? 'YES' : 'NO'),
              KeyValue(label: 'Last probe', value: prettyDateTime(s(data.health, 'timestamp'))),
            ],
          ),
        ),
      ],
    );
  }
}

class _TenantsTab extends StatelessWidget {
  const _TenantsTab({required this.data});
  final _MasterData data;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Tenant registry',
          kicker: 'Multi-tenant',
          subtitle: '${data.societies.length} society provisioned on this cluster',
        ),
        ...data.societies.map((soc) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(14),
                accent: AppColors.cyan,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: AppGrad.of(AppGrad.cyan),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(s(soc, 'logo_emblem', 'SA'),
                              style: AppText.monoStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w800, color: const Color(0xFF04121A))),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s(soc, 'name', 'Society'), style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.text)),
                              Text('${s(soc, 'subdomain', '—')} · ${s(soc, 'custom_domain', 'no custom domain')}',
                                  style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                        Pill(s(soc, 'status', 'live'), color: AppColors.emerald, dense: true),
                      ],
                    ),
                    const SizedBox(height: 10),
                    KeyValue(label: 'Registration', value: s(soc, 'registration_number', '—')),
                    KeyValue(label: 'GSTIN', value: s(soc, 'gstin', '—')),
                    KeyValue(label: 'Address', value: s(soc, 'address', '—'), mono: false),
                    KeyValue(label: 'Flats / blocks', value: '${numOf(soc, 'total_flats').round()} / ${numOf(soc, 'total_blocks').round()}'),
                    KeyValue(label: 'Admin', value: '${s(soc, 'admin_name', '—')} · ${s(soc, 'admin_role', '—')}', mono: false),
                    KeyValue(label: 'SSL', value: s(soc, 'ssl_status', '—')),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}
