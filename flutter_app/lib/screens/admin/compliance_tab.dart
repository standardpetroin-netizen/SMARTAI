import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// India compliance, in the app.
///
/// OWNER 18 Dec 2026: "ye sb flutter app mai add kiye". A secretary reads a resolution out of a
/// phone, and a guard is the one who takes the TDS reading, so these registers cannot live only on
/// the website. Same server contract as the panel: /api/compliance/*.
///
/// What is enforced rather than merely recorded:
///   - a drone cannot take off without a DigitalSky NPNT permission artifact, or above 400 ft,
///   - an exported CCTV clip carries a SHA-256 and can be re-checked later,
///   - consent has a purpose and a withdrawal,
///   - a vote is one per flat, ordinary 50% and special 75%, and closing a meeting is one way.
class ComplianceTab extends StatefulWidget {
  const ComplianceTab({super.key, required this.onChanged});

  final VoidCallback onChanged;

  @override
  State<ComplianceTab> createState() => _ComplianceTabState();
}

class _ComplianceTabState extends State<ComplianceTab> {
  bool _busy = false;
  bool _loading = true;
  String? _error;

  List<dynamic> _flights = const [];
  List<dynamic> _hours = const [];
  List<dynamic> _custody = const [];
  List<dynamic> _consent = const [];
  List<dynamic> _meetings = const [];
  Map<String, dynamic>? _result;

  final _permission = TextEditingController();
  final _pilot = TextEditingController();
  final _altitude = TextEditingController(text: '300');
  final _area = TextEditingController();
  final _camera = TextEditingController(text: 'CAM-04');
  final _incident = TextEditingController();
  final _handedTo = TextEditingController();
  final _clipBytes = TextEditingController();
  final _verifyBytes = TextEditingController();
  final _consentSubject = TextEditingController();
  final _meetingTitle = TextEditingController();
  final _resolution = TextEditingController();
  final _voteUnit = TextEditingController();
  final _resolutionId = TextEditingController();

  String _consentPurpose = 'CCTV_RECORDING';
  String _resolutionKind = 'ORDINARY';
  String _meetingId = '';
  String _voteChoice = 'FOR';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _permission, _pilot, _altitude, _area, _camera, _incident, _handedTo, _clipBytes, _verifyBytes,
      _consentSubject, _meetingTitle, _resolution, _voteUnit, _resolutionId,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        Api.get('/api/compliance/drone/logbook'),
        Api.get('/api/compliance/cctv/custody'),
        Api.get('/api/compliance/consent'),
        Api.get('/api/compliance/agm'),
      ]);
      setState(() {
        _flights = asList(results[0]['flights']);
        _hours = asList(results[0]['hours']);
        _custody = asList(results[1]['records']);
        _consent = asList(results[2]['records']);
        _meetings = asList(results[3]['meetings']);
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

  int get _minutesFlown => _hours.fold<int>(0, (sum, h) => sum + (int.tryParse('${h['minutes']}') ?? 0));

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
          kicker: 'Compliance',
          title: 'The file an inspection asks for',
          subtitle: 'DGCA logbook, CCTV chain of custody, DPDP consent and the AGM vote, on the phone.',
          trailing: Pill('${_flights.length} flights · $_minutesFlown min', color: AppColors.cyan),
        ),
        _droneCard(),
        const SizedBox(height: 12),
        _custodyCard(),
        const SizedBox(height: 12),
        _consentCard(),
        const SizedBox(height: 12),
        _agmCard(),
        const SizedBox(height: 12),
        Glass(
          accent: AppColors.amber,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'These registers record what the society asserts and enforce the checks above. They do not talk to '
                  'DigitalSky on their own (that needs the operator DGCA login) and they do not replace a statutory audit.',
                  style: AppText.bodySmall.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _droneCard() {
    return Glass(
      accent: AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('DGCA drone logbook', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('No NPNT permission artifact, no takeoff. Above 400 ft AGL is refused too.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'NPNT permission id', controller: _permission, hint: 'NPNT-2026-88AB', mono: true),
          const SizedBox(height: 8),
          AppField(label: 'Pilot', controller: _pilot, hint: 'Vikram Singh'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: AppField(label: 'Max altitude ft', controller: _altitude, keyboard: TextInputType.number)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'Area', controller: _area, hint: 'Tower A perimeter')),
            ],
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Log takeoff',
            icon: Icons.flight_takeoff_rounded,
            dense: true,
            busy: _busy,
            onPressed: _permission.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/compliance/drone/takeoff', {
                        'permission_id': _permission.text.trim(),
                        'pilot_name': _pilot.text.trim(),
                        'max_altitude_ft': int.tryParse(_altitude.text.trim()) ?? 0,
                        'area_label': _area.text.trim(),
                      });
                      _toast('Flight ${asMap(out['flight'])['id']} logged');
                      _permission.clear();
                      _area.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final f in _flights.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${f['drone_id']} · ${f['permission_id']}',
                            style: AppText.bodyStyle.copyWith(fontSize: 12)),
                        Text('${f['takeoff_at']}'.replaceFirst('T', ' ').substring(0, 16),
                            style: AppText.bodySmall.copyWith(fontSize: 10)),
                      ],
                    ),
                  ),
                  if (f['status'] == 'IN_FLIGHT')
                    GhostButton(
                      label: 'Land',
                      dense: true,
                      color: AppColors.emerald,
                      onPressed: () => _run(() async {
                        await Api.post('/api/compliance/drone/${f['id']}/land');
                        _toast('Landing logged');
                      }),
                    )
                  else
                    Pill('${f['status']}', color: AppColors.emerald, dense: true),
                ],
              ),
            ),
          if (_flights.isEmpty) Text('No flight logged yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _custodyCard() {
    return Glass(
      accent: AppColors.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('CCTV chain of custody', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Every export stores a SHA-256 and who received it, so a clip given to the police can be proven unchanged.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: AppField(label: 'Camera', controller: _camera)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'Incident', controller: _incident, hint: 'INC-0417')),
            ],
          ),
          const SizedBox(height: 8),
          AppField(label: 'Handed to', controller: _handedTo, hint: 'SI Rakesh, PS Indiranagar'),
          const SizedBox(height: 8),
          AppField(label: 'Clip bytes (hashed, not stored)', controller: _clipBytes, hint: 'paste the clip checksum input'),
          const SizedBox(height: 10),
          AppButton(
            label: 'File export',
            icon: Icons.shield_rounded,
            dense: true,
            gradient: AppGrad.violet,
            busy: _busy,
            onPressed: _clipBytes.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/compliance/cctv/custody', {
                        'camera_id': _camera.text.trim(),
                        'incident_id': _incident.text.trim(),
                        'handed_to': _handedTo.text.trim(),
                        'content': _clipBytes.text.trim(),
                        'bytes': _clipBytes.text.length,
                      });
                      _toast('Filed · ${'${asMap(out['custody'])['sha256']}'.substring(0, 16)}…');
                      _clipBytes.clear();
                    }),
          ),
          const SizedBox(height: 8),
          AppField(label: 'Re-check a clip', controller: _verifyBytes, hint: 'paste the same bytes to verify'),
          const SizedBox(height: 8),
          for (final c in _custody.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${c['camera_id']} · ${c['incident_id'] ?? 'no incident'}',
                            style: AppText.bodyStyle.copyWith(fontSize: 12)),
                        Text('${c['handed_to'] ?? 'file'}', style: AppText.bodySmall.copyWith(fontSize: 10)),
                      ],
                    ),
                  ),
                  GhostButton(
                    label: 'Verify',
                    dense: true,
                    onPressed: _verifyBytes.text.trim().isEmpty
                        ? null
                        : () => _run(() async {
                              final out = await Api.post('/api/compliance/cctv/custody/${c['id']}/verify', {
                                'content': _verifyBytes.text.trim(),
                              });
                              _toast(out['match'] == true
                                  ? 'Unchanged: the hash is identical'
                                  : 'Mismatch: the bytes differ from the export');
                            }),
                  ),
                ],
              ),
            ),
          if (_custody.isEmpty) Text('No clip exported yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _consentCard() {
    return Glass(
      accent: AppColors.emerald,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('DPDP consent register', style: AppText.h3.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text('Purpose, when it was given, when it was withdrawn.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'Subject (flat or name)', controller: _consentSubject, hint: 'B-402'),
          const SizedBox(height: 8),
          ChipSelector(
            options: const ['CCTV_RECORDING', 'BIOMETRIC_ATTENDANCE', 'APP_NOTIFICATIONS', 'VISITOR_PHOTO'],
            selected: _consentPurpose,
            onSelect: (v) => setState(() => _consentPurpose = v),
            accent: AppColors.emerald,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Record consent',
            icon: Icons.verified_user_rounded,
            dense: true,
            gradient: AppGrad.mint,
            busy: _busy,
            onPressed: _consentSubject.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      await Api.post('/api/compliance/consent', {
                        'subject': _consentSubject.text.trim(),
                        'purpose': _consentPurpose,
                      });
                      _toast('Consent recorded');
                      _consentSubject.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final c in _consent.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${c['subject']} · ${c['purpose']}',
                        style: AppText.bodyStyle.copyWith(fontSize: 12)),
                  ),
                  if (c['withdrawn_at'] != null)
                    Pill('withdrawn', color: AppColors.faint, dense: true)
                  else
                    GhostButton(
                      label: 'Withdraw',
                      dense: true,
                      color: AppColors.amber,
                      onPressed: () => _run(() async {
                        await Api.post('/api/compliance/consent/${c['id']}/withdraw');
                        _toast('Withdrawal recorded');
                      }),
                    ),
                ],
              ),
            ),
          if (_consent.isEmpty) Text('No consent recorded yet.', style: AppText.bodySmall),
        ],
      ),
    );
  }

  Widget _agmCard() {
    return Glass(
      accent: AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('AGM e-voting', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('${_meetings.length} meetings', color: AppColors.amber),
            ],
          ),
          const SizedBox(height: 2),
          Text('One vote per flat, ordinary 50%, special 75%. Closing is one way.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          AppField(label: 'New meeting', controller: _meetingTitle, hint: 'AGM 2026-27'),
          const SizedBox(height: 8),
          AppButton(
            label: 'Open meeting',
            icon: Icons.gavel_rounded,
            dense: true,
            gradient: AppGrad.sun,
            busy: _busy,
            onPressed: _meetingTitle.text.trim().isEmpty
                ? null
                : () => _run(() async {
                      final out = await Api.post('/api/compliance/agm', {'title': _meetingTitle.text.trim()});
                      _meetingId = '${asMap(out['meeting'])['id']}';
                      _toast('Meeting opened');
                      _meetingTitle.clear();
                    }),
          ),
          const SizedBox(height: 8),
          for (final m in _meetings.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _meetingId = '${m['id']}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m['title']}',
                            style: AppText.bodyStyle.copyWith(
                              fontSize: 12,
                              color: _meetingId == '${m['id']}' ? AppColors.cyan : AppColors.text,
                            ),
                          ),
                          Text('${m['held_on']}'.split('T').first,
                              style: AppText.bodySmall.copyWith(fontSize: 10)),
                        ],
                      ),
                    ),
                  ),
                  Pill('${m['status']}', color: m['status'] == 'OPEN' ? AppColors.amber : AppColors.emerald, dense: true),
                  const SizedBox(width: 6),
                  GhostButton(
                    label: 'Result',
                    dense: true,
                    onPressed: () => _run(() async {
                      final out = await Api.get('/api/compliance/agm/${m['id']}/result');
                      final rows = asList(asMap(out)['resolutions']);
                      if (rows.isNotEmpty) _resolutionId.text = '${rows.first['resolution_id']}';
                      setState(() => _result = asMap(out));
                    }),
                  ),
                  if (m['status'] == 'OPEN') ...[
                    const SizedBox(width: 6),
                    GhostButton(
                      label: 'Close',
                      dense: true,
                      color: AppColors.red,
                      onPressed: () => _run(() async {
                        final out = await Api.post('/api/compliance/agm/${m['id']}/close');
                        setState(() => _result = asMap(out));
                        _toast('Meeting closed');
                      }),
                    ),
                  ],
                ],
              ),
            ),
          if (_meetings.isEmpty) Text('No meeting opened yet.', style: AppText.bodySmall),
          if (_meetingId.isNotEmpty) ...[
            const SizedBox(height: 10),
            AppField(label: 'Resolution for the selected meeting', controller: _resolution, hint: 'Approve lift AMC renewal'),
            const SizedBox(height: 8),
            ChipSelector(
              options: const ['ORDINARY', 'SPECIAL'],
              selected: _resolutionKind,
              onSelect: (v) => setState(() => _resolutionKind = v),
              accent: AppColors.amber,
            ),
            const SizedBox(height: 8),
            GhostButton(
              label: 'Add resolution',
              icon: Icons.playlist_add_rounded,
              onPressed: _resolution.text.trim().isEmpty
                  ? null
                  : () => _run(() async {
                        await Api.post('/api/compliance/agm/$_meetingId/resolutions', {
                          'text': _resolution.text.trim(),
                          'kind': _resolutionKind,
                        });
                        _toast('Resolution added');
                        _resolution.clear();
                      }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: AppField(label: 'Vote as flat', controller: _voteUnit, hint: 'A-101')),
                const SizedBox(width: 8),
                Expanded(
                  child: AppField(
                    label: 'Resolution id',
                    controller: _resolutionId,
                    hint: 'from the result card',
                    mono: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ChipSelector(
              options: const ['FOR', 'AGAINST', 'ABSTAIN'],
              selected: _voteChoice,
              onSelect: (v) => setState(() => _voteChoice = v),
              accent: AppColors.emerald,
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Cast vote',
              icon: Icons.how_to_vote_rounded,
              dense: true,
              gradient: AppGrad.mint,
              busy: _busy,
              onPressed: _resolutionId.text.trim().isEmpty || _voteUnit.text.trim().isEmpty
                  ? null
                  : () => _run(() async {
                        await Api.post('/api/compliance/agm/resolution/${_resolutionId.text.trim()}/vote', {
                          'unit': _voteUnit.text.trim(),
                          'choice': _voteChoice,
                        });
                        final out = await Api.get('/api/compliance/agm/$_meetingId/result');
                        setState(() => _result = asMap(out));
                        _toast('Vote recorded as $_voteChoice');
                      }),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.inkSoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Eligible flats ${_result!['eligible_flats']} · quorum ${_result!['quorum_met'] == true ? 'met' : 'not met'}',
                    style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.textSoft),
                  ),
                  const SizedBox(height: 6),
                  for (final r in asList(_result!['resolutions']))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text('${r['text']}',
                                    style: AppText.bodyStyle.copyWith(fontSize: 12)),
                              ),
                              Pill(
                                '${r['passed'] == true ? 'passed' : 'failed'} · ${r['percent_for']}%',
                                color: r['passed'] == true ? AppColors.emerald : AppColors.red,
                                dense: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: ((double.tryParse('${r['percent_for']}') ?? 0) / 100).clamp(0, 1),
                              minHeight: 4,
                              backgroundColor: AppColors.line,
                              valueColor: AlwaysStoppedAnimation(
                                r['passed'] == true ? AppColors.emerald : AppColors.red,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${r['for']} for · ${r['against']} against · ${r['abstain']} abstain · needs ${r['threshold_percent']}%',
                            style: AppText.bodySmall.copyWith(fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  if (asList(_result!['resolutions']).isEmpty)
                    Text('No resolution on this meeting yet.', style: AppText.bodySmall),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
