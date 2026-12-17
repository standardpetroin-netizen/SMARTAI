import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../../widgets/payment_sheet.dart';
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
        const _CollectionAccountCard(),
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

/// Where the money lands.
///
/// OWNER 17 Dec: "maintence will be paid to society so give a system to society admin to add
/// bank details or upi bar code". This is that system: the UPI id becomes the QR every
/// resident scans for the exact bill amount, and the bank block is shown under it.
class _CollectionAccountCard extends StatefulWidget {
  const _CollectionAccountCard();

  @override
  State<_CollectionAccountCard> createState() => _CollectionAccountCardState();
}

class _CollectionAccountCardState extends State<_CollectionAccountCard> {
  final _upi = TextEditingController();
  final _payee = TextEditingController();
  final _bank = TextEditingController();
  final _account = TextEditingController();
  final _ifsc = TextEditingController();
  final _note = TextEditingController();
  String _type = 'Current';
  bool _loading = true;
  bool _busy = false;
  bool _open = false;
  String _qrImage = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_upi, _payee, _bank, _account, _ifsc, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final acc = await Api.paymentAccount();
      if (!mounted) return;
      setState(() {
        _upi.text = s(acc, 'upi_id');
        _payee.text = s(acc, 'payee_name');
        _bank.text = s(acc, 'bank_name');
        _account.text = s(acc, 'account_no');
        _ifsc.text = s(acc, 'ifsc');
        _note.text = s(acc, 'note');
        _type = s(acc, 'account_type', 'Current');
        _qrImage = s(acc, 'qr_image');
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickQr() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 720, maxHeight: 720, imageQuality: 70);
      if (picked == null) return;
      final b64 = 'data:image/jpeg;base64,${base64Encode(await picked.readAsBytes())}';
      setState(() => _qrImage = b64);
    } catch (err) {
      if (mounted) toastErr(context, 'Could not read that image: $err');
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await Api.savePaymentAccount({
        'upi_id': _upi.text.trim(),
        'payee_name': _payee.text.trim(),
        'bank_name': _bank.text.trim(),
        'account_no': _account.text.trim(),
        'ifsc': _ifsc.text.trim(),
        'account_type': _type,
        'qr_image': _qrImage,
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      setState(() => _busy = false);
      toastOk(context, 'Collection account saved. Residents now pay to it.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toastErr(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = _upi.text.trim().isNotEmpty || _account.text.trim().isNotEmpty;
    return Glass(
      padding: const EdgeInsets.all(14),
      radius: AppRadius.md,
      accent: configured ? AppColors.emerald : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Icon(Icons.qr_code_2_rounded, size: 18, color: configured ? AppColors.emerald : AppColors.amber),
                const SizedBox(width: 8),
                Expanded(child: Text('Society collection account', style: AppText.h3.copyWith(fontSize: 14))),
                Pill(configured ? 'LIVE' : 'NOT SET', color: configured ? AppColors.emerald : AppColors.amber, dense: true),
                const SizedBox(width: 6),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            configured
                ? 'Residents pay into ${_upi.text.trim().isEmpty ? 'the bank account below' : _upi.text.trim()} and get a numbered receipt instantly.'
                : 'Add the society UPI id or bank account. Residents pay into it from the app and the receipt is generated at once.',
            style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5, color: AppColors.muted),
          ),
          if (_open) ...[
            const SizedBox(height: 12),
            const PaymentFlowDiagram(compact: true),
            const SizedBox(height: 12),
            TextField(controller: _upi, decoration: const InputDecoration(labelText: 'UPI id (VPA)', hintText: 'society@bank')),
            const SizedBox(height: 8),
            TextField(controller: _payee, decoration: const InputDecoration(labelText: 'Payee name', hintText: 'New York City Indore RWA')),
            const SizedBox(height: 8),
            TextField(controller: _bank, decoration: const InputDecoration(labelText: 'Bank name')),
            const SizedBox(height: 8),
            TextField(controller: _account, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Account number')),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: TextField(controller: _ifsc, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IFSC'))),
                const SizedBox(width: 8),
                SizedBox(
                  width: 116,
                  child: DropdownButtonFormField<String>(
                    initialValue: _type,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: const [
                      DropdownMenuItem(value: 'Current', child: Text('Current')),
                      DropdownMenuItem(value: 'Savings', child: Text('Savings')),
                    ],
                    onChanged: (v) => setState(() => _type = v ?? 'Current'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note shown to residents (optional)')),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    label: _qrImage.isEmpty ? 'Upload society QR' : 'Change QR image',
                    icon: Icons.image_rounded,
                    dense: true,
                    expand: true,
                    onPressed: _busy ? null : _pickQr,
                  ),
                ),
                if (_qrImage.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  GhostButton(
                    label: 'Clear',
                    icon: Icons.close_rounded,
                    dense: true,
                    onPressed: _busy ? null : () => setState(() => _qrImage = ''),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            AppButton(
              label: _busy ? 'Saving...' : 'Save collection account',
              icon: Icons.save_rounded,
              expand: true,
              onPressed: _busy || _loading ? null : _save,
            ),
          ],
        ],
      ),
    );
  }
}
