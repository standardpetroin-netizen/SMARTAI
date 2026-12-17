import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class SecurityTab extends StatelessWidget {
  const SecurityTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final active = data.activeAlerts;
    final resolved = data.alerts.where((a) => s(a, 'status') != 'ACTIVE').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          title: 'Gate security & access control',
          kicker: 'Perimeter command',
          subtitle: 'Live incident board, guard roster with geofence, biometric audit and checkpoint rounds',
        ),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Active alerts', value: '${active.length}', accent: active.isEmpty ? AppColors.emerald : AppColors.red, icon: Icons.warning_amber_rounded),
            Metric(label: 'Guards on duty', value: '${data.roster.where((g) => boolOf(g, 'is_online')).length}/${data.roster.length}', accent: AppColors.cyan, icon: Icons.shield_rounded),
            Metric(label: 'Visitors inside', value: '${data.visitorsInside}', accent: AppColors.violet, icon: Icons.directions_walk_rounded),
          ],
        ),
        const SizedBox(height: 16),
        if (active.isEmpty)
          Glass(
            padding: const EdgeInsets.all(14),
            accent: AppColors.emerald,
            child: Row(
              children: [
                const Icon(Icons.verified_user_rounded, size: 18, color: AppColors.emerald),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Perimeter quiet. No active intrusion or panic alert on the board.',
                      style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.45)),
                ),
              ],
            ),
          )
        else
          ...active.map((a) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AlertStrip(
                  title: s(a, 'alert_type', 'ALERT').replaceAll('_', ' '),
                  message: s(a, 'description', 'Security incident'),
                  detail: '${s(a, 'location', '—')} · ${s(a, 'guard_name', 'guard')} · ${prettyDateTime(s(a, 'created_at'))}',
                  severity: s(a, 'severity', 'CRITICAL'),
                  actions: [
                    GhostButton(
                      label: 'Mark resolved',
                      icon: Icons.check_rounded,
                      dense: true,
                      color: AppColors.emerald,
                      onPressed: () async {
                        try {
                          await Api.resolveAlert(s(a, 'id'));
                          onChanged();
                          if (context.mounted) toastOk(context, 'Alert resolved.');
                        } catch (err) {
                          if (context.mounted) toastErr(context, '$err');
                        }
                      },
                    ),
                  ],
                ),
              )),
        const SizedBox(height: 18),
        const _GeofenceCard(),
        const SizedBox(height: 18),
        const SectionTitle(title: 'Guard roster & geofence', kicker: 'Duty tracking'),
        ...data.roster.map((g) {
          final online = boolOf(g, 'is_online');
          final inside = boolOf(g, 'is_within_geofence');
          return Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Glass(
              padding: const EdgeInsets.all(13),
              radius: AppRadius.md,
              accent: online ? AppColors.emerald : AppColors.amber,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                      image: s(g, 'master_photo_url').isEmpty
                          ? null
                          : DecorationImage(image: NetworkImage(s(g, 'master_photo_url')), fit: BoxFit.cover),
                      color: AppColors.surfaceHi,
                    ),
                    child: s(g, 'master_photo_url').isEmpty
                        ? Center(
                            child: Text(initials(s(g, 'name', 'G')),
                                style: AppText.monoStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.cyan)))
                        : null,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s(g, 'name', 'Guard'), style: AppText.bodyStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                        Text('${s(g, 'badge_number', '—')} · ${s(g, 'assigned_gate', '—')}',
                            style: AppText.bodySmall.copyWith(fontSize: 10.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${s(g, 'duty_shift', '')} · face ${numOf(g, 'last_verification_confidence').toStringAsFixed(0)}%',
                            style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Pill(online ? 'On duty' : 'Off', color: online ? AppColors.emerald : AppColors.amber, dense: true),
                      const SizedBox(height: 4),
                      Pill(inside ? '±${numOf(g, 'distance_from_post_meters').round()}m' : 'Drift', color: inside ? AppColors.cyan : AppColors.red, dense: true),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 18),
        const SectionTitle(title: 'Perimeter checkpoint rounds', kicker: 'NFC / QR geofence'),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: data.checkpoints.map((cp) {
              final cleared = s(cp, 'status') == 'cleared';
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    Icon(cleared ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 15, color: cleared ? AppColors.emerald : AppColors.amber),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(s(cp, 'name', 'Checkpoint'), style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.text)),
                    ),
                    Text(
                      cleared ? '${s(cp, 'last_scanned_time', '')} · ${s(cp, 'scanned_by', '')}' : 'pending',
                      style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 18),
        SectionTitle(
          title: 'Biometric verification log',
          kicker: 'Face audit',
          trailing: Pill('${data.verifications.length} checks', dense: true, color: AppColors.cyan),
        ),
        ...data.verifications.take(6).map((log) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Glass(
                padding: const EdgeInsets.all(12),
                radius: AppRadius.md,
                child: Row(
                  children: [
                    Icon(
                      s(log, 'status') == 'PASSED' ? Icons.verified_user_rounded : Icons.gpp_bad_rounded,
                      size: 15,
                      color: s(log, 'status') == 'PASSED' ? AppColors.emerald : AppColors.red,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text('${s(log, 'guard_name', 'Guard')} · ${prettyDateTime(s(log, 'verified_at'))}',
                          style: AppText.bodySmall.copyWith(fontSize: 11)),
                    ),
                    Text('${numOf(log, 'match_score').toStringAsFixed(1)}%',
                        style: AppText.monoStyle.copyWith(fontSize: 10.5, color: AppColors.cyan, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 18),
        SectionTitle(title: 'Resolved incidents', kicker: 'Archive', trailing: Pill('${resolved.length}', dense: true)),
        ...resolved.take(4).map((a) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Glass(
                padding: const EdgeInsets.all(12),
                radius: AppRadius.md,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${s(a, 'alert_type', 'ALERT').replaceAll('_', ' ')} · ${s(a, 'location', '—')}',
                              style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.text)),
                          Text('resolved by ${s(a, 'resolved_by', 'committee')} · ${prettyDateTime(s(a, 'resolved_at'))}',
                              style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                        ],
                      ),
                    ),
                    Pill(s(a, 'status', 'RESOLVED'), color: AppColors.emerald, dense: true),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}

/// Where the post is. The guard's phone sends GPS; the server measures the distance from
/// this centre and raises the alarm, so the area has to be set once by the society admin.
class _GeofenceCard extends StatefulWidget {
  const _GeofenceCard();

  @override
  State<_GeofenceCard> createState() => _GeofenceCardState();
}

class _GeofenceCardState extends State<_GeofenceCard> {
  final _radius = TextEditingController(text: '150');
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic> _fence = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _radius.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final fence = await Api.geofence();
      if (!mounted) return;
      setState(() {
        _fence = fence;
        _loading = false;
        final r = numOf(fence, 'radius_m', 150).toInt();
        if (r > 0) _radius.text = '$r';
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool useCurrent = false}) async {
    setState(() => _busy = true);
    try {
      double lat = numOf(_fence, 'lat', 0).toDouble();
      double lng = numOf(_fence, 'lng', 0).toDouble();
      if (useCurrent) {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
          if (mounted) {
            setState(() => _busy = false);
            toastWarn(context, 'Location permission is needed to read the post.');
          }
          return;
        }
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
        );
        lat = position.latitude;
        lng = position.longitude;
      }
      if (lat == 0 && lng == 0) {
        if (mounted) {
          setState(() => _busy = false);
          toastWarn(context, 'Stand at the gate and tap "Use my location" first.');
        }
        return;
      }
      final saved = await Api.setGeofence(lat: lat, lng: lng, radiusM: int.tryParse(_radius.text.trim()) ?? 150);
      if (!mounted) return;
      setState(() {
        _fence = saved;
        _busy = false;
      });
      toastOk(context, 'Post area saved. Guard phones now alarm outside it.');
    } catch (err) {
      if (!mounted) return;
      setState(() => _busy = false);
      toastErr(context, '$err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = _fence['configured'] == true;
    return Glass(
      padding: const EdgeInsets.all(14),
      radius: AppRadius.md,
      accent: configured ? AppColors.emerald : AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.my_location_rounded, size: 18, color: configured ? AppColors.emerald : AppColors.amber),
              const SizedBox(width: 8),
              Text('Guard post area', style: AppText.h3.copyWith(fontSize: 14)),
              const Spacer(),
              Pill(configured ? 'SET' : 'NOT SET', dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            configured
                ? 'Centre ${numOf(_fence, 'lat', 0).toStringAsFixed(5)}, ${numOf(_fence, 'lng', 0).toStringAsFixed(5)} · radius ${numOf(_fence, 'radius_m', 150).toInt()}m'
                : 'Stand at the gate and tap "Use my location". A guard phone outside this radius raises a geofence alarm.',
            style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _radius,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Radius (m)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GhostButton(
                  label: _loading ? 'Loading' : 'Use my location',
                  icon: Icons.gps_fixed_rounded,
                  dense: true,
                  expand: true,
                  onPressed: _busy || _loading ? null : () => _save(useCurrent: true),
                ),
              ),
              const SizedBox(width: 8),
              GhostButton(
                label: 'Save',
                icon: Icons.save_rounded,
                dense: true,
                onPressed: _busy || _loading ? null : () => _save(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
