import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_service.dart';
import '../services/photo.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/alarm_siren.dart';
import '../widgets/kit.dart';
import '../widgets/voice_input_button.dart';
import 'cctv_screen.dart';

class GateTerminalScreen extends StatefulWidget {
  const GateTerminalScreen({super.key});

  @override
  State<GateTerminalScreen> createState() => _GateTerminalScreenState();
}

class _GateTerminalScreenState extends State<GateTerminalScreen> {
  late Future<_GateData> _future = _load();

  /// OWNER 17 Dec: "guard ke app mai facial recognition and geo fencing hoga usko alarm bajega agar
  /// wo inko follow ni kr raha yaa koi security breach hua hai". The terminal polls its own profile
  /// and the alert board; a geofence drift or a fresh ACTIVE alarm rings on the device itself.
  Timer? _watch;
  String _lastAlertId = '';
  bool _alarmRinging = false;
  final _otpController = TextEditingController();
  bool _verifying = false;
  int _radarView = 0;

  Future<_GateData> _load() async {
    final results = await Future.wait([
      Api.guardProfile(),
      Api.checkpoints(),
      Api.alerts(),
      Api.invites(),
      Api.deliveries(),
      Api.visitors(),
      Api.guardVerifications(),
    ]);
    return _GateData(
      profile: asMap(results[0]),
      checkpoints: asList(results[1]),
      alerts: asList(results[2]),
      invites: asList(results[3]),
      deliveries: asList(results[4]),
      visitors: asList(results[5]),
      verifications: asList(results[6]),
    );
  }

  @override
  void initState() {
    super.initState();
    _watch = Timer.periodic(const Duration(seconds: 20), (_) => _watchBreach());
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  /// Rings the device: a double haptic pulse plus the system alert tone, repeated while the
  /// condition holds. Deliberately simple, so it works with the phone locked in a pocket.
  Future<void> _ring() async {
    if (_alarmRinging) return;
    _alarmRinging = true;
    for (var i = 0; i < 4 && mounted; i++) {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 550));
    }
    _alarmRinging = false;
  }

  void _refresh() => setState(() => _future = _load());

  Future<void> _watchBreach() async {
    try {
      final profile = asMap(await Api.guardProfile());
      final inside = boolOf(profile, 'is_within_geofence', true);
      final alerts = asList(await Api.alerts());
      final active = alerts.where((a) => s(a, 'status') == 'ACTIVE').toList();
      final newest = active.isEmpty ? '' : s(asMap(active.first), 'id');
      final fresh = newest.isNotEmpty && newest != _lastAlertId;
      if (fresh) _lastAlertId = newest;
      if ((!inside || fresh) && mounted) {
        await _ring();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.red,
            content: Text(!inside
                ? 'Geofence breach: you are away from your post. Report back immediately.'
                : 'Security alarm: ${s(asMap(active.first), 'description', 'breach reported')}'),
          ),
        );
        _refresh();
      }
    } catch (_) {
      // Offline is not a breach.
    }
  }

  String get _guardName => 'Ram Singh';

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      kicker: 'term.gate.kicker'.tr,
      title: 'term.gate.title'.tr,
      subtitle: 'term.gate.subtitle'.tr,
      onBack: () => Navigator.of(context).pop(),
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: 20, color: AppColors.muted),
          tooltip: 'Refresh terminal',
        ),
      ],
      body: AsyncView<_GateData>(
        future: _future,
        onRetry: _refresh,
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AlarmSirenBar(by: s(data.profile, 'badge_number', 'Gate 01')),
            _GuardCard(
              profile: data.profile,
              onDutyToggle: () => _toggleDuty(data),
              onDrift: () => _pingLocation(data),
              onFaceVerify: () => _verifyFace(data),
            ),
            const SizedBox(height: 12),
            _VigilanceTimer(
              dueMinutes: numOf(data.profile, 'next_verification_due_minutes', 60).toInt(),
              lastVerified: s(data.profile, 'last_face_verified_at', '—'),
              status: s(data.profile, 'face_verification_status', 'VERIFIED'),
              onVerify: () => _verifyFace(data),
            ),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Real-time confidence radar',
              kicker: 'Perimeter geofence',
              subtitle: 'Guard position against gate posts, towers and clubhouse',
              trailing: Pill(
                boolOf(data.profile, 'is_within_geofence', true) ? 'Inside ±3m' : 'Drifted',
                color: boolOf(data.profile, 'is_within_geofence', true) ? AppColors.emerald : AppColors.red,
                dense: true,
              ),
            ),
            Glass(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  SizedBox(
                    height: 250,
                    child: CustomPaint(
                      painter: _RadarPainter(
                        view: _radarView,
                        inside: boolOf(data.profile, 'is_within_geofence', true),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ChipSelector(
                          options: const ['Blueprint', 'Satellite', 'Drone'],
                          selected: const ['Blueprint', 'Satellite', 'Drone'][_radarView],
                          onSelect: (v) => setState(() => _radarView = ['Blueprint', 'Satellite', 'Drone'].indexOf(v)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionTitle(title: 'Gate & perimeter cameras', kicker: 'Live footage', subtitle: 'Feeds mapped by your colony admin'),
            const SizedBox(height: 10),
            const CctvStrip(limit: 3, title: 'Live gate cameras'),
            const SizedBox(height: 18),
            SectionTitle(title: 'Emergency dispatch', kicker: 'One-tap alert'),
            AlertStrip(
              title: 'Forced entry / intrusion',
              message: 'Jabardasti ghusne par turant alert bhejein',
              detail: 'Chief Security Officer, RWA committee and drone command are notified with your GPS location.',
              actions: [
                AppButton(
                  label: 'Report theft / forced entry',
                  icon: Icons.campaign_rounded,
                  gradient: AppGrad.rose,
                  dense: true,
                  onPressed: () => _raiseAlarm(data),
                ),
                if (ColonySession.isAdmin)
                  GhostButton(
                    label: 'Panic drone dispatch',
                    icon: Icons.flight_takeoff_rounded,
                    color: AppColors.violet,
                    dense: true,
                    onPressed: () => _dispatchDrone(context),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SectionTitle(
              title: 'Active society alerts',
              kicker: 'Incident board',
              trailing: Pill('${data.alerts.where((a) => s(a, 'status') == 'ACTIVE').length} active', color: AppColors.red, dense: true),
            ),
            if (data.alerts.where((a) => s(a, 'status') == 'ACTIVE').isEmpty)
              const EmptyBlock(message: 'No active alert. Perimeter is quiet.')
            else
              ...data.alerts.where((a) => s(a, 'status') == 'ACTIVE').map((alert) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _AlertCard(alert: alert, onResolve: () => _resolveAlert(alert)),
                  )),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Checkpoint rounds',
              kicker: 'NFC · QR · geofence',
              subtitle: 'Scan each post to complete the patrol round',
              trailing: Pill(
                '${data.checkpoints.where((c) => s(c, 'status') == 'cleared').length}/${data.checkpoints.length} cleared',
                color: AppColors.cyan,
                dense: true,
              ),
            ),
            Glass(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  LevelBar(
                    value: data.checkpoints.isEmpty
                        ? 0
                        : data.checkpoints.where((c) => s(c, 'status') == 'cleared').length / data.checkpoints.length,
                    color: AppColors.cyan,
                    showThreshold: false,
                  ),
                  const SizedBox(height: 12),
                  ...data.checkpoints.map((cp) => _CheckpointRow(
                        checkpoint: cp,
                        onScan: () => _scan(cp),
                      )),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Staff pass, parcel, tanker',
              kicker: 'Gate desk',
              subtitle: 'What the guard actually does: scan a pass, release a parcel against its code, take the tanker TDS',
            ),
            _GateDeskCard(onChanged: _refresh),
            const SizedBox(height: 18),
            SectionTitle(title: 'Visitor OTP intercom', kicker: 'Barrier control', subtitle: 'Enter the 4-digit code the resident shared'),
            Glass(
              padding: const EdgeInsets.all(14),
              accent: AppColors.emerald,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _otpController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                          style: AppText.monoStyle.copyWith(fontSize: 22, letterSpacing: 10, color: AppColors.text, fontWeight: FontWeight.w800),
                          textAlign: TextAlign.center,
                          decoration: const InputDecoration(hintText: '0000'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      AppButton(
                        label: 'Verify & open',
                        icon: Icons.lock_open_rounded,
                        gradient: AppGrad.mint,
                        busy: _verifying,
                        onPressed: _verifying ? null : () => _verifyOtp(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('QUICK SAMPLE OTPs', style: AppText.monoStyle.copyWith(fontSize: 8.5, letterSpacing: 1.2, color: AppColors.faint)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: data.invites
                        .where((i) => s(i, 'status') != 'Admitted')
                        .take(4)
                        .map((i) => GestureDetector(
                              onTap: () => setState(() => _otpController.text = s(i, 'otp_code')),
                              child: StatChip(
                                label: s(i, 'visitor_name', 'Guest'),
                                value: s(i, 'otp_code', '----'),
                                color: AppColors.emerald,
                                icon: Icons.pin_rounded,
                              ),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      GhostButton(
                        label: 'Register visitor',
                        icon: Icons.person_add_alt_rounded,
                        dense: true,
                        color: AppColors.cyan,
                        onPressed: () => _registerVisitor(context),
                      ),
                      const SizedBox(width: 8),
                      GhostButton(
                        label: 'Admit courier',
                        icon: Icons.inventory_2_rounded,
                        dense: true,
                        color: AppColors.violet,
                        onPressed: () => _admitCourier(context, data),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionTitle(
              title: 'Inside the township',
              kicker: 'Live headcount',
              trailing: Pill('${data.visitors.where((v) => s(v, 'status') == 'Inside').length} inside', color: AppColors.violet, dense: true),
            ),
            ...data.visitors.where((v) => s(v, 'status') == 'Inside').map((v) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Glass(
                    padding: const EdgeInsets.all(12),
                    radius: AppRadius.md,
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppColors.violet.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: AppColors.violet.withValues(alpha: 0.28)),
                          ),
                          alignment: Alignment.center,
                          child: Text(initials(s(v, 'visitor_name', 'V')),
                              style: AppText.monoStyle.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.violet)),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s(v, 'visitor_name', 'Visitor'),
                                  style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                              Text(
                                '${s(v, 'visitor_type', 'Guest')} → ${s(v, 'unit', '—')} · ${s(v, 'entry_gate', 'Gate 01')}',
                                style: AppText.bodySmall.copyWith(fontSize: 10.5),
                              ),
                            ],
                          ),
                        ),
                        GhostButton(label: 'Mark exit', dense: true, color: AppColors.red, onPressed: () => _markExit(v)),
                      ],
                    ),
                  ),
                )),
            const SizedBox(height: 18),
            SectionTitle(title: 'Face verification log', kicker: 'Biometric audit'),
            ...data.verifications.take(4).map((log) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Glass(
                    padding: const EdgeInsets.all(12),
                    radius: AppRadius.md,
                    child: Row(
                      children: [
                        Icon(
                          s(log, 'status') == 'PASSED' ? Icons.verified_user_rounded : Icons.gpp_bad_rounded,
                          size: 16,
                          color: s(log, 'status') == 'PASSED' ? AppColors.emerald : AppColors.red,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${s(log, 'guard_name', 'Guard')} · ${numOf(log, 'match_score').toStringAsFixed(1)}% match',
                                  style: AppText.bodyStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                              Text(prettyDateTime(s(log, 'verified_at')), style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                            ],
                          ),
                        ),
                        Pill(s(log, 'status', 'PASSED'), dense: true),
                      ],
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleDuty(_GateData data) async {
    final online = boolOf(data.profile, 'is_online', true);
    try {
      await Api.setDutyStatus(online: !online);
      _refresh();
      if (mounted) {
        online ? toastWarn(context, 'Marked off duty. Shift handover logged.') : toastOk(context, 'On duty. Geofence tracking resumed.');
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  /// The vigilance round: take a live photo, let the server compare it with the guard on file.
  Future<void> _verifyFace(_GateData data) async {
    final guardId = s(data.profile, 'id', 'guard_01');
    XFile? shot;
    try {
      shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 80,
      );
    } catch (err) {
      if (mounted) toastErr(context, 'Could not open the camera: $err');
      return;
    }
    if (shot == null) return;
    if (mounted) toastOk(context, 'Checking the photo against the guard on file...');
    try {
      final png = await PhotoBytes.squarePng(await shot.readAsBytes());
      final result = await Api.verifyFace(photo: png, guardId: guardId);
      _refresh();
      if (!mounted) return;
      final score = numOf(result, 'matchScore', 0).toStringAsFixed(1);
      await showAppSheet<void>(
        context,
        title: 'Face verified',
        subtitle: 'Vigilance round cleared. On duty for the next hour.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_user_rounded, size: 22, color: AppColors.emerald),
                const SizedBox(width: 10),
                Text('$score% match', style: AppText.metric.copyWith(fontSize: 22)),
              ],
            ),
            const SizedBox(height: 12),
            KeyValue(label: 'Guard', value: s(data.profile, 'name', _guardName), mono: false),
            KeyValue(label: 'Matched against', value: 'enrolment photo on file'),
            const SizedBox(height: 8),
            Text(s(result, 'message', 'Live photo matched the enrolment photo.'),
                style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.5)),
            const SizedBox(height: 14),
            AppButton(label: 'Close', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
    } catch (err) {
      _refresh();
      if (!mounted) return;
      final message = '$err';
      final noReference = message.contains('NO_REFERENCE') || message.contains('enrolment photo on file');
      await showAppSheet<void>(
        context,
        title: noReference ? 'No photo on file' : 'Face did not match',
        subtitle: noReference
            ? 'Ask the society admin to capture this guard photo in Access.'
            : 'The society admin has been alerted. Stand at the post and try again in better light.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.gpp_bad_rounded, size: 22, color: AppColors.red),
                const SizedBox(width: 10),
                Text(noReference ? 'Setup needed' : 'Alarm raised',
                    style: AppText.metric.copyWith(fontSize: 20)),
              ],
            ),
            const SizedBox(height: 12),
            Text(message, style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.5)),
            const SizedBox(height: 14),
            AppButton(label: 'Close', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
    }
  }

  /// Real GPS, measured on the server against the colony's post centre.
  Future<void> _pingLocation(_GateData data) async {
    final guardId = s(data.profile, 'id', 'guard_01');
    try {
      final permission = await Geolocator.checkPermission();
      var granted = permission;
      if (permission == LocationPermission.denied) {
        granted = await Geolocator.requestPermission();
      }
      if (granted == LocationPermission.denied || granted == LocationPermission.deniedForever) {
        if (mounted) toastWarn(context, 'Location permission is needed for the geofence.');
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      final result = await Api.pingLocation(lat: position.latitude, lng: position.longitude, guardId: guardId);
      _refresh();
      if (!mounted) return;
      final inside = result['is_within_geofence'] == true;
      final distance = numOf(result, 'distance_m', 0).toInt();
      final radius = numOf(result, 'radius_m', 0).toInt();
      final configured = result['geofence_configured'] == true;
      if (!configured) {
        toastWarn(context, 'Location sent. The society admin still has to set the post area.');
      } else if (inside) {
        toastOk(context, 'At the post: ${distance}m from centre (limit ${radius}m).');
      } else {
        toastErr(context, 'Outside the post by ${distance}m. Alarm sent to the society admin.');
      }
    } catch (err) {
      if (mounted) toastErr(context, 'Could not read the GPS: $err');
    }
  }

  Future<void> _raiseAlarm(_GateData data) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHi,
        title: Text('Trigger forced entry alarm?', style: AppText.h3.copyWith(fontSize: 17)),
        content: Text(
          'This broadcasts a CRITICAL alert to the RWA committee, chief security officer and drone command with your live GPS position.',
          style: AppText.bodySmall.copyWith(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Trigger', style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final location = s(data.profile, 'assigned_gate', 'Gate 02');
      final result = await Api.reportIncident({
        'kind': 'THEFT_ATTEMPT',
        'location': location,
        'description': 'Theft attempt / forced entry reported from the guard terminal',
        'source': _guardName,
        'severity': 'CRITICAL',
      });
      _refresh();
      final drone = asMap(result['drone']);
      if (mounted) {
        toastOk(
          context,
          drone.isEmpty
              ? 'Alarm broadcast to every resident of this colony.'
              : 'Alarm broadcast · ${s(drone, 'callsign', 'drone')} launched automatically.',
        );
      }
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  Future<void> _dispatchDrone(BuildContext context) async {
    try {
      final result = await Api.droneDispatch('Gate 02 - Service & Delivery Gate', 'Guard panic button (gate terminal)');
      if (context.mounted) toastOk(context, 'Drone dispatched · ${s(result, 'message', 'ATR sentinel en route')}');
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }

  Future<void> _resolveAlert(dynamic alert) async {
    try {
      await Api.resolveAlert(s(alert, 'id'));
      _refresh();
      if (mounted) toastOk(context, 'Alert marked resolved and archived.');
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  Future<void> _scan(dynamic checkpoint) async {
    try {
      await Api.scanCheckpoint(s(checkpoint, 'id'), _guardName);
      _refresh();
      if (mounted) toastOk(context, '${s(checkpoint, 'name', 'Checkpoint')} cleared with geofence validation.');
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }

  Future<void> _verifyOtp(BuildContext context) async {
    final otp = _otpController.text.trim();
    if (otp.length != 4) {
      toastWarn(context, 'Enter the 4-digit OTP shared by the resident.');
      return;
    }
    setState(() => _verifying = true);
    try {
      final result = await Api.verifyOtp(otp, guardName: _guardName);
      _refresh();
      if (!mounted) return;
      _otpController.clear();
      await showAppSheet<void>(
        context,
        title: 'Barrier opened',
        subtitle: s(result, 'message', 'OTP verified. Resident notified.'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_open_rounded, size: 22, color: AppColors.emerald),
                const SizedBox(width: 10),
                Text(s(asMap(result['invite']), 'visitor_name', 'Visitor'), style: AppText.h3.copyWith(fontSize: 16)),
              ],
            ),
            const SizedBox(height: 12),
            KeyValue(label: 'Unit', value: s(asMap(result['invite']), 'unit', '—')),
            KeyValue(label: 'Vehicle', value: s(asMap(result['invite']), 'vehicle_number', 'Pedestrian')),
            KeyValue(label: 'Admitted by', value: _guardName, mono: false),
            const SizedBox(height: 14),
            AppButton(label: 'Done', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
    } catch (err) {
      if (mounted) toastErr(context, 'OTP rejected: $err');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _registerVisitor(BuildContext context) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final unit = TextEditingController(text: 'B-402');
    final vehicle = TextEditingController();
    var type = 'Guest';

    final ok = await showAppSheet<bool>(
      context,
      title: 'Register unexpected visitor',
      subtitle: 'Admit a walk-in visitor and log the entry against a flat.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Visitor name', controller: name, hint: 'Manoj Singh'),
            const SizedBox(height: 6),
            // The guard speaks the name and the unit instead of typing it at the barrier.
            VoiceInputButton(
              compact: true,
              label: 'Naam bolkar likhein',
              onWords: (words) {
                setSheet(() {
                  name.text = words;
                });
              },
            ),
            const SizedBox(height: 12),
            AppField(label: 'Phone', controller: phone, hint: '+91 98111 22334', keyboard: TextInputType.phone),
            const SizedBox(height: 12),
            AppField(label: 'Visiting unit', controller: unit, hint: 'B-402'),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Purpose',
              value: type,
              options: const ['Guest', 'Delivery', 'Service / Vendor', 'Cab / Driver'],
              onChanged: (v) => setSheet(() => type = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Vehicle number', controller: vehicle, hint: 'KA-01-MJ-4820 (optional)'),
            const SizedBox(height: 18),
            AppButton(
              label: 'Admit & log entry',
              icon: Icons.login_rounded,
              expand: true,
              onPressed: () async {
                if (name.text.trim().isEmpty) {
                  toastWarn(context, 'Visitor name is required.');
                  return;
                }
                try {
                  await Api.admitVisitor({
                    'visitor_name': name.text.trim(),
                    'visitor_phone': phone.text.trim(),
                    'visitor_type': type,
                    'unit': unit.text.trim(),
                    'vehicle_number': vehicle.text.trim(),
                    'entry_gate': 'Gate 02',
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
    if (ok == true && mounted) {
      _refresh();
      toastOk(context, 'Visitor admitted and logged.');
    }
  }

  Future<void> _admitCourier(BuildContext context, _GateData data) async {
    final pending = data.deliveries.where((d) => !s(d, 'status').toLowerCase().contains('admit')).toList();
    if (pending.isEmpty) {
      toastWarn(context, 'No pre-approved courier waiting at the gate.');
      return;
    }
    await showAppSheet<void>(
      context,
      title: 'Courier clearance queue',
      subtitle: 'Match the gate OTP and admit the parcel.',
      child: Column(
        children: pending
            .map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Glass(
                    padding: const EdgeInsets.all(12),
                    radius: AppRadius.md,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${s(d, 'carrier', 'Courier')} → ${s(d, 'unit', '—')}',
                                  style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                              Text('OTP ${s(d, 'passcode', '----')} · ${s(d, 'permission', 'Leave at Gate')}',
                                  style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.violet)),
                            ],
                          ),
                        ),
                        GhostButton(
                          label: 'Admit',
                          dense: true,
                          color: AppColors.emerald,
                          onPressed: () async {
                            try {
                              await Api.admitDelivery(s(d, 'id'));
                              if (context.mounted) Navigator.of(context).pop();
                              _refresh();
                              if (mounted) toastOk(this.context, 'Courier admitted at the gate.');
                            } catch (err) {
                              if (mounted) toastErr(this.context, '$err');
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Future<void> _markExit(dynamic visitor) async {
    try {
      await Api.markVisitorExit(s(visitor, 'id'));
      _refresh();
      if (mounted) toastOk(context, '${s(visitor, 'visitor_name', 'Visitor')} marked exited.');
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    }
  }
}

class _GateData {
  _GateData({
    required this.profile,
    required this.checkpoints,
    required this.alerts,
    required this.invites,
    required this.deliveries,
    required this.visitors,
    required this.verifications,
  });

  final Map<String, dynamic> profile;
  final List<dynamic> checkpoints;
  final List<dynamic> alerts;
  final List<dynamic> invites;
  final List<dynamic> deliveries;
  final List<dynamic> visitors;
  final List<dynamic> verifications;
}

class _GuardCard extends StatelessWidget {
  const _GuardCard({
    required this.profile,
    required this.onDutyToggle,
    required this.onDrift,
    required this.onFaceVerify,
  });

  final Map<String, dynamic> profile;
  final VoidCallback onDutyToggle;
  final VoidCallback onDrift;
  final VoidCallback onFaceVerify;

  @override
  Widget build(BuildContext context) {
    final online = boolOf(profile, 'is_online', true);
    final inside = boolOf(profile, 'is_within_geofence', true);
    final photo = s(profile, 'master_photo_url');

    return Glass(
      padding: const EdgeInsets.all(15),
      accent: online ? AppColors.emerald : AppColors.amber,
      glow: true,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: (online ? AppColors.emerald : AppColors.amber).withValues(alpha: 0.5)),
                  image: photo.isEmpty ? null : DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover),
                  color: AppColors.surfaceHi,
                ),
                child: photo.isEmpty
                    ? Center(
                        child: Text(initials(s(profile, 'name', 'Guard')),
                            style: AppText.monoStyle.copyWith(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.cyan)))
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s(profile, 'name', 'Guard'), style: AppText.h3.copyWith(fontSize: 16)),
                    const SizedBox(height: 2),
                    Text('${s(profile, 'badge_number', 'SEC-0000')} · ${s(profile, 'duty_shift', 'Shift')}',
                        style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.faint)),
                    const SizedBox(height: 4),
                    Text(s(profile, 'assigned_gate', 'Gate 02'), style: AppText.bodySmall.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Pill(online ? 'On duty' : 'Off duty', color: online ? AppColors.emerald : AppColors.amber, dense: true),
                  const SizedBox(height: 5),
                  Pill(inside ? 'Geofence ok' : 'Drifted', color: inside ? AppColors.emerald : AppColors.red, dense: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatChip(label: 'GPS', value: '±${numOf(profile, 'distance_from_post_meters', 3).round()}m', color: AppColors.cyan, icon: Icons.my_location_rounded),
              StatChip(label: 'Face', value: s(profile, 'face_verification_status', 'VERIFIED'), color: AppColors.emerald, icon: Icons.face_rounded),
              StatChip(label: 'Battery', value: '${numOf(profile, 'battery_level', 90).round()}%', color: AppColors.amber, icon: Icons.battery_5_bar_rounded),
              StatChip(label: 'Since', value: s(profile, 'shift_started_at', '—'), color: AppColors.violet, icon: Icons.schedule_rounded),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: online ? 'Mark off duty' : 'Mark on duty',
                  icon: online ? Icons.logout_rounded : Icons.login_rounded,
                  color: online ? AppColors.amber : AppColors.emerald,
                  dense: true,
                  expand: true,
                  onPressed: onDutyToggle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Verify face',
                  icon: Icons.face_retouching_natural_rounded,
                  dense: true,
                  expand: true,
                  onPressed: onFaceVerify,
                ),
              ),
              const SizedBox(width: 8),
              GhostButton(
                label: 'My post',
                icon: Icons.my_location_rounded,
                dense: true,
                onPressed: onDrift,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VigilanceTimer extends StatefulWidget {
  const _VigilanceTimer({
    required this.dueMinutes,
    required this.lastVerified,
    required this.status,
    required this.onVerify,
  });

  final int dueMinutes;
  final String lastVerified;
  final String status;
  final VoidCallback onVerify;

  @override
  State<_VigilanceTimer> createState() => _VigilanceTimerState();
}

class _VigilanceTimerState extends State<_VigilanceTimer> {
  late int _remaining = widget.dueMinutes * 60;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining = _remaining > 0 ? _remaining - 1 : 0);
    });
  }

  @override
  void didUpdateWidget(covariant _VigilanceTimer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dueMinutes != widget.dueMinutes) _remaining = widget.dueMinutes * 60;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minutes = (_remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remaining % 60).toString().padLeft(2, '0');
    final progress = widget.dueMinutes == 0 ? 0.0 : (_remaining / (widget.dueMinutes * 60)).clamp(0.0, 1.0);
    final urgent = _remaining < 300;

    return Glass(
      padding: const EdgeInsets.all(14),
      accent: urgent ? AppColors.red : AppColors.cyan,
      child: Row(
        children: [
          Ring(
            value: progress,
            size: 66,
            thickness: 6,
            color: urgent ? AppColors.red : AppColors.cyan,
            label: '$minutes:$seconds',
            sub: 'NEXT CHECK',
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hourly biometric vigilance check', style: AppText.h3.copyWith(fontSize: 14.5)),
                const SizedBox(height: 3),
                Text(
                  'Guard must re-verify face every hour. Last verified ${widget.lastVerified}.',
                  style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GhostButton(label: 'Verify', icon: Icons.face_rounded, dense: true, onPressed: widget.onVerify, color: urgent ? AppColors.red : AppColors.cyan),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.view, required this.inside});
  final int view;
  final bool inside;

  static const _posts = <String, Offset>{
    'Gate 01': Offset(0.18, 0.72),
    'Gate 02': Offset(0.32, 0.86),
    'Tower A': Offset(0.66, 0.30),
    'Tower B': Offset(0.84, 0.52),
    'Clubhouse': Offset(0.48, 0.18),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.32, size.height * 0.86);
    final radius = math.min(size.width, size.height) * 0.82;

    final bg = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.cyan.withValues(alpha: view == 1 ? 0.10 : 0.14),
          AppColors.inkSoft.withValues(alpha: 0.9),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)), bg);

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColors.cyan.withValues(alpha: 0.14);
    for (var i = 1; i <= 4; i++) {
      canvas.drawCircle(center, radius * i / 4, grid);
    }
    for (var a = 0; a < 360; a += 30) {
      final rad = a * math.pi / 180;
      canvas.drawLine(center, center + Offset(math.cos(rad), math.sin(rad)) * radius, grid);
    }

    // sweep
    final sweep = Paint()
      ..shader = SweepGradient(
        colors: [AppColors.cyan.withValues(alpha: 0.0), AppColors.cyan.withValues(alpha: 0.20)],
        transform: const GradientRotation(-math.pi / 3),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, sweep);

    final link = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = AppColors.cyan.withValues(alpha: 0.32);
    final points = _posts.values.map((p) => Offset(p.dx * size.width, p.dy * size.height)).toList();
    for (var i = 0; i < points.length; i++) {
      for (var j = i + 1; j < points.length; j++) {
        canvas.drawLine(points[i], points[j], link);
      }
    }

    // posts
    for (final entry in _posts.entries) {
      final pos = Offset(entry.value.dx * size.width, entry.value.dy * size.height);
      final isGate = entry.key.startsWith('Gate');
      final color = isGate ? AppColors.emerald : AppColors.violet;
      canvas.drawCircle(pos, 9, Paint()..color = color.withValues(alpha: 0.18));
      canvas.drawCircle(pos, 4, Paint()..color = color);

      final label = TextPainter(
        text: TextSpan(
          text: entry.key.toUpperCase(),
          style: TextStyle(
            fontFamily: AppText.mono,
            fontSize: 8,
            letterSpacing: 0.6,
            color: color.withValues(alpha: 0.95),
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, pos + Offset(-label.width / 2, 11));
    }

    // guard position
    final guardColor = inside ? AppColors.cyan : AppColors.red;
    canvas.drawCircle(center, 20, Paint()..color = guardColor.withValues(alpha: 0.16));
    canvas.drawCircle(center, 11, Paint()..color = guardColor.withValues(alpha: 0.35));
    canvas.drawCircle(center, 5.5, Paint()..color = guardColor);
    canvas.drawCircle(
      center,
      26,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = guardColor.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => old.view != view || old.inside != inside;
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.alert, required this.onResolve});
  final dynamic alert;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final severity = s(alert, 'severity', 'MEDIUM');
    final critical = severity.toUpperCase() == 'CRITICAL';
    return Glass(
      padding: const EdgeInsets.all(13),
      accent: critical ? AppColors.red : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(s(alert, 'alert_type', 'ALERT'), color: critical ? AppColors.red : AppColors.amber, dense: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(prettyDateTime(s(alert, 'created_at')),
                    style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint), textAlign: TextAlign.right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(s(alert, 'description', 'Security incident reported'),
              style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
          const SizedBox(height: 4),
          Text('${s(alert, 'location', '—')} · ${s(alert, 'guard_name', 'Guard')}',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 10),
          Row(
            children: [
              GhostButton(label: 'Mark resolved', icon: Icons.check_rounded, dense: true, color: AppColors.emerald, onPressed: onResolve),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckpointRow extends StatelessWidget {
  const _CheckpointRow({required this.checkpoint, required this.onScan});
  final dynamic checkpoint;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final cleared = s(checkpoint, 'status') == 'cleared';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: (cleared ? AppColors.emerald : AppColors.amber).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: (cleared ? AppColors.emerald : AppColors.amber).withValues(alpha: 0.3)),
            ),
            child: Icon(cleared ? Icons.check_rounded : Icons.radio_button_unchecked_rounded,
                size: 14, color: cleared ? AppColors.emerald : AppColors.amber),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s(checkpoint, 'name', 'Checkpoint'), style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.text)),
                Text(
                  cleared ? 'Cleared ${s(checkpoint, 'last_scanned_time', '')} by ${s(checkpoint, 'scanned_by', 'guard')}' : s(checkpoint, 'location', 'Pending scan'),
                  style: AppText.bodySmall.copyWith(fontSize: 10),
                ),
              ],
            ),
          ),
          GhostButton(
            label: cleared ? 'Rescan' : 'Scan',
            dense: true,
            color: cleared ? AppColors.cyan : AppColors.amber,
            onPressed: onScan,
          ),
        ],
      ),
    );
  }
}


/// The three things a guard does at the desk that used to need the office.
///
/// OWNER 18 Dec 2026: "ye sb flutter app mai add kiye". A staff pass whose police verification has
/// lapsed is refused here, a parcel is released only against the resident's code, and a tanker above
/// the TDS outer limit is refused at the gate instead of being billed.
class _GateDeskCard extends StatefulWidget {
  const _GateDeskCard({required this.onChanged});

  final VoidCallback onChanged;

  @override
  State<_GateDeskCard> createState() => _GateDeskCardState();
}

class _GateDeskCardState extends State<_GateDeskCard> {
  final _passToken = TextEditingController();
  final _parcelId = TextEditingController();
  final _parcelOtp = TextEditingController();
  final _tankerNo = TextEditingController();
  final _litres = TextEditingController(text: '6000');
  final _tds = TextEditingController();
  final _ph = TextEditingController(text: '7.2');
  final _bill = TextEditingController();

  final _tenantUnit = TextEditingController();
  bool _busy = false;
  List<dynamic> _parcels = const [];
  String _lastVerdict = '';
  String _tenantVerdict = '';
  bool _tenantAllowed = true;

  @override
  void initState() {
    super.initState();
    _loadParcels();
  }

  @override
  void dispose() {
    for (final c in [_passToken, _parcelId, _parcelOtp, _tankerNo, _litres, _tds, _ph, _bill, _tenantUnit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadParcels() async {
    try {
      final out = await Api.get('/api/ops/parcels');
      if (mounted) {
        setState(() {
          _parcels = asList(out['parcels']);
          if (_parcels.isNotEmpty && _parcelId.text.isEmpty) _parcelId.text = '${_parcels.first['id']}';
        });
      }
    } catch (_) {
      // The gate keeps working even if the parcel list cannot be read right now.
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _loadParcels();
      widget.onChanged();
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

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: AppColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A tenant whose agreement or police verification lapsed is the one thing the gate must not
          // wave through, so the check sits at the top of the desk.
          Text('Tenant paperwork check', style: AppText.h3.copyWith(fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _tenantUnit,
                  style: AppText.bodySmall.copyWith(fontSize: 12),
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: 'Flat, e.g. A-201',
                    isDense: true,
                    hintStyle: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.faint),
                    filled: true,
                    fillColor: AppColors.surfaceHi,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GhostButton(
                label: 'Check',
                dense: true,
                color: AppColors.cyan,
                onPressed: _busy
                    ? null
                    : () => _act(() async {
                          final unit = _tenantUnit.text.trim();
                          if (unit.isEmpty) {
                            _toast('Flat number daaliye.');
                            return;
                          }
                          final out = await Api.tenantCheck(unit);
                          setState(() {
                            _tenantAllowed = out['allowed'] == true;
                            _tenantVerdict = '${out['reason'] ?? ''}';
                          });
                        }),
              ),
            ],
          ),
          if (_tenantVerdict.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(_tenantAllowed ? Icons.verified_rounded : Icons.gpp_bad_rounded,
                    size: 15, color: _tenantAllowed ? AppColors.emerald : AppColors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_tenantVerdict,
                      style: AppText.bodySmall.copyWith(
                          fontSize: 11, color: _tenantAllowed ? AppColors.emerald : AppColors.red)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text('Staff pass', style: AppText.h3.copyWith(fontSize: 13)),
          const SizedBox(height: 6),
          AppField(label: 'Pass token', controller: _passToken, hint: '6A47C0AAF68B', mono: true),
          const SizedBox(height: 8),
          AppButton(
            label: 'Scan at gate',
            icon: Icons.badge_rounded,
            dense: true,
            busy: _busy,
            onPressed: _passToken.text.trim().isEmpty
                ? null
                : () => _act(() async {
                      final out = await Api.post('/api/ops/staff/scan', {'token': _passToken.text.trim().toUpperCase()});
                      _toast(out['allowed'] == true
                          ? '${out['name']} may enter'
                          : 'Refused: ${out['reason']}');
                      _passToken.clear();
                    }),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text('Parcels waiting', style: AppText.h3.copyWith(fontSize: 13))),
              Pill('${_parcels.length}', color: AppColors.amber, dense: true),
            ],
          ),
          const SizedBox(height: 6),
          if (_parcels.isEmpty)
            Text('No parcel at the gate.', style: AppText.bodySmall.copyWith(fontSize: 11))
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in _parcels.take(6))
                  GestureDetector(
                    onTap: () => setState(() => _parcelId.text = '${p['id']}'),
                    child: Pill('${p['unit']}', color: _parcelId.text == '${p['id']}' ? AppColors.amber : AppColors.faint, dense: true),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            AppField(label: 'Resident code', controller: _parcelOtp, hint: '3510', keyboard: TextInputType.number),
            const SizedBox(height: 8),
            GhostButton(
              label: 'Release parcel',
              icon: Icons.inventory_2_rounded,
              onPressed: _parcelId.text.isEmpty || _parcelOtp.text.trim().isEmpty
                  ? null
                  : () => _act(() async {
                        await Api.post('/api/ops/parcels/${_parcelId.text}/collect', {'otp': _parcelOtp.text.trim()});
                        _toast('Released. The record is on the gate log.');
                        _parcelOtp.clear();
                        _parcelId.clear();
                      }),
            ),
          ],
          const SizedBox(height: 14),
          Text('Water tanker at the gate', style: AppText.h3.copyWith(fontSize: 13)),
          const SizedBox(height: 6),
          AppField(label: 'Tanker no', controller: _tankerNo, hint: 'KA01-T4521', mono: true),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: AppField(label: 'Litres', controller: _litres, keyboard: TextInputType.number)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'TDS', controller: _tds, hint: '450', keyboard: TextInputType.number)),
              const SizedBox(width: 8),
              Expanded(child: AppField(label: 'pH', controller: _ph, keyboard: TextInputType.number)),
            ],
          ),
          const SizedBox(height: 8),
          AppField(label: 'Bill ₹', controller: _bill, hint: '4500', keyboard: TextInputType.number),
          const SizedBox(height: 8),
          GhostButton(
            label: 'Log tanker',
            icon: Icons.water_drop_rounded,
            onPressed: _tds.text.trim().isEmpty
                ? null
                : () => _act(() async {
                      final out = await Api.post('/api/water-tankers', {
                        'tanker_no': _tankerNo.text.trim(),
                        'litres': int.tryParse(_litres.text.trim()) ?? 0,
                        'tds_ppm': int.tryParse(_tds.text.trim()) ?? 0,
                        'ph': double.tryParse(_ph.text.trim()) ?? 0,
                        'billed_inr': int.tryParse(_bill.text.trim()) ?? 0,
                      });
                      final verdict = asMap(out['verdict']);
                      setState(() => _lastVerdict = '${verdict['verdict']}: ${verdict['reason']}');
                      _toast('${verdict['verdict']}');
                      _tds.clear();
                      _bill.clear();
                      _tankerNo.clear();
                    }),
          ),
          if (_lastVerdict.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_lastVerdict, style: AppText.bodySmall.copyWith(fontSize: 10)),
          ],
        ],
      ),
    );
  }
}
