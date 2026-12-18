import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../../widgets/copilot_card.dart';
import '../society_admin_screen.dart';

class OverviewTab extends StatelessWidget {
  const OverviewTab({super.key, required this.data, required this.onChanged, required this.onOpenTab});

  final AdminData data;
  final VoidCallback onChanged;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final active = data.activeAlerts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (active.isNotEmpty) ...[
          AlertStrip(
            title: 'Critical security incident · gatehouse dispatch',
            message: s(active.first, 'description', 'Security intrusion reported'),
            detail:
                '${s(active.first, 'alert_type', 'FORCED_ENTRY').replaceAll('_', ' ')} · ${s(active.first, 'location', 'Gate')} · reported by ${s(active.first, 'guard_name', 'guard')} (${prettyDateTime(s(active.first, 'created_at'))})',
            severity: s(active.first, 'severity', 'CRITICAL'),
            actions: [
              AppButton(
                label: 'Acknowledge & mark secured',
                icon: Icons.shield_rounded,
                gradient: AppGrad.rose,
                dense: true,
                onPressed: () async {
                  try {
                    await Api.resolveAlert(s(active.first, 'id'));
                    onChanged();
                    if (context.mounted) toastOk(context, 'Incident acknowledged and archived.');
                  } catch (err) {
                    if (context.mounted) toastErr(context, '$err');
                  }
                },
              ),
              GhostButton(label: 'Open security', icon: Icons.open_in_new_rounded, dense: true, color: AppColors.red, onPressed: () => onOpenTab(5)),
            ],
          ),
          const SizedBox(height: 16),
          const CopilotCard(),
          const SizedBox(height: 16),
        ],
        MetricGrid(
          columns: 2,
          children: [
            Metric(
              label: 'Maintenance collected',
              value: money(data.collected),
              sub: 'Collection efficiency ${data.efficiency.round()}% · pending ${compactMoney(data.pending)}',
              accent: AppColors.emerald,
              icon: Icons.account_balance_wallet_rounded,
            ),
            Metric(
              label: 'Flats & directory',
              value: '${data.flats} flats',
              sub: '${data.owners} owners · ${data.tenants} tenants · registry',
              accent: AppColors.cyan,
              icon: Icons.home_work_rounded,
            ),
            Metric(
              label: 'Helpdesk & SLA',
              value: '${data.openTickets} open',
              sub: '${data.inProgress} in progress · ${data.resolved} resolved this cycle',
              accent: AppColors.amber,
              icon: Icons.support_agent_rounded,
            ),
            Metric(
              label: 'Water reservoir IoT',
              value: '${data.waterAvg.round()}%',
              sub: '${data.pumps.where((p) => s(p, 'state') == 'RUNNING').length}/${data.pumps.length} pumps running · MQTT live',
              accent: AppColors.blue,
              icon: Icons.water_drop_rounded,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Glass(
          padding: const EdgeInsets.all(16),
          accent: AppColors.emerald,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('SOCIETY TREASURY', style: AppText.kicker.copyWith(color: AppColors.faint)),
                  const Spacer(),
                  Pill('${data.efficiency.round()}% collected', color: AppColors.emerald, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money(data.collected), style: AppText.metric.copyWith(fontSize: 28)),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('of ${money(data.billed)} billed', style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LevelBar(value: data.billed == 0 ? 0 : data.collected / data.billed, color: AppColors.emerald, showThreshold: false),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: KeyValue(label: 'Collected', value: money(data.collected), color: AppColors.emerald)),
                  const SizedBox(width: 12),
                  Expanded(child: KeyValue(label: 'Pending', value: money(data.pending), color: AppColors.amber)),
                ],
              ),
              Row(
                children: [
                  Expanded(child: KeyValue(label: 'Flats billed', value: '${data.invoices.length}')),
                  const SizedBox(width: 12),
                  Expanded(child: KeyValue(label: 'Paid invoices', value: '${data.invoices.where((i) => s(i, 'status') == 'Paid').length}')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Pending dues notice desk',
          kicker: 'Collection follow-up',
          subtitle: '${data.pendingInvoices.length} unit(s) overdue for the current cycle',
          trailing: GhostButton(label: 'Open ledger', dense: true, icon: Icons.arrow_forward_rounded, onPressed: () => onOpenTab(2)),
        ),
        if (data.pendingInvoices.isEmpty)
          const EmptyBlock(message: 'Every flat has settled this cycle.')
        else
          ...data.pendingInvoices.take(6).map((inv) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Glass(
                  padding: const EdgeInsets.all(12),
                  radius: AppRadius.md,
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: AppColors.amber.withValues(alpha: 0.3)),
                        ),
                        alignment: Alignment.center,
                        child: Text(s(inv, 'unit', '—'),
                            style: AppText.monoStyle.copyWith(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.amber)),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s(inv, 'resident_name', 'Resident'),
                                style: AppText.bodyStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                            Text('${s(inv, 'billing_period', 'Cycle')} · due ${prettyDate(s(inv, 'due_date'))}',
                                style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(money(numOf(inv, 'total_amount')),
                              style: AppText.monoStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                          const SizedBox(height: 4),
                          GhostButton(
                            label: 'Remind',
                            dense: true,
                            color: AppColors.amber,
                            icon: Icons.send_rounded,
                            onPressed: () => _remind(context, inv),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        const SizedBox(height: 18),
        const SectionTitle(title: 'Committee operations', kicker: 'One-tap actions', subtitle: 'Billing, broadcast, relay control and master consoles'),
        LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth > 620;
          final width = wide ? (constraints.maxWidth - 10) / 2 : constraints.maxWidth;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: width,
                child: ActionCard(
                  icon: Icons.receipt_long_rounded,
                  title: '1-click bulk monthly billing',
                  subtitle: 'Auto-generate maintenance invoices for every flat',
                  accent: AppColors.emerald,
                  onTap: () => _bulkBill(context),
                ),
              ),
              SizedBox(
                width: width,
                child: ActionCard(
                  icon: Icons.campaign_rounded,
                  title: 'Broadcast circular notice',
                  subtitle: 'Push an announcement to every resident portal',
                  accent: AppColors.violet,
                  onTap: () => onOpenTab(4),
                ),
              ),
              SizedBox(
                width: width,
                child: ActionCard(
                  icon: Icons.water_damage_rounded,
                  title: 'Toggle borewell motor relay',
                  subtitle: '${data.pumps.length} pumps · ${data.pumps.where((p) => s(p, 'state') == 'RUNNING').length} running now',
                  accent: AppColors.blue,
                  onTap: () => onOpenTab(7),
                ),
              ),
              SizedBox(
                width: width,
                child: ActionCard(
                  icon: Icons.flight_takeoff_rounded,
                  title: 'Autonomous drone hub',
                  subtitle: '${s(data.drone, 'callsign', 'Sentinel')} · ${numOf(data.drone, 'batteryPct').round()}% battery',
                  accent: AppColors.violet,
                  onTap: () => onOpenTab(8),
                ),
              ),
            ],
          );
        }),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Recent helpdesk tickets',
          kicker: 'SLA board',
          trailing: GhostButton(label: 'View all', dense: true, onPressed: () => onOpenTab(3)),
        ),
        ...data.complaints.take(4).map((c) => Padding(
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
                          Text(s(c, 'title', 'Ticket'), style: AppText.bodyStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                          Text('${s(c, 'unit', '—')} · ${s(c, 'category', 'General')} · ${prettyDate(s(c, 'created_at'))}',
                              style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                        ],
                      ),
                    ),
                    Pill(s(c, 'status', 'Open'), dense: true),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Security gate status',
          kicker: 'Live headcount',
          trailing: Pill('${data.visitorsInside} inside premises', color: AppColors.violet, dense: true),
        ),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              ...data.visitors.take(5).map((v) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: AppColors.violet.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Text(initials(s(v, 'visitor_name', 'V')),
                              style: AppText.monoStyle.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.violet)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s(v, 'visitor_name', 'Visitor'),
                                  style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.text)),
                              Text('${s(v, 'visitor_type', 'Guest')} → ${s(v, 'unit', '—')} · ${s(v, 'entry_gate', 'Gate')}',
                                  style: AppText.bodySmall.copyWith(fontSize: 10)),
                            ],
                          ),
                        ),
                        Pill(s(v, 'status', 'Inside'), color: s(v, 'status') == 'Inside' ? AppColors.violet : AppColors.emerald, dense: true),
                      ],
                    ),
                  )),
              const Divider(color: AppColors.lineSoft, height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text('${data.roster.where((g) => boolOf(g, 'is_online')).length}/${data.roster.length} guards on duty',
                        style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ),
                  GhostButton(label: 'Roster', dense: true, color: AppColors.cyan, onPressed: () => onOpenTab(6)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _bulkBill(BuildContext context) async {
    final now = DateTime.now();
    final period = '${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][now.month - 1]} ${now.year}';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHi,
        title: Text('Generate invoices for $period?', style: AppText.h3.copyWith(fontSize: 16)),
        content: Text(
          'One maintenance invoice per flat is written to the ledger for $period. Existing invoices for the period are skipped.',
          style: AppText.bodySmall.copyWith(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Generate', style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final result = await Api.bulkInvoices(period);
      onChanged();
      if (context.mounted) {
        toastOk(context, '${numOf(result, 'inserted_count').round()} invoices generated for $period.');
      }
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }

  Future<void> _remind(BuildContext context, dynamic invoice) async {
    final unit = s(invoice, 'unit', '—');
    final name = s(invoice, 'resident_name', 'Resident');
    final amount = money(numOf(invoice, 'total_amount'));
    final period = s(invoice, 'billing_period', 'current cycle');
    final message =
        'Dear $name, this is a gentle reminder from the RWA committee that the maintenance and utility dues for $period '
        'amounting to $amount for unit $unit are still pending. Kindly settle the balance from the resident portal or '
        'contact the estate office. — Managing Committee';

    await showAppSheet<void>(
      context,
      title: 'Reminder · unit $unit',
      subtitle: 'Copy and share on WhatsApp or SMS. The resident portal shows the same ledger entry.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceHi,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.line),
            ),
            child: Text(message, style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.55, color: AppColors.textSoft)),
          ),
          const SizedBox(height: 14),
          AppButton(
            label: 'Copy reminder',
            icon: Icons.copy_rounded,
            expand: true,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: message));
              Navigator.of(context).pop();
              toastOk(context, 'Reminder copied for $unit.');
            },
          ),
        ],
      ),
    );
  }
}
