import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// Paperwork and alarm delivery, side by side because they are the same worry.
///
/// Two things used to be invisible to a committee: which flat's tenant paperwork had lapsed, and
/// whether an alarm actually reached anybody. Both are now a register with a status, so the answer is
/// on a screen instead of in a phone call to the secretary or the guard.
class PaperworkTab extends StatefulWidget {
  const PaperworkTab({super.key, required this.onChanged});

  final Future<void> Function() onChanged;

  @override
  State<PaperworkTab> createState() => _PaperworkTabState();
}

class _PaperworkTabState extends State<PaperworkTab> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _summary = const {};
  List<dynamic> _units = const [];
  List<dynamic> _nocs = const [];
  Map<String, dynamic> _notify = const {};

  final _unit = TextEditingController();
  final _tenant = TextEditingController();
  final _phone = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_unit, _tenant, _phone, _start, _end]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        Api.tenancySummary(),
        Api.tenancyUnits(),
        Api.tenancyNocs(),
        Api.notifyStatus(),
      ]);
      setState(() {
        _summary = asMap(results[0]);
        _units = asList(results[1]);
        _nocs = asList(results[2]);
        _notify = asMap(results[3]);
        _error = null;
      });
    } catch (err) {
      setState(() => _error = '$err');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
      await widget.onChanged();
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _fileAgreement() async {
    if (_unit.text.trim().isEmpty || _tenant.text.trim().isEmpty) {
      _toast('Flat and tenant name are needed.');
      return;
    }
    await _run(() async {
      final out = await Api.addTenancyAgreement({
        'unit': _unit.text.trim(),
        'tenant_name': _tenant.text.trim(),
        'tenant_phone': _phone.text.trim(),
        'start_on': _start.text.trim(),
        'end_on': _end.text.trim(),
      });
      if (out['ok'] != true) throw Exception('${out['error']}');
      _unit.clear();
      _tenant.clear();
      _phone.clear();
      _start.clear();
      _end.clear();
      _toast('Agreement filed.');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final flagged = _units.where((u) => asList(u['flags']).isNotEmpty).toList();
    final channels = [
      {'label': 'WhatsApp', 'ready': _notify['whatsapp']?['ready'] == true, 'detail': '${_notify['whatsapp']?['hint'] ?? ''}'},
      {'label': 'Push', 'ready': _notify['fcm']?['ready'] == true, 'detail': '${_notify['fcm']?['hint'] ?? ''}'},
      {'label': 'SMS', 'ready': _notify['sms']?['ready'] == true, 'detail': '${_notify['sms']?['hint'] ?? ''}'},
    ];
    final deliveries = _notify['deliveries'] as Map<String, dynamic>? ?? const {};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Glass(accent: AppColors.red, child: Text(_error!, style: AppText.bodySmall)),
          const SizedBox(height: 12),
        ],
        const SectionTitle(
          kicker: 'Paperwork & alarms',
          title: 'Tenant register and alarm delivery',
          subtitle: 'Which flat has lapsed paperwork, and whether an alarm actually left the building.',
        ),
        Glass(
          accent: AppColors.cyan,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Tenant register', style: AppText.h3.copyWith(fontSize: 14))),
                  Pill('${_summary['tenants'] ?? 0} tenants', color: AppColors.cyan),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Pill('${_summary['active_agreements'] ?? 0} agreements live', color: AppColors.emerald),
                  Pill('${_summary['expired_agreements'] ?? 0} lapsed', color: (_summary['expired_agreements'] ?? 0) > 0 ? AppColors.red : AppColors.faint),
                  Pill('${_summary['verifications_valid'] ?? 0} verified', color: AppColors.emerald),
                  Pill('${_summary['verifications_expired'] ?? 0} verification lapsed', color: (_summary['verifications_expired'] ?? 0) > 0 ? AppColors.red : AppColors.faint),
                  Pill('${_summary['nocs_pending'] ?? 0} NOC pending', color: (_summary['nocs_pending'] ?? 0) > 0 ? AppColors.amber : AppColors.faint),
                ],
              ),
              const SizedBox(height: 10),
              if (flagged.isEmpty)
                const Text('Every tenant flat is current. Koi paperwork pending nahi hai.', style: AppText.bodySmall)
              else
                ...flagged.take(8).map((row) {
                  final flags = asList(row['flags']).map((f) => '$f'.replaceAll('_', ' ').toLowerCase()).join(', ');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Pill('${row['unit']}', color: AppColors.red),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${row['occupant'] ?? ''} · $flags',
                              style: AppText.bodySmall.copyWith(fontSize: 11), overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.violet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('File a rent agreement', style: AppText.h3.copyWith(fontSize: 14)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(_unit, 'Flat')),
                const SizedBox(width: 8),
                Expanded(child: _field(_tenant, 'Tenant name')),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(_phone, 'Tenant phone')),
                const SizedBox(width: 8),
                Expanded(child: _field(_start, 'Start YYYY-MM-DD')),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(_end, 'End YYYY-MM-DD')),
                const SizedBox(width: 8),
                Expanded(
                  child: AppButton(
                    label: 'File',
                    icon: Icons.note_add_rounded,
                    dense: true,
                    busy: _busy,
                    onPressed: _fileAgreement,
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text('End date khali chhodiye to ek saal ka agreement maan liya jayega.',
                  style: AppText.bodySmall.copyWith(fontSize: 10)),
            ],
          ),
        ),
        if (_nocs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Glass(
            accent: AppColors.amber,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('NOC requests', style: AppText.h3.copyWith(fontSize: 14)),
                const SizedBox(height: 6),
                ..._nocs.take(6).map((noc) {
                  final pending = '${noc['status']}' == 'pending';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('${noc['unit']} · ${noc['kind']} · ${noc['reason'] ?? ''}',
                              style: AppText.bodySmall.copyWith(fontSize: 11)),
                        ),
                        if (pending) ...[
                          GhostButton(
                            label: 'Approve',
                            dense: true,
                            color: AppColors.emerald,
                            onPressed: () => _run(() => Api.decideNoc('${noc['id']}')),
                          ),
                          const SizedBox(width: 6),
                          GhostButton(
                            label: 'Reject',
                            dense: true,
                            color: AppColors.red,
                            onPressed: () => _run(() => Api.decideNoc('${noc['id']}', approve: false)),
                          ),
                        ] else
                          Pill('${noc['status']}', color: AppColors.faint),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.emerald,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Alarm delivery', style: AppText.h3.copyWith(fontSize: 14))),
                  Pill('${deliveries['sent'] ?? 0} sent', color: AppColors.emerald),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Alarm pehle sirf app ke andar dikhta tha. Ab jo channel on hai, wahan jaata hai, aur har koshish log hoti hai.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 8),
              ...channels.map((channel) {
                final ready = channel['ready'] == true;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(ready ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 14, color: ready ? AppColors.emerald : AppColors.faint),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('${channel['label']} · ${ready ? 'on' : 'not connected'}',
                            style: AppText.bodySmall.copyWith(fontSize: 11)),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 6),
              Text(
                'Channels aur secrets website ke panel me "Alarm Delivery" tab se set hote hain, kyunki wahan token safe rehta hai.',
                style: AppText.bodySmall.copyWith(fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _field(TextEditingController controller, String hint) {
    return TextField(
      controller: controller,
      style: AppText.bodySmall.copyWith(fontSize: 12),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        hintStyle: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.faint),
        filled: true,
        fillColor: AppColors.surfaceHi,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      ),
    );
  }
}
