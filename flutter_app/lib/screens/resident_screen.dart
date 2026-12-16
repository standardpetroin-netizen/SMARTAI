import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class ResidentScreen extends StatefulWidget {
  const ResidentScreen({super.key});

  @override
  State<ResidentScreen> createState() => _ResidentScreenState();
}

class _ResidentScreenState extends State<ResidentScreen> {
  static const _unit = 'A-101';
  int _tab = 0;
  late Future<List<dynamic>> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([
      Api.invoices(),
      Api.complaints(),
      Api.notices(),
      Api.visitorInvites(),
    ]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  @override
  Widget build(BuildContext context) {
    const tabs = ['Bills', 'Helpdesk', 'Notices', 'Gate pass'];
    return AppShell(
      kicker: 'Resident terminal · Unit $_unit',
      title: 'My society,\nin my pocket.',
      subtitle: 'Maintenance dues, complaints, circulars and visitor passes for Palm Greens Residency RWA.',
      onBack: () => Navigator.of(context).pop(),
      accent: AppColors.cyan,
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
          _Segmented(tabs: tabs, index: _tab, onChanged: (i) => setState(() => _tab = i)),
          const SizedBox(height: 16),
          AsyncView<List<dynamic>>(
            future: _data,
            onRetry: _reload,
            builder: (data) {
              switch (_tab) {
                case 0:
                  return _BillsTab(invoices: data[0] as List<Map<String, dynamic>>, onChanged: _reload);
                case 1:
                  return _HelpdeskTab(complaints: data[1] as List<Map<String, dynamic>>, onChanged: _reload);
                case 2:
                  return _NoticesTab(notices: data[2] as List<Map<String, dynamic>>);
                default:
                  return _PassTab(invites: data[3] as List<Map<String, dynamic>>, onChanged: _reload);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.tabs, required this.index, required this.onChanged});
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    gradient: i == index ? const LinearGradient(colors: AppColors.cyanGrad) : null,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Center(
                    child: Text(
                      tabs[i],
                      style: AppText.bodySmall.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: i == index ? AppColors.ink : AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Bills ───────────────────────────────────────────────────────────────────
class _BillsTab extends StatefulWidget {
  const _BillsTab({required this.invoices, required this.onChanged});
  final List<Map<String, dynamic>> invoices;
  final VoidCallback onChanged;

  @override
  State<_BillsTab> createState() => _BillsTabState();
}

class _BillsTabState extends State<_BillsTab> {
  String? _paying;

  Future<void> _pay(Map<String, dynamic> invoice) async {
    setState(() => _paying = text(invoice['id']));
    try {
      await Api.payInvoice(text(invoice['id']));
      if (!mounted) return;
      toast(context, 'Payment recorded for ${text(invoice['billing_period'])}');
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Payment failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _paying = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.invoices.where((i) => text(i['unit']) == _ResidentScreenState._unit).toList();
    final list = mine.isEmpty ? widget.invoices : mine;
    final pending = list
        .where((i) => text(i['status']).toLowerCase() != 'paid')
        .fold<num>(0, (sum, i) => sum + number(i['total_amount']));
    final paid = list
        .where((i) => text(i['status']).toLowerCase() == 'paid')
        .fold<num>(0, (sum, i) => sum + number(i['total_amount']));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: 'Outstanding',
                value: inr(pending),
                accent: pending > 0 ? AppColors.amber : AppColors.emerald,
                icon: Icons.schedule_rounded,
                caption: '${list.where((i) => text(i['status']).toLowerCase() != 'paid').length} unpaid cycles',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'Cleared',
                value: inr(paid),
                accent: AppColors.emerald,
                icon: Icons.verified_rounded,
                caption: 'Receipts in SQL ledger',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('UTILITY LEDGER', style: AppText.kicker.copyWith(color: AppColors.muted)),
        const SizedBox(height: 10),
        if (list.isEmpty) const EmptyNote('No invoices raised for this unit yet.'),
        for (final invoice in list) ...[
          _InvoiceCard(
            invoice: invoice,
            busy: _paying == text(invoice['id']),
            onPay: () => _pay(invoice),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice, required this.busy, required this.onPay});
  final Map<String, dynamic> invoice;
  final bool busy;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final status = text(invoice['status'], 'Due');
    final isPaid = status.toLowerCase() == 'paid';
    final accent = isPaid ? AppColors.emerald : AppColors.amber;

    return Panel(
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text(invoice['billing_period'], 'Billing cycle'), style: AppText.h3.copyWith(fontSize: 14)),
                    const SizedBox(height: 3),
                    Text('${text(invoice['unit'])} · Due ${text(invoice['due_date'])}', style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Pill(status, color: accent, solid: isPaid),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(inr(number(invoice['total_amount'])), style: AppText.metric.copyWith(fontSize: 24)),
              const Spacer(),
              if (!isPaid)
                AppButton(
                  label: 'Pay with UPI',
                  icon: Icons.bolt_rounded,
                  busy: busy,
                  dense: true,
                  colors: AppColors.mintGrad,
                  onPressed: onPay,
                )
              else
                Text(
                  text(invoice['transaction_id'], 'Settled'),
                  style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Helpdesk ────────────────────────────────────────────────────────────────
class _HelpdeskTab extends StatelessWidget {
  const _HelpdeskTab({required this.complaints, required this.onChanged});
  final List<Map<String, dynamic>> complaints;
  final VoidCallback onChanged;

  Future<void> _raise(BuildContext context) async {
    final title = TextEditingController();
    final description = TextEditingController();
    String category = 'Electrical';
    String priority = 'Medium';

    final created = await showAppSheet<bool>(
      context: context,
      kicker: 'Raise a ticket',
      title: 'Log a maintenance issue',
      child: StatefulBuilder(
        builder: (context, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: title, decoration: appField('Issue title', hint: 'Lift 2 vibration at floor 6')),
            const SizedBox(height: 12),
            TextField(
              controller: description,
              maxLines: 3,
              decoration: appField('Describe the problem', hint: 'What should the technician check?'),
            ),
            const SizedBox(height: 14),
            Text('CATEGORY', style: AppText.kicker.copyWith(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in ['Electrical', 'Plumbing', 'Lift', 'Housekeeping', 'Security'])
                  GestureDetector(
                    onTap: () => setSheet(() => category = c),
                    child: Pill(c, color: category == c ? AppColors.cyan : AppColors.faint, solid: category == c),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('PRIORITY', style: AppText.kicker.copyWith(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final p in ['Low', 'Medium', 'High'])
                  GestureDetector(
                    onTap: () => setSheet(() => priority = p),
                    child: Pill(
                      p,
                      color: p == priority
                          ? (p == 'High' ? AppColors.red : p == 'Medium' ? AppColors.amber : AppColors.emerald)
                          : AppColors.faint,
                      solid: p == priority,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Submit ticket',
              icon: Icons.send_rounded,
              expand: true,
              onPressed: () async {
                if (title.text.trim().isEmpty) return;
                await Api.raiseComplaint(
                  title: title.text.trim(),
                  description: description.text.trim().isEmpty ? 'Reported from resident app' : description.text.trim(),
                  category: category,
                  priority: priority,
                  unit: _ResidentScreenState._unit,
                );
                if (context.mounted) Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      onChanged();
      if (context.mounted) toast(context, 'Ticket logged with SLA countdown');
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = complaints.where((c) => text(c['status']).toLowerCase() != 'resolved').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: 'Open tickets',
                value: '${open.length}',
                accent: AppColors.amber,
                icon: Icons.pending_actions_rounded,
                caption: 'SLA tracked by committee',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'Resolved',
                value: '${complaints.length - open.length}',
                accent: AppColors.emerald,
                icon: Icons.task_alt_rounded,
                caption: 'Verified with photos',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppButton(
          label: 'Raise new complaint',
          icon: Icons.add_rounded,
          expand: true,
          onPressed: () => _raise(context),
        ),
        const SizedBox(height: 18),
        Text('TICKET QUEUE', style: AppText.kicker.copyWith(color: AppColors.muted)),
        const SizedBox(height: 10),
        if (complaints.isEmpty) const EmptyNote('No complaints logged. Nice and quiet.'),
        for (final c in complaints.take(12)) ...[
          Panel(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(text(c['title']), style: AppText.h3.copyWith(fontSize: 13.5))),
                    Pill(text(c['status'], 'Open'), color: signalFor(text(c['status']))),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${text(c['unit'])} · ${text(c['category'])} · ${text(c['priority'])} priority',
                  style: AppText.bodySmall.copyWith(fontSize: 11),
                ),
                if (text(c['assigned_to'], '').isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Assigned to ${text(c['assigned_to'])}', style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.cyan)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ── Notices ─────────────────────────────────────────────────────────────────
class _NoticesTab extends StatelessWidget {
  const _NoticesTab({required this.notices});
  final List<Map<String, dynamic>> notices;

  @override
  Widget build(BuildContext context) {
    if (notices.isEmpty) return const EmptyNote('No circulars published yet.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('COMMITTEE CIRCULARS', style: AppText.kicker.copyWith(color: AppColors.muted)),
        const SizedBox(height: 10),
        for (final n in notices) ...[
          Panel(
            accent: text(n['priority']).toLowerCase() == 'high' ? AppColors.amber : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(text(n['title']), style: AppText.h3.copyWith(fontSize: 14))),
                    Pill(text(n['category'], 'General'), color: AppColors.cyan),
                  ],
                ),
                const SizedBox(height: 8),
                Text(text(n['content']), style: AppText.bodyStyle.copyWith(fontSize: 12.5)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('BY ${text(n['posted_by'], 'COMMITTEE').toUpperCase()}', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                    const Spacer(),
                    Text('VALID TILL ${text(n['valid_until'], '—')}', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

// ── Gate pass ───────────────────────────────────────────────────────────────
class _PassTab extends StatelessWidget {
  const _PassTab({required this.invites, required this.onChanged});
  final List<Map<String, dynamic>> invites;
  final VoidCallback onChanged;

  Future<void> _create(BuildContext context) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    String type = 'Guest';

    final created = await showAppSheet<bool>(
      context: context,
      kicker: '1-tap visitor pass',
      title: 'Pre-approve a visitor',
      child: StatefulBuilder(
        builder: (context, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: name, decoration: appField('Visitor name', hint: 'Karan Mehra', icon: Icons.person_outline_rounded)),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: appField('Visitor phone', hint: '+91 98xxx xxxxx', icon: Icons.call_outlined),
            ),
            const SizedBox(height: 14),
            Text('VISITOR TYPE', style: AppText.kicker.copyWith(color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in ['Guest', 'Delivery', 'Service / Technician', 'Cab'])
                  GestureDetector(
                    onTap: () => setSheet(() => type = t),
                    child: Pill(t, color: type == t ? AppColors.cyan : AppColors.faint, solid: type == t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Generate OTP pass',
              icon: Icons.qr_code_rounded,
              expand: true,
              onPressed: () async {
                if (name.text.trim().isEmpty) return;
                final invite = await Api.createInvite(
                  visitorName: name.text.trim(),
                  phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                  type: type,
                  unit: _ResidentScreenState._unit,
                );
                if (context.mounted) Navigator.of(context).pop(true);
                if (context.mounted) _showPass(context, invite);
              },
            ),
          ],
        ),
      ),
    );

    if (created == true) onChanged();
  }

  void _showPass(BuildContext context, Map<String, dynamic> invite) {
    final otp = text(invite['otp_code'], '----');
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Panel(
          accent: AppColors.cyan,
          glow: true,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('GATE PASS READY', style: AppText.kicker),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: QrImageView(
                  data: 'SMARTAI|${text(invite['id'])}|OTP:$otp|UNIT:${text(invite['unit'])}',
                  size: 160,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              Text(otp, style: AppText.metric.copyWith(fontSize: 34, letterSpacing: 6, color: AppColors.cyan)),
              const SizedBox(height: 4),
              Text('Show this at Gate 01', style: AppText.bodySmall),
              const SizedBox(height: 16),
              AppButton(label: 'Done', expand: true, onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          accent: AppColors.cyan,
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: AppColors.cyanGrad),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.qr_code_2_rounded, color: AppColors.ink, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Instant OTP clearance', style: AppText.h3.copyWith(fontSize: 13.5)),
                    Text('Guard verifies the code, barrier opens, entry is logged.', style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: 'New visitor pass',
          icon: Icons.add_rounded,
          expand: true,
          onPressed: () => _create(context),
        ),
        const SizedBox(height: 18),
        Text('MY PASSES', style: AppText.kicker.copyWith(color: AppColors.muted)),
        const SizedBox(height: 10),
        if (invites.isEmpty) const EmptyNote('No passes generated yet.'),
        for (final inv in invites.take(10)) ...[
          Panel(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text(inv['visitor_name']), style: AppText.h3.copyWith(fontSize: 13.5)),
                    const SizedBox(height: 3),
                    Text('${text(inv['visitor_type'])} · ${text(inv['valid_until'])}', style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ],
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(text(inv['otp_code'], '----'), style: AppText.monoStyle.copyWith(fontSize: 15, color: AppColors.cyan, letterSpacing: 2)),
                    const SizedBox(height: 4),
                    Pill(text(inv['status'], 'Pending'), color: signalFor(text(inv['status']))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
