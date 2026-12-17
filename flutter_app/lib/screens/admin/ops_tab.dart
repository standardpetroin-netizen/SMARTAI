import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The daily ops of a gated society, in the app.
///
/// OWNER 18 Dec 2026: "ye sb flutter app mai add kiye". The website panel got these desks first;
/// this is the same server contract (/api/ops/*, /api/amenities*, /api/water-tankers) on the phone,
/// so a secretary standing at the gate is not walking back to a laptop.
///
/// What each card actually enforces, not just displays:
///   - a staff pass whose police verification lapsed is refused at the gate,
///   - a parking slot cannot be handed to two flats,
///   - a parcel is released only against the resident's code,
///   - an amenity slot is held only once it is paid, and a cancellation refunds by the rule,
///   - a tanker above the TDS outer limit is refused and not billed.
class OpsTab extends StatefulWidget {
  const OpsTab({super.key, required this.onChanged});

  final VoidCallback onChanged;

  @override
  State<OpsTab> createState() => _OpsTabState();
}

class _OpsTabState extends State<OpsTab> {
  bool _busy = false;
  bool _loading = true;
  String? _error;

  List<dynamic> _passes = const [];
  List<dynamic> _vehicles = const [];
  List<dynamic> _parcels = const [];
  List<dynamic> _documents = const [];
  List<dynamic> _amcDue = const [];
  List<dynamic> _cameras = const [];
  List<dynamic> _amenities = const [];
  List<dynamic> _bookings = const [];
  List<dynamic> _tankers = const [];

  final _staffName = TextEditingController();
  final _staffFlat = TextEditingController();
  final _staffPv = TextEditingController();
  final _staffPvTill = TextEditingController();
  final _scanToken = TextEditingController();
  final _vehUnit = TextEditingController();
  final _vehReg = TextEditingController();
  final _vehSlot = TextEditingController();
  final _parcelUnit = TextEditingController();
  final _parcelCourier = TextEditingController();
  final _collectOtp = TextEditingController();
  final _docUnit = TextEditingController();
  final _docTitle = TextEditingController();
  final _docExpiry = TextEditingController();
  final _amcAsset = TextEditingController();
  final _amcVendor = TextEditingController();
  final _amcEnds = TextEditingController();
  final _amnName = TextEditingController();
  final _amnFee = TextEditingController(text: '2500');
  final _tankNo = TextEditingController();
  final _tankLitres = TextEditingController(text: '6000');
  final _tankTds = TextEditingController();
  final _tankPh = TextEditingController(text: '7.2');
  final _tankBill = TextEditingController();

  String _staffRole = 'MAID';
  String _docKind = 'TENANT_NOC';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _staffName, _staffFlat, _staffPv, _staffPvTill, _scanToken, _vehUnit, _vehReg, _vehSlot,
      _parcelUnit, _parcelCourier, _collectOtp, _docUnit, _docTitle, _docExpiry, _amcAsset,
      _amcVendor, _amcEnds, _amnName, _amnFee, _tankNo, _tankLitres, _tankTds, _tankPh, _tankBill,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        Api.get('/api/ops/staff'),
        Api.get('/api/ops/vehicles'),
        Api.get('/api/ops/parcels'),
        Api.get('/api/ops/documents'),
        Api.get('/api/ops/amc'),
        Api.get('/api/ops/cameras/offline'),
        Api.get('/api/amenities'),
        Api.get('/api/amenity-bookings'),
        Api.get('/api/water-tankers'),
      ]);
      setState(() {
        _passes = asList(results[0]['passes']);
        _vehicles = asList(results[1]['vehicles']);
        _parcels = asList(results[2]['parcels']);
        _documents = asList(results[3]['documents']);
        _amcDue = asList(results[4]['due']);
        _cameras = asList(results[5]['offline']);
        _amenities = asList(results[6]['amenities']);
        _bookings = asList(results[7]['bookings']);
        _tankers = asList(results[8]['entries']);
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
      widget.onChanged();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Glass(accent: AppColors.red, child: Text(_error!, style: AppText.bodySmall)),
          const SizedBox(height: 12),
        ],
        SectionTitle(
          kicker: 'Daily ops',
          title: 'People, cars, parcels, papers',
          subtitle: '${_passes.where((p) => p['gate_allowed'] != true).length} staff pass(es) cannot open the gate right now.',
        ),
        _staffCard(),
        const SizedBox(height: 12),
        _vehiclesCard(),
        const SizedBox(height: 12),
        _parcelsCard(),
        const SizedBox(height: 12),
        _documentsCard(),
        const SizedBox(height: 12),
        _amcCard(),
        const SizedBox(height: 12),
        _amenitiesCard(),
        const SizedBox(height: 12),
        _tankersCard(),
        const SizedBox(height: 12),
        Glass(
          accent: _cameras.isEmpty ? AppColors.emerald : AppColors.red,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Camera health', style: AppText.h3.copyWith(fontSize: 14))),
                  Pill(_cameras.isEmpty ? 'all reporting' : '${_cameras.length} silent',
                      color: _cameras.isEmpty ? AppColors.emerald : AppColors.red),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'A camera that stopped reporting is an alarm, because a camera that is off is the same as no camera.',
                style: AppText.bodySmall.copyWith(fontSize: 11),
              ),
              const SizedBox(height: 8),
              if (_cameras.isEmpty)
                Text('Every camera checked in within the last 5 minutes.', style: AppText.bodySmall)
              else
                for (final c in _cameras)
                  KeyValue(label: '${c['label'] ?? c['camera_id']}', value: '${c['minutes_silent']} min silent'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _staffCard() {
    return Glass(
      accent: AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Domestic staff passes', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_passes.where((p) => p['gate_allowed'] == true).length} gate-ready',
                  color: AppColors.emerald),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'No police verification, no entry. The gate refuses the pass, it is not just a warning here.',
            style: AppText.bodySmall.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 10),
          AppField(label: 'Name', controller: _staffName, hint: 'Sunita Bai'),
          const SizedBox(height: 8),
          ChipSelector(
            options: const ['MAID', 'COOK', 'DRIVER', 'NANNY', 'ELECTRICIAN'],
            selected: _staffRole,
            onSelect: (v) => setState(() => _staffRole = v),
            accent: AppColors.cyan,
          ),
          const SizedBox(height: 8),
          AppField(label: 'Works for flat', controller: _staffFlat, hint: 'B-402'),
          const SizedBox(height: 8),
          AppField(label: 'Police verification ref', controller: _staffPv, hint: 'PV-2026-1123'),
          const SizedBox(height: 8),
          AppField(label: 'PV valid till', controller: _staffPvTill, hint: '2027-11-30'),
          const SizedBox(height: 10),
          AppButton(
            label: 'Issue pass',
            icon: Icons.badge_rounded,
            dense: true,
            busy: _busy,
            onPressed: _staffName.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/ops/staff', {
                        'name': _staffName.text.trim(),
                        'staff_role': _staffRole,
                        'works_for': _staffFlat.text.trim(),
                        'police_verification_ref': _staffPv.text.trim(),
                        'pv_expires_on': _staffPvTill.text.trim(),
                      });
                      final pass = asMap(out['pass']);
                      _toast('Pass ${pass['token']} · ${pass['effective_status']}');
                      _staffName.clear();
                      _staffFlat.clear();
                      _staffPv.clear();
                      _staffPvTill.clear();
                    }),
          ),
          const SizedBox(height: 10),
          AppField(label: 'Scan a pass token (what the guard does)', controller: _scanToken, hint: '6A47C0AAF68B', mono: true),
          const SizedBox(height: 8),
          GhostButton(
            label: 'Check at the gate',
            icon: Icons.qr_code_scanner_rounded,
            onPressed: _scanToken.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/ops/staff/scan', {'token': _scanToken.text.trim().toUpperCase()});
                      _toast(out['allowed'] == true
                          ? '${out['name']} may enter'
                          : 'Refused: ${out['reason']}');
                    }),
          ),
          const SizedBox(height: 10),
          for (final p in _passes.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${p['name']} · ${p['staff_role']}', style: AppText.bodyStyle.copyWith(fontSize: 12)),
                        Text('${p['works_for'] ?? 'no flat'} · ${p['reason']}',
                            style: AppText.bodySmall.copyWith(fontSize: 10)),
                      ],
                    ),
                  ),
                  Pill('${p['effective_status']}',
                      color: p['gate_allowed'] == true ? AppColors.emerald : AppColors.amber),
                ],
              ),
            ),
          if (_passes.isEmpty) Text('No pass issued yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _vehiclesCard() {
    return Glass(
      accent: AppColors.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Vehicles and parking', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('A slot cannot go to two flats, and the number has to be a real Indian mark.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Flat', controller: _vehUnit, hint: 'A-101'),
          const SizedBox(height: 8),
          AppField(label: 'Registration', controller: _vehReg, hint: 'KA 01 AB 1234', mono: true),
          const SizedBox(height: 8),
          AppField(label: 'Parking slot', controller: _vehSlot, hint: 'P-14'),
          const SizedBox(height: 10),
          AppButton(
            label: 'Register vehicle',
            icon: Icons.directions_car_rounded,
            dense: true,
            gradient: AppGrad.violet,
            busy: _busy,
            onPressed: _vehReg.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/ops/vehicles', {
                        'unit': _vehUnit.text.trim(),
                        'reg_no': _vehReg.text.trim(),
                        'parking_slot': _vehSlot.text.trim(),
                      });
                      _toast('Vehicle registered');
                      _vehReg.clear();
                      _vehSlot.clear();
                      _vehUnit.clear();
                    }),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in _vehicles.take(10))
                Pill('${v['unit']} · ${v['reg_no']} · ${v['parking_slot'] ?? '—'}', color: AppColors.violet),
            ],
          ),
          if (_vehicles.isEmpty) Text('No vehicle registered yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _parcelsCard() {
    return Glass(
      accent: AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Parcels at the gate', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_parcels.length} waiting', color: AppColors.amber),
            ],
          ),
          const SizedBox(height: 2),
          Text('The resident sees the code in their app. The guard releases only against it.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Flat', controller: _parcelUnit, hint: 'B-402'),
          const SizedBox(height: 8),
          AppField(label: 'Courier', controller: _parcelCourier, hint: 'Amazon'),
          const SizedBox(height: 10),
          AppButton(
            label: 'Log parcel',
            icon: Icons.inventory_2_rounded,
            dense: true,
            gradient: AppGrad.sun,
            busy: _busy,
            onPressed: _parcelUnit.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/ops/parcels', {
                        'unit': _parcelUnit.text.trim(),
                        'courier': _parcelCourier.text.trim(),
                      });
                      _toast('Code ${asMap(out['parcel'])['otp']} sent to the resident');
                      _parcelUnit.clear();
                      _parcelCourier.clear();
                    }),
          ),
          const SizedBox(height: 10),
          AppField(label: 'Release code', controller: _collectOtp, hint: '3510', keyboard: TextInputType.number),
          const SizedBox(height: 8),
          for (final p in _parcels.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${p['unit']} · ${p['courier'] ?? 'courier'}',
                        style: AppText.bodyStyle.copyWith(fontSize: 12)),
                  ),
                  Pill('code ${p['otp']}', color: AppColors.amber, dense: true),
                  const SizedBox(width: 6),
                  GhostButton(
                    label: 'Release',
                    dense: true,
                    onPressed: _collectOtp.text.trim().isEmpty
                        ? null
                        : () => _run(() async {
                              await Api.post('/api/ops/parcels/${p['id']}/collect', {
                                'otp': _collectOtp.text.trim(),
                              });
                              _toast('Parcel released to ${p['unit']}');
                              _collectOtp.clear();
                            }),
                  ),
                ],
              ),
            ),
          if (_parcels.isEmpty) Text('Nothing waiting at the gate.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _documentsCard() {
    return Glass(
      accent: AppColors.blue,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Document vault', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Tenant NOC and licences carry an expiry, so the committee hears about it before it lapses.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Flat', controller: _docUnit, hint: 'B-402'),
          const SizedBox(height: 8),
          ChipSelector(
            options: const ['TENANT_NOC', 'LEAVE_LICENSE', 'SALE_DEED', 'INDEMNITY', 'PET_LICENCE'],
            selected: _docKind,
            onSelect: (v) => setState(() => _docKind = v),
            accent: AppColors.blue,
          ),
          const SizedBox(height: 8),
          AppField(label: 'Title', controller: _docTitle, hint: 'NOC for tenant Jan 2027'),
          const SizedBox(height: 8),
          AppField(label: 'Expires on', controller: _docExpiry, hint: '2027-01-15'),
          const SizedBox(height: 10),
          AppButton(
            label: 'File document',
            icon: Icons.folder_copy_rounded,
            dense: true,
            gradient: AppGrad.cyan,
            busy: _busy,
            onPressed: _docTitle.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/ops/documents', {
                        'unit': _docUnit.text.trim(),
                        'kind': _docKind,
                        'title': _docTitle.text.trim(),
                        'expires_on': _docExpiry.text.trim(),
                      });
                      _toast('Document filed');
                      _docTitle.clear();
                      _docExpiry.clear();
                      _docUnit.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final d in _documents.take(5))
            KeyValue(label: '${d['unit'] ?? 'society'} · ${d['title']}', value: '${d['expires_on'] ?? 'no expiry'}'),
          if (_documents.isEmpty) Text('Vault is empty.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _amcCard() {
    return Glass(
      accent: _amcDue.isEmpty ? AppColors.emerald : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('AMC watch', style: AppText.h3.copyWith(fontSize: 14))),
              Pill(_amcDue.isEmpty ? 'all current' : '${_amcDue.length} due',
                  color: _amcDue.isEmpty ? AppColors.emerald : AppColors.amber),
            ],
          ),
          const SizedBox(height: 2),
          Text('Contracts are watched by end date, so the lift does not stop the day the contract ended.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Asset', controller: _amcAsset, hint: 'LIFT-2'),
          const SizedBox(height: 8),
          AppField(label: 'Vendor', controller: _amcVendor, hint: 'Otis'),
          const SizedBox(height: 8),
          AppField(label: 'Ends on', controller: _amcEnds, hint: '2027-01-05'),
          const SizedBox(height: 10),
          AppButton(
            label: 'Add contract',
            icon: Icons.build_rounded,
            dense: true,
            gradient: AppGrad.mint,
            busy: _busy,
            onPressed: _amcAsset.text.trim().isEmpty || _amcEnds.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/ops/amc', {
                        'asset': _amcAsset.text.trim(),
                        'vendor': _amcVendor.text.trim(),
                        'ends_on': _amcEnds.text.trim(),
                      });
                      _toast('Contract watched');
                      _amcAsset.clear();
                      _amcVendor.clear();
                      _amcEnds.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final a in _amcDue.take(5))
            KeyValue(
              label: '${a['asset']} · ${a['vendor'] ?? 'vendor'}',
              value: a['overdue'] == true ? '${a['days_left']}d overdue' : '${a['days_left']}d left',
            ),
          if (_amcDue.isEmpty) Text('No contract inside its reminder window.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _amenitiesCard() {
    return Glass(
      accent: AppColors.emerald,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Amenities with money attached', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_bookings.length} bookings', color: AppColors.emerald),
            ],
          ),
          const SizedBox(height: 2),
          Text('A slot is held only once it is paid, and a cancellation refunds by the rule the colony set.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Amenity', controller: _amnName, hint: 'Clubhouse Hall'),
          const SizedBox(height: 8),
          AppField(label: 'Fee ₹', controller: _amnFee, hint: '2500', keyboard: TextInputType.number),
          const SizedBox(height: 10),
          AppButton(
            label: 'Save amenity',
            icon: Icons.meeting_room_rounded,
            dense: true,
            gradient: AppGrad.mint,
            busy: _busy,
            onPressed: _amnName.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/amenities', {
                        'name': _amnName.text.trim(),
                        'fee_inr': int.tryParse(_amnFee.text.trim()) ?? 0,
                      });
                      _toast('Amenity saved');
                      _amnName.clear();
                    }),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in _amenities)
                Pill('${a['name']} · ₹${a['fee_inr']}', color: AppColors.emerald, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          for (final b in _bookings.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${b['amenity_name']} · ${b['unit']} · ${b['booked_for']} ${b['slot']}',
                            style: AppText.bodyStyle.copyWith(fontSize: 12)),
                        Text(
                          '₹${b['fee_inr']}${b['receipt_no'] != null ? ' · ${b['receipt_no']}' : ''}'
                          '${b['refund_rule'] != null ? ' · ${b['refund_rule']}' : ''}',
                          style: AppText.bodySmall.copyWith(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  Pill('${b['status']}',
                      color: b['status'] == 'CONFIRMED'
                          ? AppColors.emerald
                          : b['status'] == 'CANCELLED'
                              ? AppColors.faint
                              : AppColors.amber,
                      dense: true),
                  const SizedBox(width: 6),
                  if (b['status'] == 'PENDING_PAYMENT')
                    GhostButton(
                      label: 'Pay',
                      dense: true,
                      onPressed: () => _run(() async {
                        final out = await Api.post('/api/amenity-bookings/${b['id']}/pay', {'method': 'UPI'});
                        _toast('Receipt ${asMap(out['booking'])['receipt_no']}');
                      }),
                    )
                  else if (b['status'] == 'CONFIRMED')
                    GhostButton(
                      label: 'Cancel',
                      dense: true,
                      onPressed: () => _run(() async {
                        final out = await Api.post('/api/amenity-bookings/${b['id']}/cancel');
                        _toast('${out['rule']}');
                      }),
                    ),
                ],
              ),
            ),
          if (_bookings.isEmpty) Text('No booking yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _tankersCard() {
    return Glass(
      accent: AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Water tankers', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_tankers.length} logged', color: AppColors.cyan),
            ],
          ),
          const SizedBox(height: 2),
          Text('IS 10500: up to 500 mg/L accepted, up to 2,000 conditional, above that refused and not billed.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Tanker no', controller: _tankNo, hint: 'KA01-T4521', mono: true),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: AppField(label: 'Litres', controller: _tankLitres, keyboard: TextInputType.number)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'TDS ppm', controller: _tankTds, hint: '450', keyboard: TextInputType.number)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'pH', controller: _tankPh, keyboard: TextInputType.number)),
            ],
          ),
          const SizedBox(height: 8),
          AppField(label: 'Bill ₹', controller: _tankBill, hint: '4500', keyboard: TextInputType.number),
          const SizedBox(height: 10),
          AppButton(
            label: 'Log tanker',
            icon: Icons.water_drop_rounded,
            dense: true,
            busy: _busy,
            onPressed: _tankTds.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/water-tankers', {
                        'tanker_no': _tankNo.text.trim(),
                        'litres': int.tryParse(_tankLitres.text.trim()) ?? 0,
                        'tds_ppm': int.tryParse(_tankTds.text.trim()) ?? 0,
                        'ph': double.tryParse(_tankPh.text.trim()) ?? 0,
                        'billed_inr': int.tryParse(_tankBill.text.trim()) ?? 0,
                      });
                      final verdict = asMap(out['verdict']);
                      _toast('${verdict['verdict']}: ${verdict['reason']}');
                      _tankNo.clear();
                      _tankTds.clear();
                      _tankBill.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final t in _tankers.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${t['tanker_no'] ?? 'tanker'} · ${t['litres']} L · TDS ${t['tds_ppm']}',
                        style: AppText.bodyStyle.copyWith(fontSize: 12)),
                  ),
                  Pill('${t['verdict']}',
                      color: t['verdict'] == 'ACCEPTED'
                          ? AppColors.emerald
                          : t['verdict'] == 'CONDITIONAL'
                              ? AppColors.amber
                              : AppColors.red,
                      dense: true),
                ],
              ),
            ),
          if (_tankers.isEmpty) Text('No tanker logged yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }
}
