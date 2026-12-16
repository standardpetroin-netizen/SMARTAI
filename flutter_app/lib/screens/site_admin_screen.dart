import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class SiteAdminScreen extends StatefulWidget {
  const SiteAdminScreen({super.key});

  @override
  State<SiteAdminScreen> createState() => _SiteAdminScreenState();
}

class _SiteAdminScreenState extends State<SiteAdminScreen> {
  static const _tabs = ['Summary', 'Tenants', 'SQL studio'];

  int _tab = 0;
  late Future<_MasterData> _future = _load();
  final _sqlController = TextEditingController(text: 'SELECT unit, owner_name, resident_type, phone FROM residents ORDER BY unit;');
  Map<String, dynamic>? _result;
  bool _running = false;

  Future<_MasterData> _load() async {
    final results = await Future.wait([
      Api.vpsMetrics(),
      Api.sqlTables(),
      Api.societies(),
      Api.health(),
    ]);
    return _MasterData(
      vps: asMap(results[0]),
      tables: asList(results[1]),
      societies: asList(results[2]),
      health: asMap(results[3]),
    );
  }

  void _refresh() => setState(() => _future = _load());

  @override
  void dispose() {
    _sqlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'Site admin · cluster control',
      title: 'Master console',
      subtitle: 'VPS diagnostics, multi-tenant registry, ad-hoc SQL studio against the live ledger and full dump export.',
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
                case 2:
                  return _SqlStudio(
                    data: data,
                    controller: _sqlController,
                    result: _result,
                    running: _running,
                    onRun: () => _runSql(_sqlController.text),
                    onQuick: (q) {
                      _sqlController.text = q;
                      _runSql(q);
                    },
                  );
                default:
                  return _SummaryTab(data: data, onExport: _exportDump);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _runSql(String statement) async {
    if (statement.trim().isEmpty) {
      toastWarn(context, 'Write a SQL statement first.');
      return;
    }
    setState(() => _running = true);
    try {
      final result = await Api.sql(statement);
      setState(() => _result = result);
      if (mounted) {
        final rows = asList(result['rows']).length;
        toastOk(context, s(result, 'type', 'QUERY') == 'SELECT' ? '$rows row(s) returned.' : 'Statement executed.');
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _exportDump() async {
    final uri = Uri.parse(Api.exportSqlUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) toastWarn(context, 'Could not open the dump link on this device.');
    } catch (err) {
      if (mounted) toastErr(context, 'Export failed: $err');
    }
  }
}

class _MasterData {
  _MasterData({required this.vps, required this.tables, required this.societies, required this.health});
  final Map<String, dynamic> vps;
  final List<dynamic> tables;
  final List<dynamic> societies;
  final Map<String, dynamic> health;

  int get totalRows => tables.fold<int>(0, (sum, t) => sum + numOf(t, 'row_count').toInt());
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
  const _SummaryTab({required this.data, required this.onExport});
  final _MasterData data;
  final VoidCallback onExport;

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
            Metric(label: 'SQL tables', value: '${data.tables.length}', sub: '${data.totalRows} rows across the ledger', accent: AppColors.cyan, icon: Icons.table_chart_rounded),
            Metric(label: 'Engine', value: s(engine, 'status', 'Online'), sub: s(engine, 'dialect', 'ANSI SQL'), accent: AppColors.emerald, icon: Icons.dns_rounded),
            Metric(label: 'Node runtime', value: s(runtime, 'node_version', 'v22'), sub: 'uptime $uptimeText · ${numOf(runtime, 'memory_usage_mb').round()} MB', accent: AppColors.violet, icon: Icons.terminal_rounded),
          ],
        ),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Table inventory',
          kicker: 'Schema',
          trailing: GhostButton(label: 'Export dump', icon: Icons.download_rounded, dense: true, color: AppColors.red, onPressed: onExport),
        ),
        LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth > 620;
          final width = wide ? (constraints.maxWidth - 10) / 2 : constraints.maxWidth;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: data.tables
                .map((t) => SizedBox(
                      width: width,
                      child: Glass(
                        padding: const EdgeInsets.all(12),
                        radius: AppRadius.md,
                        child: Row(
                          children: [
                            const Icon(Icons.table_rows_rounded, size: 14, color: AppColors.cyan),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(s(t, 'table_name', '—'),
                                  style: AppText.monoStyle.copyWith(fontSize: 11.5, color: AppColors.text),
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            Text('${numOf(t, 'row_count').round()}',
                                style: AppText.monoStyle.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.cyan)),
                          ],
                        ),
                      ),
                    ))
                .toList(),
          );
        }),
        const SizedBox(height: 18),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('LEDGER HEALTH', style: AppText.kicker.copyWith(color: AppColors.faint)),
              const SizedBox(height: 10),
              KeyValue(label: 'Status', value: s(data.health, 'status', 'healthy')),
              KeyValue(label: 'Engine', value: s(data.health, 'engine', 'Relational SQL engine')),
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

class _SqlStudio extends StatelessWidget {
  const _SqlStudio({
    required this.data,
    required this.controller,
    required this.result,
    required this.running,
    required this.onRun,
    required this.onQuick,
  });

  final _MasterData data;
  final TextEditingController controller;
  final Map<String, dynamic>? result;
  final bool running;
  final VoidCallback onRun;
  final ValueChanged<String> onQuick;

  static const _quick = [
    'SELECT unit, owner_name, resident_type FROM residents ORDER BY unit;',
    'SELECT unit, status, total_amount FROM utility_invoices ORDER BY unit;',
    'SELECT status, COUNT(*) AS n FROM complaints GROUP BY status;',
    'SELECT name, level_percentage, current_litres FROM water_tanks;',
    'SELECT alert_type, severity, status FROM security_alerts ORDER BY created_at DESC LIMIT 10;',
  ];

  @override
  Widget build(BuildContext context) {
    final rows = asList(result?['rows']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          title: 'SQL studio',
          kicker: 'Ad-hoc query',
          subtitle: 'Run SELECT or DDL/DML straight against the live society ledger. Results are read-only in this view.',
        ),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                maxLines: 6,
                style: AppText.monoStyle.copyWith(fontSize: 12, color: AppColors.text, height: 1.5),
                decoration: const InputDecoration(hintText: 'SELECT * FROM residents LIMIT 10;'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  AppButton(
                    label: 'Run query',
                    icon: Icons.play_arrow_rounded,
                    dense: true,
                    busy: running,
                    onPressed: running ? null : onRun,
                  ),
                  const SizedBox(width: 8),
                  GhostButton(
                    label: 'Clear',
                    icon: Icons.clear_rounded,
                    dense: true,
                    color: AppColors.muted,
                    onPressed: () => controller.clear(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('QUICK QUERIES', style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1.2, color: AppColors.faint)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: _quick
                    .map((q) => GestureDetector(
                          onTap: () => onQuick(q),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceHi,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Text(
                              q.length > 46 ? '${q.substring(0, 46)}…' : q,
                              style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.muted),
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (result != null) ...[
          SectionTitle(
            title: 'Result',
            kicker: s(result!, 'type', 'SELECT'),
            trailing: Pill(
              asList(result!['rows']).isNotEmpty ? '${rows.length} rows' : '${numOf(result!, 'rowsAffected').round()} affected',
              dense: true,
            ),
          ),
          if (rows.isEmpty)
            Glass(
              padding: const EdgeInsets.all(14),
              child: Text(
                s(result!, 'error', 'Statement executed. No rows returned.'),
                style: AppText.bodySmall.copyWith(fontSize: 11.5, color: s(result!, 'error').isEmpty ? AppColors.emerald : AppColors.red),
              ),
            )
          else
            Glass(
              padding: const EdgeInsets.all(8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 36,
                  dataRowMaxHeight: 44,
                  horizontalMargin: 8,
                  columnSpacing: 18,
                  headingTextStyle: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 0.8, color: AppColors.faint),
                  dataTextStyle: AppText.monoStyle.copyWith(fontSize: 10.5, color: AppColors.textSoft),
                  columns: (rows.first as Map)
                      .keys
                      .map((k) => DataColumn(label: Text('$k'.toUpperCase())))
                      .toList(),
                  rows: rows
                      .map((row) => DataRow(
                            cells: (row as Map)
                                .values
                                .map((v) => DataCell(Text(v == null ? '—' : '$v', maxLines: 1, overflow: TextOverflow.ellipsis)))
                                .toList(),
                          ))
                      .toList(),
                ),
              ),
            ),
        ],
        const SizedBox(height: 16),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.cyan),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '${data.tables.length} tables · ${data.totalRows} rows. DDL/DML statements are executed immediately against the production ledger.',
                  style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
