import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class DuesTab extends StatefulWidget {
  const DuesTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  State<DuesTab> createState() => _DuesTabState();
}

class _DuesTabState extends State<DuesTab> {
  String _filter = 'ALL';

  @override
  Widget build(BuildContext context) {
    var invoices = widget.data.invoices;
    if (_filter == 'Paid') invoices = invoices.where((i) => s(i, 'status') == 'Paid').toList();
    if (_filter == 'Pending') invoices = invoices.where((i) => s(i, 'status') != 'Paid').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Maintenance invoices & utility ledger',
          kicker: 'Dues & maintenance',
          subtitle: 'Every invoice carries maintenance, electricity with DG backup and water with surcharge',
          trailing: GhostButton(
            label: 'Run invoices',
            icon: Icons.receipt_long_rounded,
            dense: true,
            color: AppColors.emerald,
            onPressed: () => _bulk(context),
          ),
        ),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Collected', value: money(widget.data.collected), accent: AppColors.emerald, icon: Icons.trending_up_rounded),
            Metric(label: 'Pending', value: money(widget.data.pending), accent: AppColors.amber, icon: Icons.hourglass_bottom_rounded),
            Metric(label: 'Efficiency', value: '${widget.data.efficiency.round()}%', accent: AppColors.cyan, icon: Icons.percent_rounded),
          ],
        ),
        const SizedBox(height: 14),
        ChipSelector(
          options: const ['ALL', 'Paid', 'Pending'],
          selected: _filter,
          onSelect: (v) => setState(() => _filter = v),
          accent: AppColors.emerald,
        ),
        const SizedBox(height: 14),
        if (invoices.isEmpty)
          const EmptyBlock(message: 'No invoice in this filter.')
        else
          ...invoices.map((inv) {
            final paid = s(inv, 'status') == 'Paid';
            final accent = paid ? AppColors.emerald : AppColors.amber;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(13),
                accent: accent,
                radius: AppRadius.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: accent.withValues(alpha: 0.3)),
                          ),
                          child: Text(s(inv, 'unit', '—'),
                              style: AppText.monoStyle.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: accent)),
                        ),
                        const SizedBox(width: 9),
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
                                style: AppText.monoStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.text)),
                            const SizedBox(height: 3),
                            Pill(s(inv, 'status', 'Pending'), color: accent, dense: true),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: KeyValue(label: 'Maintenance', value: money(numOf(inv, 'society_maintenance_amount')))),
                        Expanded(child: KeyValue(label: 'Electricity + DG', value: money(numOf(inv, 'electricity_dg_amount')))),
                        Expanded(child: KeyValue(label: 'Water', value: money(numOf(inv, 'water_utility_amount')))),
                      ],
                    ),
                    if (paid) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Paid via ${s(inv, 'payment_method', 'UPI')} · ${s(inv, 'transaction_id', '—')}',
                        style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.emerald),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          GhostButton(
                            label: 'Mark paid',
                            icon: Icons.check_rounded,
                            dense: true,
                            color: AppColors.emerald,
                            onPressed: () => _markPaid(context, inv),
                          ),
                          const SizedBox(width: 8),
                          GhostButton(
                            label: 'Copy reminder',
                            icon: Icons.copy_rounded,
                            dense: true,
                            color: AppColors.amber,
                            onPressed: () => _remind(context, inv),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _markPaid(BuildContext context, dynamic invoice) async {
    try {
      final result = await Api.payInvoice(s(invoice, 'id'), 'UPI');
      widget.onChanged();
      if (context.mounted) {
        toastOk(context, 'Marked paid · receipt ${s(result, 'receipt_hash', '')}');
      }
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }

  Future<void> _remind(BuildContext context, dynamic invoice) async {
    final text =
        'Reminder: unit ${s(invoice, 'unit')} has ${money(numOf(invoice, 'total_amount'))} pending for ${s(invoice, 'billing_period', 'the current cycle')}. '
        'Kindly settle from the resident portal. — Managing Committee';
    await showAppSheet<void>(
      context,
      title: 'Copy reminder message',
      subtitle: 'Share it on WhatsApp or SMS with the resident.',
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
            child: Text(text, style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5)),
          ),
          const SizedBox(height: 14),
          AppButton(
            label: 'Copy message',
            icon: Icons.copy_rounded,
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              toastOk(context, 'Reminder copied.');
            },
          ),
        ],
      ),
    );
  }

  Future<void> _bulk(BuildContext context) async {
    final controller = TextEditingController(text: 'May 2026');
    final ok = await showAppSheet<bool>(
      context,
      title: 'Bulk monthly maintenance billing',
      subtitle: 'Generates one invoice per flat for the selected billing period.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppField(label: 'Billing period', controller: controller, hint: 'May 2026'),
          const SizedBox(height: 16),
          AppButton(
            label: 'Generate invoices',
            icon: Icons.receipt_long_rounded,
            expand: true,
            onPressed: () async {
              try {
                await Api.bulkInvoices(controller.text.trim());
                if (context.mounted) Navigator.of(context).pop(true);
              } catch (err) {
                if (context.mounted) toastErr(context, '$err');
              }
            },
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.onChanged();
      toastOk(context, 'Invoices generated for ${controller.text.trim()}.');
    }
  }
}
