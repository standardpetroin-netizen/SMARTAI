import 'package:flutter/material.dart';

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
