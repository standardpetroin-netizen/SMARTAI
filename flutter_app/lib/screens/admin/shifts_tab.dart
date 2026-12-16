import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class ShiftsTab extends StatelessWidget {
  const ShiftsTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Guard shift management',
          kicker: 'Duty rotations',
          subtitle: 'Assign posts, rotate the roster and keep the geofence ledger in sync',
          trailing: GhostButton(
            label: 'Rotate roster',
            icon: Icons.autorenew_rounded,
            dense: true,
            color: AppColors.cyan,
            onPressed: () => _rotate(context),
          ),
        ),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Guards', value: '${data.roster.length}', accent: AppColors.cyan, icon: Icons.groups_rounded),
            Metric(label: 'On duty', value: '${data.roster.where((g) => boolOf(g, 'is_online')).length}', accent: AppColors.emerald, icon: Icons.shield_rounded),
            Metric(label: 'Shifts logged', value: '${data.shifts.length}', accent: AppColors.violet, icon: Icons.event_note_rounded),
          ],
        ),
        const SizedBox(height: 16),
        const SectionTitle(title: 'Current assignments', kicker: 'Shift ledger'),
        ...data.shifts.map((shift) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Glass(
                padding: const EdgeInsets.all(13),
                radius: AppRadius.md,
                accent: AppColors.cyan,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${s(shift, 'guard_name', 'Guard')} · ${s(shift, 'badge_number', '')}',
                              style: AppText.bodyStyle.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                        ),
                        Pill(s(shift, 'status', 'ACTIVE').replaceAll('_', ' '), color: AppColors.emerald, dense: true),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text('${s(shift, 'shift_type', 'Shift')} · ${s(shift, 'shift_timing', '—')} · ${s(shift, 'assigned_post', '—')}',
                        style: AppText.bodySmall.copyWith(fontSize: 11)),
                    const SizedBox(height: 3),
                    Text('Effective ${prettyDate(s(shift, 'effective_date'))} · assigned by ${s(shift, 'assigned_by', 'CSO')}',
                        style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                    if (s(shift, 'notes').isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(s(shift, 'notes'), style: AppText.bodySmall.copyWith(fontSize: 10.5, height: 1.4)),
                    ],
                  ],
                ),
              ),
            )),
        const SizedBox(height: 16),
        SectionTitle(
          title: 'Assign a new rotation',
          kicker: 'Duty assignment',
          trailing: GhostButton(
            label: 'New shift',
            icon: Icons.add_rounded,
            dense: true,
            color: AppColors.emerald,
            onPressed: () => _assign(context),
          ),
        ),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: data.roster.map((g) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.badge_rounded, size: 15, color: AppColors.cyan),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text('${s(g, 'name', 'Guard')} · ${s(g, 'assigned_gate', '—')}',
                            style: AppText.bodySmall.copyWith(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      Pill(s(g, 'duty_shift', 'Shift'), color: AppColors.violet, dense: true),
                    ],
                  ),
                )).toList(),
          ),
        ),
      ],
    );
  }

  Future<void> _rotate(BuildContext context) async {
    try {
      final result = await Api.rotateShifts();
      onChanged();
      if (context.mounted) toastOk(context, s(result, 'message', 'Roster rotated to the next duty cycle.'));
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }

  Future<void> _assign(BuildContext context) async {
    if (data.roster.isEmpty) {
      toastWarn(context, 'No guard on the roster.');
      return;
    }
    var guardName = s(data.roster.first, 'name', 'Ram Singh');
    var guardId = s(data.roster.first, 'id', 'guard_01');
    var shiftType = 'Morning';
    var post = 'Gate 01 - Main Entrance Barrier';
    final date = TextEditingController(text: DateTime.now().toIso8601String().split('T').first);

    final ok = await showAppSheet<bool>(
      context,
      title: 'Assign guard duty rotation',
      subtitle: 'Creates a shift assignment and syncs the guard duty profile.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSelect(
              label: 'Guard',
              value: guardName,
              options: data.roster.map((g) => s(g, 'name', 'Guard')).toList(),
              onChanged: (v) => setSheet(() {
                guardName = v;
                guardId = s(data.roster.firstWhere((g) => s(g, 'name') == v, orElse: () => data.roster.first), 'id');
              }),
            ),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Shift',
              value: shiftType,
              options: const ['Morning', 'Evening', 'Night'],
              onChanged: (v) => setSheet(() => shiftType = v),
            ),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Post',
              value: post,
              options: const [
                'Gate 01 - Main Entrance Barrier',
                'Gate 02 - Service & Delivery Gate',
                'Tower C-D Gate',
                'Clubhouse & Pool Perimeter',
              ],
              onChanged: (v) => setSheet(() => post = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Effective date', controller: date, hint: '2026-05-01'),
            const SizedBox(height: 18),
            AppButton(
              label: 'Assign rotation',
              icon: Icons.event_available_rounded,
              expand: true,
              onPressed: () async {
                final timing = shiftType == 'Morning'
                    ? '06:00 - 14:00'
                    : shiftType == 'Evening'
                        ? '14:00 - 22:00'
                        : '22:00 - 06:00';
                try {
                  await Api.assignShift({
                    'guard_id': guardId,
                    'guard_name': guardName,
                    'badge_number': s(data.roster.firstWhere((g) => s(g, 'id') == guardId, orElse: () => data.roster.first), 'badge_number'),
                    'shift_type': shiftType,
                    'shift_timing': timing,
                    'assigned_post': post,
                    'effective_date': date.text.trim(),
                    'status': 'ACTIVE_ON_DUTY',
                    'assigned_by': 'Chief Security Officer',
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
      toastOk(context, 'Shift assigned to $guardName.');
    }
  }
}
