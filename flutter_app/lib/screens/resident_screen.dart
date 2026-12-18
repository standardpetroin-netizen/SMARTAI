import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api_service.dart';
import 'resident/resident_ops_tab.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/alarm_siren.dart';
import '../widgets/kit.dart';
import 'resident/delivery_gate_card.dart';
import 'resident/phone_alerts_card.dart';
import '../widgets/payment_sheet.dart';

class ResidentScreen extends StatefulWidget {
  const ResidentScreen({super.key});

  @override
  State<ResidentScreen> createState() => _ResidentScreenState();
}

class _ResidentScreenState extends State<ResidentScreen> {
  static const _tabs = ['Bills', 'Gate & Deliveries', 'Notices', 'Tickets', 'Amenities', 'My Flat'];

  int _tab = 0;
  // OWNER 17 Dec: a resident token is bound to ONE flat, so the portal opens on that flat
  // and cannot be pointed at a neighbour's. An admin still picks any flat to inspect.
  String _unit = ColonySession.unit.isNotEmpty ? ColonySession.unit : 'B-402';

  bool get _unitLocked => ColonySession.isResident && ColonySession.unit.isNotEmpty;

  /// A resident who tapped "Later" at join time still has to link their flat before the
  /// portal can read anything (the server answers FLAT_BIND_REQUIRED until then).
  bool get _needsBind => ColonySession.isResident && ColonySession.unit.isEmpty;
  late Future<_ResidentData> _future = _load();

  Future<_ResidentData> _load() async {
    final results = await Future.wait([
      Api.society(),
      Api.residents(),
      Api.invoices(),
      Api.invites(),
      Api.deliveries(),
      Api.notices(),
      Api.complaints(),
      Api.bookings(),
      Api.notifications(limit: 12),
    ]);
    return _ResidentData(
      society: asMap(results[0]),
      residents: asList(results[1]),
      invoices: asList(results[2]),
      invites: asList(results[3]),
      deliveries: asList(results[4]),
      notices: asList(results[5]),
      complaints: asList(results[6]),
      bookings: asList(results[7]),
      feed: asMap(results[8]),
    );
  }

  void _refresh() => setState(() => _future = _load());

  String get _residentName {
    for (final r in _lastData?.residents ?? const []) {
      if (s(r, 'unit') == _unit) return s(r, 'owner_name', 'Resident');
    }
    return 'Resident';
  }

  _ResidentData? _lastData;

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'term.resident.kicker'.tr,
      title: L10n.t('term.resident.title', vars: {'unit': _unit}),
      subtitle: 'term.resident.subtitle'.tr,
      onBack: () => Navigator.of(context).pop(),
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.muted),
          tooltip: 'Sync ledger',
        ),
      ],
      headerExtra: AsyncView<_ResidentData>(
        future: _future,
        onRetry: _refresh,
        loading: const SizedBox.shrink(),
        builder: (context, data) {
          _lastData = data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_needsBind) ...[
                _BindFlatBanner(onLinked: () => setState(() { _unit = ColonySession.unit.isNotEmpty ? ColonySession.unit : _unit; _future = _load(); })),
                const SizedBox(height: 12),
              ],
              _ResidentHeader(
                data: data,
                unit: _unit,
                residentName: _residentName,
                onUnitChanged: _unitLocked ? null : (u) => setState(() => _unit = u),
              ),
              const SizedBox(height: 14),
              _AlarmFeed(feed: data.feed),
            ],
          );
        },
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AlarmSirenBar(by: ColonySession.unit.isNotEmpty ? ColonySession.unit : ''),
          _TabBar(
            tabs: _tabs,
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
            counts: {
              1: (_lastData?.invites.where((i) => s(i, 'unit') == _unit && s(i, 'status') != 'Admitted').length ?? 0) +
                  (_lastData?.deliveries.where((d) => s(d, 'unit') == _unit).length ?? 0),
              2: _lastData?.notices.length ?? 0,
              3: _lastData?.complaints.where((c) => s(c, 'unit') == _unit).length ?? 0,
            },
          ),
          const SizedBox(height: 16),
          AsyncView<_ResidentData>(
            future: _future,
            onRetry: _refresh,
            builder: (context, data) {
              switch (_tab) {
                case 0:
                  return _BillsTab(
                    data: data,
                    unit: _unit,
                    residentName: _residentName,
                    onChanged: _refresh,
                  );
                case 1:
                  return _GateTab(data: data, unit: _unit, residentName: _residentName, onChanged: _refresh);
                case 2:
                  return _NoticesTab(notices: data.notices);
                case 3:
                  return _TicketsTab(data: data, unit: _unit, residentName: _residentName, onChanged: _refresh);
                case 4:
                  return _AmenitiesTab(data: data, unit: _unit, residentName: _residentName, onChanged: _refresh);
                default:
                  return ResidentOpsTab(
                    unit: _unit,
                    residentName: _residentName,
                    onChanged: _refresh,
                  );
              }
            },
          ),
        ],
      ),
    );
  }
}

class _ResidentData {
  _ResidentData({
    required this.society,
    required this.residents,
    required this.invoices,
    required this.invites,
    required this.deliveries,
    required this.notices,
    required this.complaints,
    required this.bookings,
    required this.feed,
  });

  final Map<String, dynamic> society;
  final List<dynamic> residents;
  final List<dynamic> invoices;
  final List<dynamic> invites;
  final List<dynamic> deliveries;
  final List<dynamic> notices;
  final List<dynamic> complaints;
  final List<dynamic> bookings;
  final Map<String, dynamic> feed;

  List<dynamic> get units => residents.map((r) => s(r, 'unit')).where((u) => u.isNotEmpty).toList();
}

/// Shown while a resident has not linked their flat yet.
class _BindFlatBanner extends StatelessWidget {
  const _BindFlatBanner({required this.onLinked});
  final VoidCallback onLinked;

  Future<void> _link(BuildContext context) async {
    final unitCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text('gate.link_title'.tr),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('gate.link_sub'.tr, style: AppText.bodyStyle.copyWith(color: AppColors.muted)),
              const SizedBox(height: 12),
              TextField(controller: unitCtrl, decoration: InputDecoration(labelText: 'gate.link_unit'.tr)),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'gate.link_phone'.tr),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!, style: const TextStyle(color: AppColors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.of(ctx).pop(), child: Text('gate.link_skip'.tr)),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      setLocal(() { busy = true; err = null; });
                      try {
                        final res = await Api.bindResidentFlat(unitCtrl.text.trim(), phoneCtrl.text.trim());
                        await ColonySession.bindUnit('${res['unit'] ?? ''}'.toUpperCase(), '${res['token'] ?? ''}');
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        onLinked();
                      } on ApiException catch (e) {
                        setLocal(() { busy = false; err = e.message; });
                      }
                    },
              child: Text('gate.link_save'.tr),
            ),
          ],
        ),
      ),
    );
    unitCtrl.dispose();
    phoneCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.link_rounded, size: 18, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text('gate.link_sub'.tr, style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.muted)),
          ),
          const SizedBox(width: 8),
          GhostButton(
            label: 'gate.link_save'.tr,
            icon: Icons.link_rounded,
            color: AppColors.amber,
            dense: true,
            onPressed: () => _link(context),
          ),
        ],
      ),
    );
  }
}

/* ===========================================================================
   Every bill of this flat, whatever its kind
   =========================================================================== */

class _AllBillsCard extends StatefulWidget {
  const _AllBillsCard({required this.unit, required this.onChanged});
  final String unit;
  final VoidCallback onChanged;

  @override
  State<_AllBillsCard> createState() => _AllBillsCardState();
}

class _AllBillsCardState extends State<_AllBillsCard> {
  late Future<Map<String, dynamic>> _future = Api.bills(unit: widget.unit);
  String? _paying;

  Future<void> _pay(Map<String, dynamic> bill) async {
    await showAppSheet<void>(
      context,
      title: 'Pay ${s(bill, 'label', s(bill, 'bill_type'))}',
      subtitle: 'Money goes straight to the society account. The receipt is generated instantly.',
      child: PayBillSheet(
        bill: bill,
        unit: widget.unit,
        onPaid: (_) {
          if (!mounted) return;
          setState(() => _future = Api.bills(unit: widget.unit));
          widget.onChanged();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Glass(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2));
        }
        final rows = asList(asMap(snap.data)['bills']);
        if (rows.isEmpty) {
          return const EmptyBlock(message: 'No bill raised for this flat yet.');
        }
        final pending = rows.where((b) => s(b, 'status') != 'Paid').length;
        return Glass(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, size: 16, color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('All bills', style: AppText.h3.copyWith(fontSize: 15)),
                  ),
                  Pill('$pending pending', color: pending > 0 ? AppColors.amber : AppColors.emerald, dense: true),
                ],
              ),
              const SizedBox(height: 12),
              ...rows.map((b) {
                final bill = asMap(b);
                final type = s(bill, 'bill_type');
                final paid = s(bill, 'status') == 'Paid';
                final id = s(bill, 'id');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Icon(billIcon(type), size: 17, color: paid ? AppColors.muted : billColor(type)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s(bill, 'label', type), style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              '${compactMoney(numOf(bill, 'amount'))}${s(bill, 'due_date').isEmpty ? '' : ' · due ${s(bill, 'due_date')}'}',
                              style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      if (paid)
                        const Pill('Paid', color: AppColors.emerald, dense: true)
                      else
                        GhostButton(
                          label: _paying == id ? '...' : 'Pay',
                          icon: Icons.bolt_rounded,
                          color: AppColors.cyan,
                          dense: true,
                          onPressed: _paying == null ? () => _pay(bill) : null,
                        ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

/// The paid invoices of this flat: every payment the resident made, with its receipt.
class _ReceiptsCard extends StatefulWidget {
  const _ReceiptsCard({required this.unit});

  final String unit;

  @override
  State<_ReceiptsCard> createState() => _ReceiptsCardState();
}

class _ReceiptsCardState extends State<_ReceiptsCard> {
  late Future<List<dynamic>> _future = Api.receipts();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      future: _future,
      builder: (context, snap) {
        final rows = snap.data ?? const [];
        if (snap.connectionState == ConnectionState.waiting) {
          return const Glass(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2));
        }
        if (rows.isEmpty) {
          return const SizedBox.shrink();
        }
        final total = rows.fold<num>(0, (sum, r) => sum + numOf(asMap(r), 'amount', 0));
        return Glass(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_rounded, size: 16, color: AppColors.emerald),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Paid invoices', style: AppText.h3.copyWith(fontSize: 15))),
                  Pill('${rows.length} · ${compactMoney(total)}', color: AppColors.emerald, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              ...rows.take(8).map((r) {
                final receipt = asMap(r);
                final type = s(receipt, 'bill_type');
                return InkWell(
                  onTap: () => showReceiptSheet(context, receipt),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            color: billColor(type).withValues(alpha: 0.14),
                          ),
                          child: Icon(billIcon(type), size: 15, color: billColor(type)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s(receipt, 'bill_label', type),
                                  style: AppText.bodyStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              Text(
                                '${s(receipt, 'receipt_no')} · ${s(receipt, 'method', 'UPI')}',
                                style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                        Text(compactMoney(numOf(receipt, 'amount', 0)),
                            style: AppText.monoStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => downloadInvoice(context, receiptNo: s(receipt, 'receipt_no')),
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.download_rounded, size: 16, color: AppColors.cyan),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.muted),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class _ResidentHeader extends StatelessWidget {
  const _ResidentHeader({
    required this.data,
    required this.unit,
    required this.residentName,
    required this.onUnitChanged,
  });

  final _ResidentData data;
  final String unit;
  final String residentName;
  /// Null when this device is locked to its own flat (a resident's token).
  final ValueChanged<String>? onUnitChanged;

  @override
  Widget build(BuildContext context) {
    final units = data.units.isEmpty ? [unit] : data.units;
    return Glass(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: AppGrad.of(AppGrad.cyan),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: AppShadow.glow(AppColors.cyan, blur: 18, opacity: 0.35),
                ),
                alignment: Alignment.center,
                child: Text(
                  s(data.society, 'logo_emblem', 'PG'),
                  style: AppText.monoStyle.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: const Color(0xFF04121A)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s(data.society, 'name', 'Palm Greens Residency RWA'),
                      style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w800, color: AppColors.text, fontSize: 13.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$residentName · ${s(data.society, 'city', 'Bengaluru, Karnataka')}',
                      style: AppText.bodySmall.copyWith(fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Pill('LIVE', color: AppColors.emerald, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text('FLAT', style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint)),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHi,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: units.contains(unit) ? unit : units.first,
                      isExpanded: true,
                      dropdownColor: AppColors.surfaceHi,
                      icon: const Icon(Icons.expand_more_rounded, size: 18, color: AppColors.muted),
                      style: AppText.bodyStyle.copyWith(color: AppColors.text, fontSize: 13),
                      items: units
                          .map<DropdownMenuItem<String>>((u) => DropdownMenuItem<String>(
                                value: u,
                                child: Text('Unit $u', style: AppText.bodyStyle.copyWith(fontSize: 13, color: AppColors.text)),
                              ))
                          .toList(),
                      // A resident's dropdown is read-only: the token already names the flat.
                      onChanged: onUnitChanged == null
                          ? null
                          : (v) {
                              if (v != null) onUnitChanged!(v);
                            },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tabs, required this.index, required this.onChanged, this.counts = const {}});

  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;
  final Map<int, int> counts;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final active = i == index;
          final count = counts[i] ?? 0;
          return GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: active ? AppGrad.of(AppGrad.cyan, opacity: 0.18) : null,
                color: active ? null : AppColors.surface.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: active ? AppColors.cyan.withValues(alpha: 0.55) : AppColors.line),
              ),
              child: Row(
                children: [
                  Text(
                    tabs[i],
                    style: AppText.bodySmall.copyWith(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                      color: active ? AppColors.cyan : AppColors.muted,
                    ),
                  ),
                  if (count > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: AppColors.cyan.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                      child: Text('$count', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.cyan, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/* ===========================================================================
   Bills
   =========================================================================== */

class _BillsTab extends StatelessWidget {
  const _BillsTab({required this.data, required this.unit, required this.residentName, required this.onChanged});

  final _ResidentData data;
  final String unit;
  final String residentName;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final invoices = data.invoices.where((i) => s(i, 'unit') == unit).toList();
    if (invoices.isEmpty) {
      return const EmptyBlock(message: 'No utility invoice raised for this unit yet.');
    }
    final current = invoices.first;
    final pending = invoices.where((i) => s(i, 'status') != 'Paid').toList();
    final due = pending.isNotEmpty ? pending.first : current;
    final isPaid = s(current, 'status') == 'Paid';

    final maintenance = numOf(current, 'society_maintenance_amount');
    final electricity = numOf(current, 'electricity_dg_amount');
    final water = numOf(current, 'water_utility_amount');
    final total = numOf(current, 'total_amount');
    final sqft = 1450;
    final rate = maintenance > 0 ? (maintenance / sqft) : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // OWNER 17 Dec: "housing tax, gas bill, electricity bill, water bill, maintenance, fastag,
        // challan tk apne app se bhar paayenge" - every kind of bill for this flat, one list.
        _AllBillsCard(unit: unit, onChanged: onChanged),
        const SizedBox(height: 12),
        _ReceiptsCard(unit: unit),
        const SizedBox(height: 14),
        Glass(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MULTI-UTILITY LEDGER', style: AppText.kicker.copyWith(color: AppColors.faint)),
                    const SizedBox(height: 6),
                    Text('Current dues & utility breakdown', style: AppText.h3.copyWith(fontSize: 16)),
                    const SizedBox(height: 6),
                    Text(
                      'Cycle ${s(current, 'billing_period', 'May 2026')} · Due ${prettyDate(s(current, 'due_date'))}',
                      style: AppText.bodySmall.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Pill(s(current, 'status', 'Pending')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _UtilityCard(
          title: 'Society Maintenance',
          amount: maintenance,
          accent: AppColors.cyan,
          icon: Icons.apartment_rounded,
          lines: [
            '$sqft sq ft @ ₹${rate.toStringAsFixed(2)}/sq ft',
            'CAM, lifts, security & common facilities',
          ],
        ),
        const SizedBox(height: 10),
        _UtilityCard(
          title: 'Electricity & DG Power',
          amount: electricity,
          accent: AppColors.amber,
          icon: Icons.bolt_rounded,
          lines: const [
            'Grid consumption + diesel generator backup',
            'Sub-metered per flat, billed monthly',
          ],
        ),
        const SizedBox(height: 10),
        _UtilityCard(
          title: 'Water Utility & Surcharge',
          amount: water,
          accent: AppColors.blue,
          icon: Icons.water_drop_rounded,
          lines: const [
            'Metered consumption from sump + overhead tanks',
            'Surcharge applies above the free slab',
          ],
        ),
        const SizedBox(height: 14),
        Glass(
          padding: const EdgeInsets.all(16),
          accent: isPaid ? AppColors.emerald : AppColors.cyan,
          glow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('TOTAL CONSOLIDATED BALANCE', style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint)),
                  const Spacer(),
                  Pill(isPaid ? 'Settled' : 'Due ${prettyDate(s(due, 'due_date'))}', dense: true),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money(total), style: AppText.metric.copyWith(fontSize: 30)),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      isPaid ? 'paid via ${s(current, 'payment_method', 'UPI')}' : 'payable now',
                      style: AppText.bodySmall.copyWith(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Includes society maintenance, sub-metered electricity with DG backup and water utility with surcharge.',
                style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45),
              ),
              if (isPaid) ...[
                const SizedBox(height: 10),
                KeyValue(label: 'Transaction', value: s(current, 'transaction_id', '—')),
                KeyValue(label: 'Receipt hash', value: s(current, 'receipt_hash', '—')),
              ],
              const SizedBox(height: 14),
              if (!isPaid)
                AppButton(
                  label: 'Pay balance ${money(total)}',
                  icon: Icons.account_balance_wallet_rounded,
                  expand: true,
                  onPressed: () => _openPaySheet(context, s(due, 'id'), total),
                )
              else
                GhostButton(
                  label: 'Download receipt',
                  icon: Icons.receipt_long_rounded,
                  expand: true,
                  color: AppColors.emerald,
                  onPressed: () => toastOk(context, 'Receipt ${s(current, 'receipt_hash', '')} is recorded in the ledger.'),
                ),
            ],
          ),
        ),
        if (invoices.length > 1) ...[
          const SizedBox(height: 18),
          const SectionTitle(title: 'Invoice history', kicker: 'Ledger'),
          ...invoices.skip(1).map((inv) => Padding(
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
                            Text('${s(inv, 'billing_period', '—')} · ${money(numOf(inv, 'total_amount'))}',
                                style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                            Text('Due ${prettyDate(s(inv, 'due_date'))}', style: AppText.bodySmall.copyWith(fontSize: 11)),
                          ],
                        ),
                      ),
                      Pill(s(inv, 'status', 'Pending'), dense: true),
                    ],
                  ),
                ),
              )),
        ],
      ],
    );
  }

  Future<void> _openPaySheet(BuildContext context, String invoiceId, num amount) async {
    final method = await showAppSheet<String>(
      context,
      title: 'Settle society invoices',
      subtitle: 'Choose a payment rail. The receipt hash is written back to the ledger instantly.',
      child: Column(
        children: [
          _MethodTile(
            icon: Icons.qr_code_2_rounded,
            label: 'UPI · GPay / PhonePe / Paytm',
            onTap: () => Navigator.of(context).pop('UPI'),
          ),
          const SizedBox(height: 9),
          _MethodTile(
            icon: Icons.credit_card_rounded,
            label: 'Credit / Debit card',
            onTap: () => Navigator.of(context).pop('Credit Card'),
          ),
          const SizedBox(height: 9),
          _MethodTile(
            icon: Icons.account_balance_rounded,
            label: 'Net banking',
            onTap: () => Navigator.of(context).pop('Net Banking'),
          ),
          const SizedBox(height: 14),
          Text(
            'Payable ${money(amount)} · settled against invoice $invoiceId',
            style: AppText.bodySmall.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
    if (method == null || !context.mounted) return;

    try {
      final result = await Api.payInvoice(invoiceId, method);
      if (!context.mounted) return;
      onChanged();
      await showAppSheet<void>(
        context,
        title: 'Payment recorded',
        subtitle: 'The society ledger is updated. Show this receipt at the estate office if needed.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_rounded, size: 20, color: AppColors.emerald),
                const SizedBox(width: 8),
                Text(money(amount), style: AppText.metric.copyWith(fontSize: 24)),
              ],
            ),
            const SizedBox(height: 12),
            KeyValue(label: 'Method', value: method),
            KeyValue(label: 'Transaction', value: s(result, 'transaction_id', '—')),
            KeyValue(label: 'Receipt hash', value: s(result, 'receipt_hash', '—')),
            const SizedBox(height: 14),
            AppButton(label: 'Done', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
    } catch (err) {
      if (context.mounted) toastErr(context, 'Payment failed: $err');
    }
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: AppColors.surfaceHi,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.cyan),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: AppText.bodyStyle.copyWith(color: AppColors.text, fontSize: 13))),
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}

class _UtilityCard extends StatelessWidget {
  const _UtilityCard({
    required this.title,
    required this.amount,
    required this.accent,
    required this.icon,
    required this.lines,
  });

  final String title;
  final num amount;
  final Color accent;
  final IconData icon;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: accent,
      radius: AppRadius.md,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: accent.withValues(alpha: 0.3)),
            ),
            child: Icon(icon, size: 17, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title, style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    ),
                    Text(money(amount), style: AppText.monoStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w800, color: accent)),
                  ],
                ),
                const SizedBox(height: 5),
                ...lines.map((l) => Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(l, style: AppText.bodySmall.copyWith(fontSize: 10.5, height: 1.4)),
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/* ===========================================================================
   Gate & deliveries
   =========================================================================== */

class _GateTab extends StatelessWidget {
  const _GateTab({required this.data, required this.unit, required this.residentName, required this.onChanged});

  final _ResidentData data;
  final String unit;
  final String residentName;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final invites = data.invites.where((i) => s(i, 'unit') == unit).toList();
    final couriers = data.deliveries.where((d) => s(d, 'unit') == unit).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Glass(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.door_front_door_rounded, size: 18, color: AppColors.emerald),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Visitor ko 4-digit OTP share karein. Guard gate terminal par OTP verify karke barrier kholega.',
                  style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            GhostButton(
              label: 'Generate visitor pass',
              icon: Icons.person_add_alt_1_rounded,
              color: AppColors.cyan,
              dense: true,
              onPressed: () => _generatePass(context),
            ),
            const SizedBox(width: 8),
            GhostButton(
              label: 'Pre-approve courier',
              icon: Icons.local_shipping_rounded,
              color: AppColors.violet,
              dense: true,
              onPressed: () => _preApprove(context),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Active guest & cab passes',
          kicker: 'Gate intercom access',
          subtitle: 'Unit $unit · $residentName',
          trailing: Pill('${invites.length} passes', dense: true, color: AppColors.cyan),
        ),
        if (invites.isEmpty)
          const EmptyBlock(message: 'No visitor pass yet. Generate one and share the OTP with your guest.')
        else
          ...invites.map((invite) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PassCard(invite: invite, onCopy: (otp) {
                  Clipboard.setData(ClipboardData(text: otp));
                  toastOk(context, 'OTP $otp copied. Share it with your visitor.');
                }),
              )),
        const SizedBox(height: 20),
        // The owner's own flow: the guard sees the boy's photo and the order, and the OTP here is
        // what the delivery boy has to say at the barrier.
        ResidentDeliveryGateCard(unit: unit),
        const SizedBox(height: 14),
        // Free phone delivery for the OTP above: no WhatsApp or SMS account needed.
        const PhoneAlertsCard(),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Pre-approved courier parcels',
          kicker: 'Delivery clearance',
          trailing: Pill('${couriers.length} parcels', dense: true, color: AppColors.violet),
        ),
        if (couriers.isEmpty)
          const EmptyBlock(message: 'No courier pre-approved. Add one so the guard can clear it at the gate.')
        else
          ...couriers.map((d) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _CourierCard(delivery: d),
              )),
      ],
    );
  }

  Future<void> _generatePass(BuildContext context) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final vehicle = TextEditingController();
    final until = TextEditingController(text: 'Today 11:59 PM');
    var type = 'Guest';

    final created = await showAppSheet<Map<String, dynamic>>(
      context,
      title: 'Generate visitor pass (OTP)',
      subtitle: 'The gate terminal validates this 4-digit code before opening the barrier.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Visitor name', controller: name, hint: 'Kishore Sharma'),
            const SizedBox(height: 12),
            AppField(label: 'Visitor phone', controller: phone, hint: '+91 98765 43210', keyboard: TextInputType.phone),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Visitor type',
              value: type,
              options: const ['Guest', 'Cab / Driver', 'Service / Vendor', 'Delivery'],
              onChanged: (v) => setSheet(() => type = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Vehicle number', controller: vehicle, hint: 'DL-3C-AZ-9912 (optional)'),
            const SizedBox(height: 12),
            AppField(label: 'Valid until', controller: until, hint: 'Today 11:59 PM'),
            const SizedBox(height: 18),
            AppButton(
              label: 'Issue OTP pass',
              icon: Icons.qr_code_rounded,
              expand: true,
              onPressed: () async {
                if (name.text.trim().isEmpty) {
                  toastWarn(context, 'Visitor name is required.');
                  return;
                }
                try {
                  final result = await Api.createInvite({
                    'unit': unit,
                    'resident_name': residentName,
                    'visitor_name': name.text.trim(),
                    'visitor_phone': phone.text.trim(),
                    'visitor_type': type,
                    'vehicle_number': vehicle.text.trim(),
                    'valid_from': 'Now',
                    'valid_until': until.text.trim(),
                  });
                  if (context.mounted) Navigator.of(context).pop(result);
                } catch (err) {
                  if (context.mounted) toastErr(context, '$err');
                }
              },
            ),
          ],
        );
      }),
    );

    if (created != null && context.mounted) {
      onChanged();
      final otp = s(created, 'otp_code', '----');
      await showAppSheet<void>(
        context,
        title: 'Pass issued',
        subtitle: 'Share this OTP with ${s(created, 'visitor_name', 'your guest')}.',
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceHi,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.cyan.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  QrImageView(
                    data: 'CIVIC:${s(created, 'id', 'pass')}:$otp',
                    size: 118,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(6),
                  ),
                  const SizedBox(height: 12),
                  Text(otp, style: AppText.monoStyle.copyWith(fontSize: 30, letterSpacing: 8, fontWeight: FontWeight.w800, color: AppColors.cyan)),
                  const SizedBox(height: 4),
                  Text('GATE SECURITY OTP CODE', style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1.4, color: AppColors.faint)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppButton(label: 'Done', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
    }
  }

  Future<void> _preApprove(BuildContext context) async {
    final notes = TextEditingController();
    final window = TextEditingController(text: 'Today, 11:30 AM - 12:00 PM');
    var carrier = 'Zomato';
    var permission = 'Allow to Doorstep';

    final created = await showAppSheet<Map<String, dynamic>>(
      context,
      title: 'Pre-approve delivery courier',
      subtitle: 'The guard sees this parcel with its gate OTP and clearance instruction.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSelect(
              label: 'Carrier',
              value: carrier,
              options: const ['Zomato', 'Swiggy', 'Amazon', 'Blinkit', 'Dunzo', 'BlueDart', 'Flipkart', 'Other'],
              onChanged: (v) => setSheet(() => carrier = v),
            ),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Clearance',
              value: permission,
              options: const ['Allow to Doorstep', 'Leave at Gate'],
              onChanged: (v) => setSheet(() => permission = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Expected window', controller: window, hint: 'Today, 11:30 AM - 12:00 PM'),
            const SizedBox(height: 12),
            AppField(label: 'Instructions for guard', controller: notes, hint: 'Ring bell twice, food parcel', maxLines: 2),
            const SizedBox(height: 18),
            AppButton(
              label: 'Pre-approve parcel',
              icon: Icons.local_shipping_rounded,
              expand: true,
              onPressed: () async {
                try {
                  final result = await Api.preApproveCourier({
                    'unit': unit,
                    'carrier': carrier,
                    'permission': permission,
                    'notes': notes.text.trim(),
                    'expected_window': window.text.trim(),
                  });
                  if (context.mounted) Navigator.of(context).pop(result);
                } catch (err) {
                  if (context.mounted) toastErr(context, '$err');
                }
              },
            ),
          ],
        );
      }),
    );

    if (created != null && context.mounted) {
      onChanged();
      toastOk(context, 'Parcel pre-approved · gate OTP ${s(created, 'passcode', '----')}');
    }
  }
}

class _PassCard extends StatelessWidget {
  const _PassCard({required this.invite, required this.onCopy});
  final dynamic invite;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final status = s(invite, 'status', 'Pending');
    final admitted = status.toLowerCase().contains('admitted');
    final otp = s(invite, 'otp_code', '----');
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: admitted ? AppColors.emerald : AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHi,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.line),
                ),
                child: const Icon(Icons.person_pin_circle_rounded, size: 17, color: AppColors.cyan),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s(invite, 'visitor_name', 'Visitor'),
                        style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    Text('${s(invite, 'visitor_type', 'Guest')} · ${s(invite, 'vehicle_number', 'Pedestrian')}',
                        style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
              Pill(status, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.cyan.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.cyan.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('GATE SECURITY OTP CODE', style: AppText.monoStyle.copyWith(fontSize: 8, letterSpacing: 1.2, color: AppColors.faint)),
                    const SizedBox(height: 3),
                    Text(otp, style: AppText.monoStyle.copyWith(fontSize: 21, letterSpacing: 5, fontWeight: FontWeight.w800, color: AppColors.cyan)),
                  ],
                ),
                const Spacer(),
                GhostButton(label: 'Copy', icon: Icons.copy_rounded, dense: true, onPressed: () => onCopy(otp)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          KeyValue(label: 'Valid', value: '${s(invite, 'valid_from', 'Now')} → ${s(invite, 'valid_until', 'Today')}'),
          if (s(invite, 'admitted_by_guard').isNotEmpty)
            KeyValue(label: 'Admitted by', value: '${s(invite, 'admitted_by_guard')} · ${s(invite, 'admitted_at', '')}'),
          if (s(invite, 'company').isNotEmpty) KeyValue(label: 'Company', value: s(invite, 'company')),
        ],
      ),
    );
  }
}

class _CourierCard extends StatelessWidget {
  const _CourierCard({required this.delivery});
  final dynamic delivery;

  @override
  Widget build(BuildContext context) {
    final status = s(delivery, 'status', 'Pre-Approved');
    final admitted = status.toLowerCase().contains('admit');
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: admitted ? AppColors.emerald : AppColors.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHi,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.line),
                ),
                child: const Icon(Icons.inventory_2_rounded, size: 16, color: AppColors.violet),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s(delivery, 'carrier', 'Courier')} delivery',
                        style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    Text(s(delivery, 'expected_window', 'Expected today'), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
              Pill(status, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.violet.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: AppColors.violet.withValues(alpha: 0.3)),
                ),
                child: Text('OTP ${s(delivery, 'passcode', '----')}',
                    style: AppText.monoStyle.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.violet)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s(delivery, 'permission', 'Leave at Gate'),
                    style: AppText.bodySmall.copyWith(fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          if (s(delivery, 'notes').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(s(delivery, 'notes'), style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45)),
          ],
        ],
      ),
    );
  }
}

/* ===========================================================================
   Notices
   =========================================================================== */

class _NoticesTab extends StatefulWidget {
  const _NoticesTab({required this.notices});
  final List<dynamic> notices;

  @override
  State<_NoticesTab> createState() => _NoticesTabState();
}

class _NoticesTabState extends State<_NoticesTab> {
  String _filter = 'ALL';

  @override
  Widget build(BuildContext context) {
    final categories = ['ALL', ...widget.notices.map((n) => s(n, 'category', 'General')).toSet()];
    final visible = _filter == 'ALL' ? widget.notices : widget.notices.where((n) => s(n, 'category') == _filter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Society announcements',
          kicker: 'Official circulars',
          subtitle: '${widget.notices.length} active circulars from the managing committee',
        ),
        ChipSelector(options: categories, selected: _filter, onSelect: (v) => setState(() => _filter = v)),
        const SizedBox(height: 14),
        if (visible.isEmpty)
          const EmptyBlock(message: 'No circular in this category.')
        else
          ...visible.map((n) {
            final priority = s(n, 'priority', 'Normal');
            final critical = priority.toLowerCase() == 'important';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(14),
                accent: critical ? AppColors.amber : AppColors.cyan,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Pill('$priority · ${s(n, 'category', 'General')}', color: critical ? AppColors.amber : AppColors.cyan, dense: true),
                        const Spacer(),
                        Text(prettyDate(s(n, 'created_at')), style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(s(n, 'title', 'Circular'), style: AppText.h3.copyWith(fontSize: 15)),
                    const SizedBox(height: 6),
                    Text(s(n, 'content'), style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.person_outline_rounded, size: 12, color: AppColors.faint),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(s(n, 'posted_by', 'Managing Committee'),
                              style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        Text('till ${prettyDate(s(n, 'valid_until'))}', style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint)),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

/* ===========================================================================
   Tickets
   =========================================================================== */

class _TicketsTab extends StatelessWidget {
  const _TicketsTab({required this.data, required this.unit, required this.residentName, required this.onChanged});

  final _ResidentData data;
  final String unit;
  final String residentName;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tickets = data.complaints.where((c) => s(c, 'unit') == unit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Maintenance complaints',
          kicker: 'Society helpdesk',
          subtitle: 'Track technician visits and SLA progress in real time',
          trailing: GhostButton(
            label: 'Raise ticket',
            icon: Icons.add_rounded,
            dense: true,
            onPressed: () => _raise(context),
          ),
        ),
        if (tickets.isEmpty)
          const EmptyBlock(message: 'No ticket for this unit. Raise one and the estate office is notified.')
        else
          ...tickets.map((t) {
            final status = s(t, 'status', 'Open');
            final accent = status == 'Resolved'
                ? AppColors.emerald
                : status == 'In Progress'
                    ? AppColors.cyan
                    : AppColors.amber;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(14),
                accent: accent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('#${s(t, 'id')}', style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint)),
                        const Spacer(),
                        Pill(status, color: accent, dense: true),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(s(t, 'title', 'Maintenance request'), style: AppText.h3.copyWith(fontSize: 14.5)),
                    const SizedBox(height: 4),
                    Text(s(t, 'description'), style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.45)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatChip(label: 'Category', value: s(t, 'category', 'General'), color: AppColors.cyan, icon: Icons.category_rounded),
                        StatChip(label: 'Priority', value: s(t, 'priority', 'Normal'), color: signalFor(s(t, 'priority')), icon: Icons.flag_rounded),
                        StatChip(label: 'Logged', value: prettyDate(s(t, 'created_at')), color: AppColors.violet, icon: Icons.schedule_rounded),
                      ],
                    ),
                    if (s(t, 'assigned_to').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      KeyValue(label: 'Technician', value: s(t, 'assigned_to'), mono: false),
                    ],
                    if (s(t, 'resolution_notes').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.emerald.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.emerald.withValues(alpha: 0.22)),
                        ),
                        child: Text(s(t, 'resolution_notes'),
                            style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.emerald, height: 1.45)),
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

  Future<void> _raise(BuildContext context) async {
    final title = TextEditingController();
    final description = TextEditingController();
    var category = 'Electrical';
    var priority = 'Medium';

    final ok = await showAppSheet<bool>(
      context,
      title: 'Log maintenance ticket',
      subtitle: 'The estate office and assigned technician see this instantly.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Issue title', controller: title, hint: 'Corridor light flickering'),
            const SizedBox(height: 12),
            AppField(label: 'Describe the issue', controller: description, hint: 'Light outside B-402 flickers constantly', maxLines: 3),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Category',
              value: category,
              options: const ['Electrical', 'Plumbing', 'Civil', 'Housekeeping', 'Security', 'Lift', 'Other'],
              onChanged: (v) => setSheet(() => category = v),
            ),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Priority',
              value: priority,
              options: const ['Low', 'Medium', 'High', 'Critical'],
              onChanged: (v) => setSheet(() => priority = v),
            ),
            const SizedBox(height: 18),
            AppButton(
              label: 'Submit ticket',
              icon: Icons.send_rounded,
              expand: true,
              onPressed: () async {
                if (title.text.trim().isEmpty) {
                  toastWarn(context, 'Add a short title for the issue.');
                  return;
                }
                try {
                  await Api.createComplaint({
                    'unit': unit,
                    'resident_name': residentName,
                    'category': category,
                    'title': title.text.trim(),
                    'description': description.text.trim().isEmpty ? 'Maintenance assistance needed' : description.text.trim(),
                    'priority': priority,
                  });
                  if (context.mounted) Navigator.of(context).pop(true);
                } catch (err) {
                  if (context.mounted) toastErr(context, '$err');
                }
              },
            ),
          ],
        );
      }),
    );

    if (ok == true && context.mounted) {
      onChanged();
      toastOk(context, 'Ticket logged. Estate office notified.');
    }
  }
}

/* ===========================================================================
   Amenities
   =========================================================================== */

class _AmenitiesTab extends StatelessWidget {
  const _AmenitiesTab({required this.data, required this.unit, required this.residentName, required this.onChanged});

  final _ResidentData data;
  final String unit;
  final String residentName;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final mine = data.bookings.where((b) => s(b, 'unit') == unit).toList();
    final all = data.bookings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Clubhouse & sports courts',
          kicker: 'Amenities access',
          subtitle: 'Reserve party halls, tennis courts and pool slots',
          trailing: GhostButton(
            label: 'Reserve',
            icon: Icons.event_available_rounded,
            dense: true,
            onPressed: () => _reserve(context),
          ),
        ),
        if (mine.isEmpty)
          const EmptyBlock(message: 'No booking for this unit yet.')
        else
          ...mine.map((b) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _BookingCard(booking: b, highlight: true),
              )),
        const SizedBox(height: 18),
        SectionTitle(title: 'Society booking board', kicker: 'All flats', trailing: Pill('${all.length} slots', dense: true)),
        ...all.where((b) => s(b, 'unit') != unit).map((b) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _BookingCard(booking: b, highlight: false),
            )),
      ],
    );
  }

  Future<void> _reserve(BuildContext context) async {
    final date = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 1))));
    final slot = TextEditingController(text: '06:00 PM - 10:30 PM');
    final fee = TextEditingController(text: '3500');
    var facility = 'Clubhouse Party Hall';

    final ok = await showAppSheet<bool>(
      context,
      title: 'Book society amenity',
      subtitle: 'Slots are confirmed against the shared booking ledger.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSelect(
              label: 'Facility',
              value: facility,
              options: const [
                'Clubhouse Party Hall',
                'Tennis Court #1',
                'Badminton Court',
                'Swimming Pool',
                'Community Hall',
                'Gym',
              ],
              onChanged: (v) => setSheet(() => facility = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Date (YYYY-MM-DD)', controller: date, hint: '2026-04-18'),
            const SizedBox(height: 12),
            AppField(label: 'Time slot', controller: slot, hint: '06:00 PM - 10:30 PM'),
            const SizedBox(height: 12),
            AppField(label: 'Fee amount', controller: fee, hint: '3500', keyboard: TextInputType.number),
            const SizedBox(height: 18),
            AppButton(
              label: 'Confirm booking',
              icon: Icons.event_available_rounded,
              expand: true,
              onPressed: () async {
                try {
                  await Api.bookAmenity({
                    'unit': unit,
                    'resident_name': residentName,
                    'facility_name': facility,
                    'booking_date': date.text.trim(),
                    'time_slot': slot.text.trim(),
                    'fee_amount': num.tryParse(fee.text.trim()) ?? 0,
                  });
                  if (context.mounted) Navigator.of(context).pop(true);
                } catch (err) {
                  if (context.mounted) toastErr(context, '$err');
                }
              },
            ),
          ],
        );
      }),
    );

    if (ok == true && context.mounted) {
      onChanged();
      toastOk(context, 'Booking confirmed in the society ledger.');
    }
  }
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({required this.booking, required this.highlight});
  final dynamic booking;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final status = s(booking, 'status', 'Confirmed');
    final accent = status.toLowerCase() == 'confirmed' ? AppColors.emerald : AppColors.amber;
    return Glass(
      padding: const EdgeInsets.all(13),
      accent: highlight ? accent : null,
      radius: AppRadius.md,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: accent.withValues(alpha: 0.3)),
            ),
            child: const Icon(Icons.stadium_rounded, size: 16, color: AppColors.emerald),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s(booking, 'facility_name', 'Amenity'),
                    style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                const SizedBox(height: 2),
                Text(
                  '${prettyDate(s(booking, 'booking_date'))} · ${s(booking, 'time_slot', '—')}',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                ),
                Text('Unit ${s(booking, 'unit')} · ${s(booking, 'resident_name', 'Resident')}',
                    style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Pill(status, color: accent, dense: true),
              const SizedBox(height: 5),
              Text(numOf(booking, 'fee_amount') > 0 ? money(numOf(booking, 'fee_amount')) : 'Free',
                  style: AppText.monoStyle.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.text)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Every resident sees the colony's live alarms and the notification stream.
/// Nobody but the admin can act, but nobody misses what happened either.
class _AlarmFeed extends StatelessWidget {
  const _AlarmFeed({required this.feed});

  final Map<String, dynamic> feed;

  @override
  Widget build(BuildContext context) {
    final alarms = asList(feed['alarms']);
    final items = asList(feed['items']);
    final drone = asMap(feed['drone']);
    final airborne = drone['airborne'] == true;

    if (alarms.isEmpty && items.isEmpty && !airborne) {
      return Glass(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        accent: AppColors.emerald,
        child: Row(
          children: [
            const PulseDot(color: AppColors.emerald, size: 7),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Colony calm · no active alarm. Drone docked and armed.',
                style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.textSoft),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (alarms.isNotEmpty || airborne)
          Glass(
            accent: AppColors.red,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PulseDot(color: AppColors.red, size: 8),
                    const SizedBox(width: 8),
                    Text('LIVE ALARM', style: AppText.kicker.copyWith(fontSize: 9.5, color: AppColors.red)),
                    const Spacer(),
                    if (airborne)
                      Pill(
                        '${drone['callsign'] ?? 'DRONE'} AIRBORNE',
                        color: AppColors.cyan,
                        dense: true,
                        icon: Icons.flight_rounded,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (alarms.isEmpty)
                  Text(
                    'Drone on patrol over ${drone['zone'] ?? 'the colony'}. Residents can watch the feed; only the admin can steer it.',
                    style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.textSoft),
                  )
                else
                  ...alarms.take(3).map((raw) {
                    final alarm = asMap(raw);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s(alarm, 'alert_type').replaceAll('_', ' '),
                            style: AppText.h3.copyWith(fontSize: 12.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s(alarm, 'description')}',
                            style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.muted),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 12),
          SectionTitle(
            kicker: 'colony alerts',
            title: 'What just happened',
            subtitle: 'Sent to every resident of this colony',
          ),
          Glass(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: items.take(5).map((raw) {
                final item = asMap(raw);
                final severity = s(item, 'severity', 'INFO');
                final color = severity == 'CRITICAL'
                    ? AppColors.red
                    : (severity == 'WARNING' ? AppColors.amber : AppColors.cyan);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Pill(s(item, 'kind').replaceAll('_', ' '), color: color, dense: true),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${s(item, 'title')}', style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.text)),
                            if (s(item, 'body').isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text('${s(item, 'body')}', style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}
