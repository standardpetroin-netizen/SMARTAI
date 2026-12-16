import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class SocietyAdminScreen extends StatefulWidget {
  const SocietyAdminScreen({super.key});

  @override
  State<SocietyAdminScreen> createState() => _SocietyAdminScreenState();
}

class _SocietyAdminScreenState extends State<SocietyAdminScreen> {
  late Future<List<dynamic>> _data;
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _data = _load();
    _search.addListener(() => setState(() => _query = _search.text.trim().toLowerCase()));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([
      Api.stats(),
      Api.residents(),
      Api.invoices(),
      Api.complaints(),
      Api.staff(),
    ]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _broadcast() async {
    final title = TextEditingController();
    final content = TextEditingController();
    String category = 'Maintenance';
    String priority = 'Normal';

    final sent = await showAppSheet<bool>(
      context: context,
      kicker: 'Notice broadcast',
      title: 'Publish a circular',
      child: StatefulBuilder(
        builder: (context, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: title, decoration: appField('Notice title', hint: 'Borewell motor servicing')),
            const SizedBox(height: 12),
            TextField(
              controller: content,
              maxLines: 3,
              decoration: appField('Message', hint: 'Scheduled maintenance on Sunday 10 AM to 1 PM.'),
            ),
            const SizedBox(height: 14),
            Text('CATEGORY', style: AppText.kicker.copyWith(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in ['Maintenance', 'Security', 'Finance', 'Event'])
                  GestureDetector(
                    onTap: () => setSheet(() => category = c),
                    child: Pill(c, color: category == c ? AppColors.emerald : AppColors.faint, solid: category == c),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('PRIORITY', style: AppText.kicker.copyWith(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final p in ['Normal', 'High'])
                  GestureDetector(
                    onTap: () => setSheet(() => priority = p),
                    child: Pill(
                      p,
                      color: p == priority ? (p == 'High' ? AppColors.amber : AppColors.emerald) : AppColors.faint,
                      solid: p == priority,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Broadcast to all flats',
              icon: Icons.campaign_rounded,
              expand: true,
              onPressed: () async {
                if (title.text.trim().isEmpty || content.text.trim().isEmpty) return;
                await Api.postNotice(
                  title: title.text.trim(),
                  content: content.text.trim(),
                  category: category,
                  priority: priority,
                );
                if (context.mounted) Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );

    if (sent == true) {
      _reload();
      if (mounted) toast(context, 'Circular broadcast to every flat');
    }
  }

  Future<void> _setStatus(Map<String, dynamic> complaint, String status) async {
    try {
      await Api.setComplaintStatus(text(complaint['id']), status);
      if (!mounted) return;
      toast(context, 'Ticket moved to $status');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Update failed: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      kicker: 'RWA committee · Operations',
      title: 'Society control\nroom.',
      subtitle: 'Collection health, flats roster, complaint SLAs and notice broadcasts for the managing committee.',
      onBack: () => Navigator.of(context).pop(),
      accent: AppColors.emerald,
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
            onRetry: _reload,
            builder: (data) {
              final stats = data[0] as Map<String, dynamic>;
              final residents = data[1] as List<Map<String, dynamic>>;
              final invoices = data[2] as List<Map<String, dynamic>>;
              final complaints = data[3] as List<Map<String, dynamic>>;
              final staff = data[4] as List<Map<String, dynamic>>;

              final inv = (stats['invoices'] as Map?)?.cast<String, dynamic>() ?? const {};
              final comp = (stats['complaints'] as Map?)?.cast<String, dynamic>() ?? const {};
              final collected = number(inv['collected_amount']);
              final pending = number(inv['pending_amount']);
              final total = collected + pending;
              final ratio = total == 0 ? 0.0 : collected / total;

              final filtered = _query.isEmpty
                  ? residents
                  : residents
                      .where((r) =>
                          '${text(r['unit'])} ${text(r['owner_name'])} ${text(r['phone'])}'
                              .toLowerCase()
                              .contains(_query))
                      .toList();

              final openTickets = complaints.where((c) => text(c['status']).toLowerCase() != 'resolved').toList();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Panel(
                    accent: AppColors.emerald,
                    glow: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('COLLECTION HEALTH', style: AppText.kicker.copyWith(color: AppColors.emerald)),
                            ),
                            Pill('${inv['paid_count'] ?? 0} paid · ${inv['pending_count'] ?? 0} due', color: AppColors.amber),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(inr(collected), style: AppText.metric.copyWith(fontSize: 28, color: AppColors.emerald)),
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('of ${inr(total)} billed', style: AppText.bodySmall.copyWith(fontSize: 11)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Meter(value: ratio, colors: AppColors.mintGrad),
                        const SizedBox(height: 8),
                        Text(
                          '${(ratio * 100).toStringAsFixed(0)}% collected · ${inr(pending)} outstanding',
                          style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Flats',
                          value: '${residents.length}',
                          accent: AppColors.cyan,
                          icon: Icons.apartment_rounded,
                          caption: '${residents.where((r) => text(r['resident_type']) == 'Owner').length} owners',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Open tickets',
                          value: '${comp['open_count'] ?? openTickets.length}',
                          accent: AppColors.amber,
                          icon: Icons.build_rounded,
                          caption: '${comp['resolved_count'] ?? 0} resolved',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Visitors in',
                          value: '${stats['visitors_inside'] ?? 0}',
                          accent: AppColors.violet,
                          icon: Icons.door_front_door_rounded,
                          caption: 'Live at gate',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AppButton(
                    label: 'Broadcast a circular',
                    icon: Icons.campaign_rounded,
                    expand: true,
                    colors: AppColors.mintGrad,
                    onPressed: _broadcast,
                  ),
                  const SizedBox(height: 18),
                  Text('FLATS ROSTER · ${filtered.length}', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _search,
                    decoration: appField('Search flat, owner or phone', icon: Icons.search_rounded),
                  ),
                  const SizedBox(height: 10),
                  if (filtered.isEmpty) const EmptyNote('No flats match that search.'),
                  for (final r in filtered.take(30)) ...[
                    Panel(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.cyan.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: AppColors.cyan.withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              text(r['unit']),
                              style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.cyan, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(text(r['owner_name']), style: AppText.h3.copyWith(fontSize: 12.5)),
                                const SizedBox(height: 2),
                                Text(
                                  '${text(r['block'])} · ${text(r['resident_type'])} · ${text(r['parking_slot'])}',
                                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                          Text(text(r['phone']), style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                  ],
                  const SizedBox(height: 12),
                  Text('COMPLAINT SLA QUEUE', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (openTickets.isEmpty) const EmptyNote('No open tickets. Everything is clear.'),
                  for (final c in openTickets.take(10)) ...[
                    Panel(
                      padding: const EdgeInsets.all(12),
                      accent: text(c['priority']).toLowerCase() == 'high' ? AppColors.red : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(text(c['title']), style: AppText.h3.copyWith(fontSize: 12.5))),
                              Pill(text(c['status'], 'Open'), color: signalFor(text(c['status']))),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${text(c['unit'])} · ${text(c['category'])} · ${text(c['priority'])}',
                            style: AppText.bodySmall.copyWith(fontSize: 10.5),
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              AppButton(
                                label: 'In progress',
                                dense: true,
                                ghost: true,
                                onPressed: () => _setStatus(c, 'In Progress'),
                              ),
                              const SizedBox(width: 8),
                              AppButton(
                                label: 'Resolve',
                                dense: true,
                                colors: AppColors.mintGrad,
                                onPressed: () => _setStatus(c, 'Resolved'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 12),
                  Text('STAFF & VENDORS', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (staff.isEmpty) const EmptyNote('No staff records yet.'),
                  for (final s in staff.take(8)) ...[
                    Panel(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.engineering_rounded, size: 16, color: AppColors.emerald),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              '${text(s['name'])} · ${text(s['designation'] ?? s['role'], 'Staff')}',
                              style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.text),
                            ),
                          ),
                          Pill(text(s['status'], 'Active'), color: signalFor(text(s['status']))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                  ],
                  const SizedBox(height: 12),
                  Panel(
                    padding: const EdgeInsets.all(13),
                    child: Row(
                      children: [
                        const Icon(Icons.receipt_long_rounded, size: 16, color: AppColors.amber),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text('${invoices.length} invoices in the SQL ledger', style: AppText.bodySmall.copyWith(fontSize: 11.5)),
                        ),
                        AppButton(
                          label: 'Bulk generate',
                          dense: true,
                          ghost: true,
                          onPressed: () async {
                            try {
                              await Api.bulkGenerateInvoices();
                              if (!mounted) return;
                              toast(context, 'Quarterly invoices generated');
                              _reload();
                            } catch (e) {
                              if (!mounted) return;
                              toast(context, 'Generation failed: $e', error: true);
                            }
                          },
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
