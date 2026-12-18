import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The resident's own daily ops: their parcel code, their papers, their clubhouse slot, their vote.
///
/// OWNER 18 Dec 2026: "ye sb flutter app mai add kiye". A resident should not have to ring the
/// guard to know a parcel came, and should not have to ask the secretary what a resolution said.
/// Everything here is scoped to the resident's own flat by the server, so a resident can read and
/// act on their own records and nobody else's.
class ResidentOpsTab extends StatefulWidget {
  const ResidentOpsTab({
    super.key,
    required this.unit,
    required this.residentName,
    required this.onChanged,
  });

  final String unit;
  final String residentName;
  final VoidCallback onChanged;

  @override
  State<ResidentOpsTab> createState() => _ResidentOpsTabState();
}

class _ResidentOpsTabState extends State<ResidentOpsTab> {
  bool _loading = true;
  bool _busy = false;
  String? _error;

  List<dynamic> _parcels = const [];
  List<dynamic> _documents = const [];
  List<dynamic> _amenities = const [];
  List<dynamic> _bookings = const [];
  List<dynamic> _consents = const [];
  List<dynamic> _meetings = const [];
  Map<String, dynamic> _paperwork = const {};
  List<dynamic> _myNocs = const [];
  Map<String, dynamic>? _result;

  final _otp = TextEditingController();
  final _docTitle = TextEditingController();
  final _docExpiry = TextEditingController();
  final _bookDate = TextEditingController();
  final _bookSlot = TextEditingController(text: '19:00-20:00');
  final _vehicleReg = TextEditingController();
  final _vehicleSlot = TextEditingController();

  String _docKind = 'TENANT_NOC';
  String _amenityId = '';
  String _meetingId = '';
  String _voteChoice = 'FOR';
  String _resolutionId = '';
  String _consentPurpose = 'CCTV_RECORDING';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _bookDate.text = '${now.year}-${now.month.toString().padLeft(2, '0')}-${(now.day + 1).toString().padLeft(2, '0')}';
    _load();
  }

  @override
  void dispose() {
    for (final c in [_otp, _docTitle, _docExpiry, _bookDate, _bookSlot, _vehicleReg, _vehicleSlot]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        Api.get('/api/ops/parcels'),
        Api.get('/api/ops/documents'),
        Api.get('/api/amenities'),
        Api.get('/api/amenity-bookings'),
        Api.get('/api/compliance/consent'),
        Api.get('/api/compliance/agm'),
        Api.myTenancy(),
      ]);
      final unit = widget.unit.toUpperCase();
      setState(() {
        _parcels = asList(results[0]['parcels']).where((p) => '${p['unit']}'.toUpperCase() == unit).toList();
        _documents = asList(results[1]['documents']);
        _amenities = asList(results[2]['amenities']);
        _bookings = asList(results[3]['bookings']);
        _consents = asList(results[4]['records']).where((c) => '${c['subject']}'.toUpperCase() == unit).toList();
        _meetings = asList(results[5]['meetings']);
        _paperwork = asMap(results[6]['paperwork'] ?? const {});
        _myNocs = asList(results[6]['nocs']);
        if (_amenityId.isEmpty && _amenities.isNotEmpty) _amenityId = '${_amenities.first['id']}';
        if (_meetingId.isEmpty && _meetings.isNotEmpty) _meetingId = '${_meetings.first['id']}';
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
          kicker: 'Flat ${widget.unit}',
          title: 'Your parcels, papers and clubhouse',
          subtitle: 'Everything here is your own flat only. The society cannot show you another flat, and you cannot act for one.',
        ),
        _parcelsCard(),
        const SizedBox(height: 12),
        _documentsCard(),
        const SizedBox(height: 12),
        _amenityCard(),
        const SizedBox(height: 12),
        _vehicleCard(),
        const SizedBox(height: 12),
        _paperworkCard(),
        const SizedBox(height: 12),
        _consentCard(),
        const SizedBox(height: 12),
        _voteCard(),
      ],
    );
  }

  Widget _parcelsCard() {
    return Glass(
      accent: _parcels.isEmpty ? AppColors.faint : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Parcels waiting for you', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_parcels.length}', color: _parcels.isEmpty ? AppColors.faint : AppColors.amber),
            ],
          ),
          const SizedBox(height: 2),
          Text('The guard releases a parcel only against the code below. Nobody else can collect it.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          if (_parcels.isEmpty)
            Text('Nothing at the gate right now.', style: AppText.bodySmall)
          else
            for (final p in _parcels)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${p['courier'] ?? 'Courier'}${p['awb'] != null ? ' · ${p['awb']}' : ''}',
                              style: AppText.bodyStyle.copyWith(fontSize: 12)),
                          Text('${p['received_at']}'.replaceFirst('T', ' ').substring(0, 16),
                              style: AppText.bodySmall.copyWith(fontSize: 10)),
                        ],
                      ),
                    ),
                    Pill('code ${p['otp']}', color: AppColors.amber),
                  ],
                ),
              ),
          if (_parcels.isNotEmpty) ...[
            const SizedBox(height: 6),
            AppField(label: 'Show the guard, or enter the code here', controller: _otp, hint: '3510', keyboard: TextInputType.number),
            const SizedBox(height: 8),
            AppButton(
              label: 'Mark collected',
              icon: Icons.inventory_2_rounded,
              dense: true,
              gradient: AppGrad.sun,
              busy: _busy,
              onPressed: _otp.text.trim().isEmpty || _parcels.isEmpty
                  ? null
                  : () => _run(() async {
                        await Api.post('/api/ops/parcels/${_parcels.first['id']}/collect', {'otp': _otp.text.trim()});
                        _toast('Collected. The gate has it on record.');
                        _otp.clear();
                      }),
            ),
          ],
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
          Text('Your papers', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Tenant NOC and licences sit in the society vault with an expiry the committee can see.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          ChipSelector(
            options: const ['TENANT_NOC', 'LEAVE_LICENSE', 'INDEMNITY', 'PET_LICENCE'],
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
            label: 'File it for my flat',
            icon: Icons.folder_copy_rounded,
            dense: true,
            busy: _busy,
            onPressed: _docTitle.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/ops/documents', {
                        'kind': _docKind,
                        'title': _docTitle.text.trim(),
                        'expires_on': _docExpiry.text.trim(),
                      });
                      _toast('Filed against ${widget.unit}');
                      _docTitle.clear();
                      _docExpiry.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final d in _documents.take(5))
            KeyValue(label: '${d['kind']} · ${d['title']}', value: '${d['expires_on'] ?? 'no expiry'}'),
          if (_documents.isEmpty) Text('No paper filed yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _amenityCard() {
    return Glass(
      accent: AppColors.emerald,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Book the clubhouse', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('A slot is held only once it is paid, and the receipt lands here. Cancel early and the refund is full.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          if (_amenities.isEmpty)
            Text('The society has not opened any amenity yet.', style: AppText.bodySmall)
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in _amenities)
                  GestureDetector(
                    onTap: () => setState(() => _amenityId = '${a['id']}'),
                    child: Pill(
                      '${a['name']} · ₹${a['fee_inr']}',
                      color: _amenityId == '${a['id']}' ? AppColors.emerald : AppColors.faint,
                      dense: true,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: AppField(label: 'Date', controller: _bookDate, hint: '2026-12-25')),
                const SizedBox(width: 8),
                Expanded(child: AppField(label: 'Slot', controller: _bookSlot, hint: '19:00-20:00')),
              ],
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Book this slot',
              icon: Icons.meeting_room_rounded,
              dense: true,
              gradient: AppGrad.mint,
              busy: _busy,
              onPressed: _amenityId.isEmpty
                  ? null
                  : () => _run(() async {
                        final out = await Api.post('/api/amenity-bookings', {
                          'amenity_id': _amenityId,
                          'booked_for': _bookDate.text.trim(),
                          'slot': _bookSlot.text.trim(),
                        });
                        final booking = asMap(out['booking']);
                        _toast('Held. Pay ₹${booking['fee_inr']} to confirm.');
                      }),
            ),
          ],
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
                        Text('${b['amenity_name']} · ${b['booked_for']} ${b['slot']}',
                            style: AppText.bodyStyle.copyWith(fontSize: 12)),
                        Text(
                          b['receipt_no'] != null
                              ? 'Receipt ${b['receipt_no']}'
                              : b['refund_rule'] != null
                                  ? '${b['refund_rule']}'
                                  : '₹${b['fee_inr']} due',
                          style: AppText.bodySmall.copyWith(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  if (b['status'] == 'PENDING_PAYMENT')
                    GhostButton(
                      label: 'Pay',
                      dense: true,
                      color: AppColors.emerald,
                      // OWNER 18 Dec 2026: a clubhouse slot is a real charge, so it is paid
                      // through Razorpay and confirmed by the server, not flipped locally.
                      onPressed: () => _run(() async {
                        final order = await Api.razorpayOrder(
                          purpose: 'amenity',
                          refId: '${b['id']}',
                          unit: '${b['unit'] ?? ''}',
                        );
                        final orderRef = '${order['order_ref'] ?? ''}';
                        await launchUrl(
                          Uri.parse(Api.razorpayCheckoutUrl(orderRef)),
                          mode: LaunchMode.externalApplication,
                        );
                        Map<String, dynamic> status = {};
                        for (var i = 0; i < 40; i++) {
                          await Future<void>.delayed(const Duration(seconds: 3));
                          status = await Api.razorpayOrderStatus(orderRef);
                          final state = '${status['status'] ?? ''}';
                          if (state == 'paid' || state == 'failed') break;
                        }
                        _toast('${status['status'] ?? ''}' == 'paid'
                            ? 'Confirmed · receipt ${status['receipt_no'] ?? orderRef}'
                            : 'Not paid yet. The slot stays held until it is paid.');
                      }),
                    )
                  else if (b['status'] == 'CONFIRMED')
                    GhostButton(
                      label: 'Cancel',
                      dense: true,
                      color: AppColors.amber,
                      onPressed: () => _run(() async {
                        final out = await Api.post('/api/amenity-bookings/${b['id']}/cancel');
                        _toast('${out['rule']}');
                      }),
                    )
                  else
                    Pill('${b['status']}', color: AppColors.faint, dense: true),
                ],
              ),
            ),
          if (_bookings.isEmpty) Text('No booking yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _vehicleCard() {
    return Glass(
      accent: AppColors.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('My vehicle and parking', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Registered against your flat. A slot that already belongs to another flat is refused.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Registration', controller: _vehicleReg, hint: 'KA 01 AB 1234', mono: true),
          const SizedBox(height: 8),
          AppField(label: 'Parking slot', controller: _vehicleSlot, hint: 'P-14'),
          const SizedBox(height: 10),
          AppButton(
            label: 'Register my vehicle',
            icon: Icons.directions_car_rounded,
            dense: true,
            gradient: AppGrad.violet,
            busy: _busy,
            onPressed: _vehicleReg.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/ops/vehicles', {
                        'reg_no': _vehicleReg.text.trim(),
                        'parking_slot': _vehicleSlot.text.trim(),
                      });
                      _toast('Vehicle registered to ${widget.unit}');
                      _vehicleReg.clear();
                      _vehicleSlot.clear();
                    }),
          ),
        ],
      ),
    );
  }

  /// The flat's own paperwork: is the agreement current, is the police verification valid, and can I
  /// ask the committee for an NOC without walking to the office.
  Widget _paperworkCard() {
    final flags = asList(_paperwork['flags']);
    final clear = _paperwork['clear'] == true;
    final agreement = _paperwork['agreement'] as Map<String, dynamic>?;
    final verification = _paperwork['verification'] as Map<String, dynamic>?;
    return Glass(
      accent: clear ? AppColors.emerald : flags.isEmpty ? AppColors.faint : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Your flat paperwork', style: AppText.h3.copyWith(fontSize: 14))),
              Pill(clear ? 'current' : '${flags.length} to fix',
                  color: clear ? AppColors.emerald : flags.isEmpty ? AppColors.faint : AppColors.amber),
            ],
          ),
          const SizedBox(height: 2),
          Text('Agreement aur police verification ki validity society ke register se aati hai.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 8),
          KeyValue(label: 'Agreement', value: agreement == null ? 'not on file' : '${agreement['start_on']} → ${agreement['end_on']}'),
          KeyValue(label: 'Police verification', value: verification == null ? 'not on file' : '${verification['state']} · till ${verification['expires_on']}'),
          if (flags.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(flags.map((f) => '$f'.replaceAll('_', ' ').toLowerCase()).join(', '),
                style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.amber)),
          ],
          if (_myNocs.isNotEmpty) ...[
            const SizedBox(height: 6),
            ..._myNocs.take(3).map((noc) => Text('NOC ${noc['kind']} · ${noc['status']}',
                style: AppText.bodySmall.copyWith(fontSize: 11))),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: GhostButton(
              label: 'Request an NOC',
              icon: Icons.request_quote_rounded,
              dense: true,
              color: AppColors.cyan,
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await Api.requestNoc(kind: 'rent', reason: 'requested from the resident app');
                        _toast('NOC request committee ke paas chali gayi.');
                      }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _consentCard() {
    return Glass(
      accent: AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('My data consent', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Give or withdraw consent for one purpose. A withdrawal is honoured, not just stored.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          ChipSelector(
            options: const ['CCTV_RECORDING', 'BIOMETRIC_ATTENDANCE', 'APP_NOTIFICATIONS'],
            selected: _consentPurpose,
            onSelect: (v) => setState(() => _consentPurpose = v),
            accent: AppColors.cyan,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Give consent',
            icon: Icons.verified_user_rounded,
            dense: true,
            busy: _busy,
            onPressed: () => _run(() async {
              await Api.post('/api/compliance/consent', {'purpose': _consentPurpose});
              _toast('Consent recorded for $_consentPurpose');
            }),
          ),
          const SizedBox(height: 8),
          for (final c in _consents.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text('${c['purpose']}', style: AppText.bodyStyle.copyWith(fontSize: 12))),
                  if (c['withdrawn_at'] != null)
                    Pill('withdrawn', color: AppColors.faint, dense: true)
                  else
                    GhostButton(
                      label: 'Withdraw',
                      dense: true,
                      color: AppColors.amber,
                      onPressed: () => _run(() async {
                        await Api.post('/api/compliance/consent/${c['id']}/withdraw');
                        _toast('Withdrawn');
                      }),
                    ),
                ],
              ),
            ),
          if (_consents.isEmpty) Text('No consent given yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _voteCard() {
    return Glass(
      accent: AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Vote in the meeting', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('One vote per flat. You can change it while the meeting is open, and the last vote stands.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          if (_meetings.isEmpty)
            Text('No meeting is open right now.', style: AppText.bodySmall)
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in _meetings)
                  GestureDetector(
                    onTap: () => _run(() async {
                      final out = await Api.get('/api/compliance/agm/${m['id']}/result');
                      final rows = asList(asMap(out)['resolutions']);
                      setState(() {
                        _meetingId = '${m['id']}';
                        _result = asMap(out);
                        _resolutionId = rows.isEmpty ? '' : '${rows.first['resolution_id']}';
                      });
                    }),
                    child: Pill(
                      '${m['title']} · ${m['status']}',
                      color: _meetingId == '${m['id']}' ? AppColors.amber : AppColors.faint,
                      dense: true,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            GhostButton(
              label: 'Load the resolutions',
              icon: Icons.refresh_rounded,
              onPressed: _meetingId.isEmpty
                  ? null
                  : () => _run(() async {
                        final out = await Api.get('/api/compliance/agm/$_meetingId/result');
                        final rows = asList(asMap(out)['resolutions']);
                        setState(() {
                          _result = asMap(out);
                          _resolutionId = rows.isEmpty ? '' : '${rows.first['resolution_id']}';
                        });
                      }),
            ),
            if (_result != null) ...[
              const SizedBox(height: 10),
              for (final r in asList(_result!['resolutions']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${r['text']}', style: AppText.bodyStyle.copyWith(fontSize: 12)),
                            Text('${r['for']} for · ${r['against']} against · ${r['percent_for']}%',
                                style: AppText.bodySmall.copyWith(fontSize: 10)),
                          ],
                        ),
                      ),
                      Pill('${r['kind']}', color: AppColors.violet, dense: true),
                      const SizedBox(width: 6),
                      GhostButton(
                        label: 'Select',
                        dense: true,
                        onPressed: () => setState(() => _resolutionId = '${r['resolution_id']}'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              ChipSelector(
                options: const ['FOR', 'AGAINST', 'ABSTAIN'],
                selected: _voteChoice,
                onSelect: (v) => setState(() => _voteChoice = v),
                accent: AppColors.emerald,
              ),
              const SizedBox(height: 8),
              AppButton(
                label: 'Cast my vote for ${widget.unit}',
                icon: Icons.how_to_vote_rounded,
                dense: true,
                gradient: AppGrad.mint,
                busy: _busy,
                onPressed: _resolutionId.isEmpty
                    ? null
                    : () => _run(() async {
                          await Api.post('/api/compliance/agm/resolution/$_resolutionId/vote', {
                            'unit': widget.unit,
                            'choice': _voteChoice,
                          });
                          final out = await Api.get('/api/compliance/agm/$_meetingId/result');
                          setState(() => _result = asMap(out));
                          _toast('Vote recorded as $_voteChoice for ${widget.unit}');
                        }),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
