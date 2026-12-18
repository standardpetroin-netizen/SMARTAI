import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The society's books, in the app.
///
/// OWNER 17 Dec 2026: "thik hai ye sb features add kro". The admin was typing every maintenance
/// bill by hand, nothing added a late fee, and money that landed in the society's bank account had
/// no way back to a flat. This tab runs the month, charges the late fee, shows the collection
/// report, opens one flat's ledger, receipts cash taken at the desk and matches a statement credit
/// to a flat - all against the same /api/books endpoints the website uses.
class BooksTab extends StatefulWidget {
  const BooksTab({super.key, required this.onChanged});

  final VoidCallback onChanged;

  @override
  State<BooksTab> createState() => _BooksTabState();
}

class _BooksTabState extends State<BooksTab> {
  final _period = TextEditingController();
  final _asOf = TextEditingController();
  final _unit = TextEditingController();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _ledgerUnit = TextEditingController();
  final _csv = TextEditingController();
  final _matchUnit = TextEditingController();

  Map<String, dynamic> _settings = const {};
  Map<String, dynamic> _report = const {};
  List<dynamic> _unmatched = const [];
  Map<String, dynamic>? _ledger;
  String _method = 'Cash';
  String _note = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _period.text = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _asOf.text = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _load();
  }

  @override
  void dispose() {
    for (final c in [_period, _asOf, _unit, _amount, _reference, _ledgerUnit, _matchUnit, _csv]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _gateway = {};
  List<dynamic> _gatewayOrders = [];

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        Api.booksSettings(),
        Api.booksReport(_period.text),
        Api.booksUnmatched(),
        Api.razorpayStatus(),
        Api.razorpayOrders(),
      ]);
      if (!mounted) return;
      setState(() {
        _settings = asMap(results[0]);
        _report = asMap(results[1]);
        _unmatched = asList(results[2]);
        _gateway = asMap(results[3]);
        _gatewayOrders = asList(results[4]);
      });
    } on ApiException catch (err) {
      if (mounted) toastErr(context, err.message);
    }
  }

  Future<void> _run(String what, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (err) {
      if (mounted) toastErr(context, err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Bulk enrolment: a 400-flat colony cannot be typed in one resident at a time.
  Future<void> _importCsv() => _run('import', () async {
        final csv = _csv.text.trim();
        if (csv.isEmpty) {
          toastErr(context, 'CSV paste karein (unit, name, phone, role, area)');
          return;
        }
        final out = asMap(await Api.booksImportResidents(csv));
        if (!mounted) return;
        toastOk(
          context,
          '${out['created']} residents banaye · ${out['skipped']} skip · colony code ${out['colony_code'] ?? ''}',
        );
        setState(() => _csv.text = '');
        await _load();
        widget.onChanged();
      });

  Future<void> _preview() => _run('preview', () async {
        final out = asMap(await Api.booksPreview(_period.text));
        if (!mounted) return;
        toastOk(context, '${out['created']} bills ready · ${out['skipped']} already there · ${money(out['total_billed'])}');
      });

  Future<void> _generate() => _run('run', () async {
        final out = asMap(await Api.booksRun(_period.text));
        if (!mounted) return;
        toastOk(context, '${out['created']} maintenance bills · ${money(out['total_billed'])}');
        await _load();
        widget.onChanged();
      });

  Future<void> _lateFee() => _run('late', () async {
        final out = asMap(await Api.booksLateFees(_asOf.text));
        if (!mounted) return;
        toastOk(context, 'Late fee on ${out['applied']} flats · ${money(out['total_fee'])}');
        await _load();
        widget.onChanged();
      });

  Future<void> _openLedger() => _run('ledger', () async {
        if (_ledgerUnit.text.trim().isEmpty) {
          toastErr(context, 'Type the flat first');
          return;
        }
        final out = asMap(await Api.booksLedger(_ledgerUnit.text.trim()));
        if (mounted) setState(() => _ledger = out);
      });

  Future<void> _capture() => _run('desk', () async {
        final amount = double.tryParse(_amount.text.trim()) ?? 0;
        if (_unit.text.trim().isEmpty || amount <= 0) {
          toastErr(context, 'Flat and a positive amount are needed');
          return;
        }
        final out = asMap(await Api.booksOfflinePayment(
          unit: _unit.text.trim(),
          amount: amount,
          method: _method,
          reference: _reference.text.trim(),
          note: _note,
        ));
        if (!mounted) return;
        final status = '${out['status']}';
        toastOk(
          context,
          status == 'MATCHED'
              ? 'Receipted · ${out['receipt_no']}'
              : 'Saved without a matching bill · ${money(out['leftover'])} kept as credit',
        );
        _unit.clear();
        _amount.clear();
        _reference.clear();
        _note = '';
        await _load();
        widget.onChanged();
      });

  Future<void> _match(String id) => _run(id, () async {
        if (_matchUnit.text.trim().isEmpty) {
          toastErr(context, 'Type the flat this money belongs to');
          return;
        }
        await Api.booksMatch(id, _matchUnit.text.trim());
        if (!mounted) return;
        toastOk(context, 'Matched and receipted');
        _matchUnit.clear();
        await _load();
        widget.onChanged();
      });

  @override
  Widget build(BuildContext context) {
    final billed = _report['billed'] ?? 0;
    final collected = _report['collected'] ?? 0;
    final outstanding = _report['outstanding'] ?? 0;
    final rate = _report['collection_rate'] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Billing run & books',
          kicker: 'Treasury',
          subtitle: 'Generate the month, charge the late fee, receipt the desk, match a bank credit',
          trailing: GhostButton(
            label: 'Refresh',
            icon: Icons.refresh_rounded,
            dense: true,
            onPressed: _load,
          ),
        ),
        // OWNER 18 Dec 2026: residents pay through Razorpay, so the treasury shows what the
        // gateway has actually taken and what is still held on the platform account for this colony.
        if (_gateway.isNotEmpty) ...[
          Glass(
            accent: AppColors.violet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt_rounded, size: 16, color: AppColors.violet),
                    const SizedBox(width: 6),
                    Text('Razorpay collections', style: AppText.h3.copyWith(fontSize: 14)),
                    const Spacer(),
                    Pill(
                      asMap(_gateway['platform'])['configured'] == true
                          ? '${asMap(_gateway['platform'])['mode']}'
                          : 'not set',
                      color: asMap(_gateway['platform'])['configured'] == true ? AppColors.emerald : AppColors.amber,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                KeyValue(
                  label: 'Resident money lands in',
                  value: asMap(_gateway['society'])['enabled'] == true ? 'colony account' : 'platform account',
                ),
                KeyValue(
                  label: 'Held for this colony',
                  value: money(asMap(_gateway['held_for_society'])['amount_inr'] ?? 0),
                ),
                if (_gatewayOrders.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ..._gatewayOrders.take(4).map((o) {
                    final order = asMap(o);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${order['label'] ?? ''}'.isEmpty ? '${order['purpose']}' : '${order['label']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodySmall.copyWith(fontSize: 11.5),
                            ),
                          ),
                          Text(money((order['amount_paise'] ?? 0) / 100),
                              style: AppText.monoStyle.copyWith(fontSize: 11.5, color: AppColors.text)),
                          const SizedBox(width: 8),
                          Pill('${order['status']}', dense: true),
                        ],
                      ),
                    );
                  }),
                ],
                Text(
                  'Keys and the colony account are set in the website panel under Razorpay & Collections.',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Billed', value: money(billed), accent: AppColors.cyan, icon: Icons.receipt_long_rounded),
            Metric(label: 'Collected', value: money(collected), accent: AppColors.emerald, icon: Icons.savings_rounded),
            Metric(label: 'Outstanding', value: money(outstanding), accent: AppColors.red, icon: Icons.warning_amber_rounded),
            Metric(label: 'Rate', value: '$rate%', accent: AppColors.violet, icon: Icons.percent_rounded),
            Metric(label: 'Bills', value: '${_report['bills'] ?? 0}', accent: AppColors.cyan, icon: Icons.list_alt_rounded),
            Metric(label: 'Defaulters', value: '${_report['defaulters'] ?? 0}', accent: AppColors.amber, icon: Icons.person_off_rounded),
          ],
        ),
        const SizedBox(height: 14),
        Glass(
          accent: AppColors.cyan,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Monthly maintenance run', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(
                'One bill per occupied flat at ${_settings['rate_per_sqft'] ?? 2.5}/sqft (or fixed ${money(_settings['fixed_maintenance'] ?? 2400)}). Running the same month twice adds nothing.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 10),
              AppField(label: 'Period', controller: _period, hint: '2026-12', mono: true),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: GhostButton(
                      label: 'Preview',
                      icon: Icons.search_rounded,
                      dense: true,
                      onPressed: _busy ? null : _preview,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton(
                      label: _busy ? 'Working…' : 'Generate bills',
                      icon: Icons.play_arrow_rounded,
                      dense: true,
                      busy: _busy,
                      onPressed: _busy ? null : _generate,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.amber,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Late fee on defaulters', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(
                '${_settings['late_fee_percent'] ?? 1.5}% per month after ${_settings['grace_days'] ?? 10} grace days, as its own payable line so the resident can pay it.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 10),
              AppField(label: 'Calculate as on', controller: _asOf, hint: '2026-12-31', mono: true),
              const SizedBox(height: 10),
              GhostButton(
                label: 'Apply late fee',
                icon: Icons.timer_rounded,
                dense: true,
                color: AppColors.amber,
                onPressed: _busy ? null : _lateFee,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Onboarding: one CSV instead of 200 visits to the flats screen.
        Glass(
          accent: AppColors.violet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Bulk onboarding (CSV)', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(
                'Header optional: unit, block, name, role, phone, email, parking, area. Har resident ko apna login ID aur PIN milta hai.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 10),
              AppField(
                label: 'CSV paste karein',
                controller: _csv,
                hint: 'B-402, A, Ramesh Verma, owner, 9876543210, 1200',
                maxLines: 4,
                mono: true,
              ),
              const SizedBox(height: 10),
              GhostButton(
                label: 'Import karein',
                icon: Icons.upload_file_outlined,
                dense: true,
                color: AppColors.violet,
                onPressed: _busy ? null : _importCsv,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.emerald,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Cash / cheque at the desk', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(
                'Settles that flat\'s oldest pending bills and mints a receipt. Leftover stays as credit, never lost.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 10),
              AppField(label: 'Flat', controller: _unit, hint: 'B-402'),
              const SizedBox(height: 8),
              AppField(label: 'Amount', controller: _amount, hint: '2500', keyboard: TextInputType.number),
              const SizedBox(height: 8),
              ChipSelector(
                options: const ['Cash', 'Cheque', 'UPI', 'NEFT', 'Card'],
                selected: _method,
                onSelect: (v) => setState(() => _method = v),
                accent: AppColors.emerald,
              ),
              const SizedBox(height: 8),
              AppField(label: 'Reference (cheque no / UTR)', controller: _reference, hint: 'optional'),
              const SizedBox(height: 10),
              AppButton(
                label: 'Record and receipt',
                icon: Icons.receipt_rounded,
                dense: true,
                gradient: AppGrad.mint,
                onPressed: _busy ? null : _capture,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.violet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Flat ledger', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 8),
              AppField(label: 'Flat', controller: _ledgerUnit, hint: 'B-402'),
              const SizedBox(height: 8),
              GhostButton(
                label: 'Open ledger',
                icon: Icons.menu_book_rounded,
                dense: true,
                color: AppColors.violet,
                onPressed: _busy ? null : _openLedger,
              ),
              if (_ledger != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_ledger!['unit']} · ${asMap(_ledger!['resident'])['name'] ?? ''}',
                        style: AppText.h3.copyWith(fontSize: 12.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Pill(
                      '${money(_ledger!['outstanding'])} due',
                      color: (_ledger!['outstanding'] as num? ?? 0) > 0 ? AppColors.red : AppColors.emerald,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...asList(_ledger!['bills']).take(8).map((b) {
                  final bill = asMap(b);
                  final paid = '${bill['status']}'.toLowerCase() == 'paid';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${bill['label']} ${bill['reference']}',
                            style: AppText.bodySmall.copyWith(fontSize: 10.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(money(bill['amount']), style: AppText.monoStyle.copyWith(fontSize: 10.5)),
                        const SizedBox(width: 6),
                        Pill('${bill['status']}', color: paid ? AppColors.emerald : AppColors.amber, dense: true),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.blue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Money waiting to be matched', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(
                'A UPI credit the bank app shows but no flat claimed. Type the flat and match it.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 8),
              AppField(label: 'Flat for the first line', controller: _matchUnit, hint: 'B-402'),
              const SizedBox(height: 8),
              if (_unmatched.isEmpty)
                Text('Nothing waiting. Every credit is accounted for.', style: AppText.bodySmall.copyWith(fontSize: 11))
              else
                ..._unmatched.take(6).map((u) {
                  final pay = asMap(u);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${money(pay['amount'])} · ${pay['paid_on']}',
                                style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.text),
                              ),
                              Text(
                                '${pay['narration'] ?? pay['reference'] ?? ''}',
                                style: AppText.bodySmall.copyWith(fontSize: 10),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        GhostButton(
                          label: 'Match',
                          dense: true,
                          color: AppColors.cyan,
                          onPressed: _busy ? null : () => _match('${pay['id']}'),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}
