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
  late Future<List<dynamic>> _data;
  final _sql = TextEditingController(text: 'SELECT * FROM residents LIMIT 5');
  bool _running = false;
  Map<String, dynamic>? _result;
  String? _resultError;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _sql.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([
      Api.vpsMetrics(),
      Api.sqlTables(),
      Api.societies(),
      Api.health(),
    ]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _runQuery() async {
    final statement = _sql.text.trim();
    if (statement.isEmpty) return;
    setState(() {
      _running = true;
      _result = null;
      _resultError = null;
    });
    try {
      final res = await Api.runQuery(statement);
      setState(() => _result = res);
    } catch (e) {
      setState(() => _resultError = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _export() async {
    final uri = Uri.parse(Api.sqlExportUrl());
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!ok) {
      toast(context, 'Export link: ${Api.sqlExportUrl()}', error: true);
    } else {
      toast(context, 'Database dump download started');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      kicker: 'Site admin · Master console',
      title: 'Cluster &\ndatabase control.',
      subtitle: 'Multi-tenant diagnostics, table inventory, ad-hoc SQL against the live ledger and full dump export.',
      onBack: () => Navigator.of(context).pop(),
      accent: const Color(0xFF60A5FA),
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
            loadingLabel: 'Querying cluster diagnostics',
            onRetry: _reload,
            builder: (data) {
              final metrics = data[0] as Map<String, dynamic>;
              final tables = data[1] as List<Map<String, dynamic>>;
              final societies = data[2] as List<Map<String, dynamic>>;
              final health = data[3] as Map<String, dynamic>;

              final specs = (metrics['specs'] as Map?)?.cast<String, dynamic>() ?? const {};
              final engine = (metrics['sql_engine'] as Map?)?.cast<String, dynamic>() ?? const {};
              final totalRows = tables.fold<num>(0, (s, t) => s + number(t['row_count']));

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Panel(
                    accent: const Color(0xFF60A5FA),
                    glow: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0xFF60A5FA), AppColors.blue]),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(Icons.dns_rounded, color: AppColors.ink, size: 20),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(text(metrics['vps_plan'], 'Hostinger Node deployment'), style: AppText.h3.copyWith(fontSize: 13.5)),
                                  Text(text(metrics['virtualization'], 'KVM'), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                const LiveDot(color: AppColors.emerald),
                                const SizedBox(width: 6),
                                Text('HEALTHY', style: AppText.kicker.copyWith(color: AppColors.emerald, fontSize: 9)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        for (final entry in specs.entries)
                          KeyValueRow(
                            label: entry.key.replaceAll('_', ' '),
                            value: entry.value.toString(),
                            mono: true,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Tables',
                          value: '${tables.length}',
                          accent: AppColors.cyan,
                          icon: Icons.table_chart_rounded,
                          caption: '${totalRows.toStringAsFixed(0)} rows total',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Societies',
                          value: '${societies.length}',
                          accent: AppColors.emerald,
                          icon: Icons.domain_rounded,
                          caption: 'Multi-tenant cluster',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Engine',
                          value: text(health['production_ready']) == 'true' ? 'Ready' : 'Boot',
                          accent: AppColors.violet,
                          icon: Icons.memory_rounded,
                          caption: text(engine['status'], 'Synced'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('SQL CONSOLE', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _sql,
                          maxLines: 4,
                          style: AppText.monoStyle.copyWith(fontSize: 12, color: AppColors.text),
                          decoration: const InputDecoration(
                            labelText: 'Run a statement',
                            hintText: 'SELECT * FROM utility_invoices LIMIT 10',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            AppButton(
                              label: 'Execute',
                              icon: Icons.play_arrow_rounded,
                              busy: _running,
                              onPressed: _runQuery,
                            ),
                            const SizedBox(width: 8),
                            AppButton(
                              label: 'Export dump',
                              icon: Icons.download_rounded,
                              ghost: true,
                              onPressed: _export,
                            ),
                          ],
                        ),
                        if (_resultError != null) ...[
                          const SizedBox(height: 12),
                          Text(_resultError!, style: AppText.bodySmall.copyWith(color: AppColors.red)),
                        ],
                        if (_result != null) ...[
                          const SizedBox(height: 12),
                          _ResultTable(result: _result!),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('TABLE INVENTORY', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: Column(
                      children: [
                        for (final t in tables)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                const Icon(Icons.table_rows_rounded, size: 13, color: AppColors.faint),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    text(t['table_name']),
                                    style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.textSoft),
                                  ),
                                ),
                                Text(
                                  '${number(t['row_count']).toStringAsFixed(0)} rows',
                                  style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('TENANTS', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  for (final s in societies) ...[
                    Panel(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(text(s['name']), style: AppText.h3.copyWith(fontSize: 13))),
                              Pill(text(s['subdomain'], 'tenant'), color: AppColors.cyan),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${text(s['city'])} · ${text(s['total_flats'], '0')} flats · ${text(s['admin_email'])}',
                            style: AppText.bodySmall.copyWith(fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ResultTable extends StatelessWidget {
  const _ResultTable({required this.result});
  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final rawRows = (result['rows'] ?? result['data'] ?? result['results']) as List? ?? const [];
    final rows = rawRows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final declared = (result['columns'] as List?)?.map((e) => e.toString()).toList();
    final columns = declared ?? (rows.isNotEmpty ? rows.first.keys.toList() : <String>[]);

    if (rows.isEmpty) {
      final message = text(result['message'] ?? result['error'], 'Statement executed. No rows returned.');
      return Row(
        children: [
          const Icon(Icons.check_circle_outline_rounded, size: 15, color: AppColors.emerald),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: AppText.bodySmall.copyWith(fontSize: 11.5))),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.check_circle_outline_rounded, size: 15, color: AppColors.emerald),
            const SizedBox(width: 8),
            Text('${rows.length} rows', style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.emerald)),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 34,
            dataRowMinHeight: 30,
            dataRowMaxHeight: 34,
            horizontalMargin: 0,
            columnSpacing: 18,
            headingTextStyle: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.cyan),
            dataTextStyle: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.textSoft),
            columns: [for (final c in columns) DataColumn(label: Text(c.toUpperCase()))],
            rows: [
              for (final row in rows.take(20))
                DataRow(cells: [for (final c in columns) DataCell(Text(text(row[c], '·'))) ]),
            ],
          ),
        ),
      ],
    );
  }
}
