import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class HelpdeskTab extends StatefulWidget {
  const HelpdeskTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  State<HelpdeskTab> createState() => _HelpdeskTabState();
}

class _HelpdeskTabState extends State<HelpdeskTab> {
  String _filter = 'ALL';

  @override
  Widget build(BuildContext context) {
    var tickets = widget.data.complaints;
    if (_filter != 'ALL') tickets = tickets.where((c) => s(c, 'status') == _filter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          title: 'Complaints & helpdesk tickets',
          kicker: 'SLA command',
          subtitle: 'Assign technicians, move tickets through the SLA and log resolution notes',
        ),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Open', value: '${widget.data.openTickets}', accent: AppColors.amber, icon: Icons.error_outline_rounded),
            Metric(label: 'In progress', value: '${widget.data.inProgress}', accent: AppColors.cyan, icon: Icons.build_rounded),
            Metric(label: 'Resolved', value: '${widget.data.resolved}', accent: AppColors.emerald, icon: Icons.task_alt_rounded),
          ],
        ),
        const SizedBox(height: 14),
        ChipSelector(
          options: const ['ALL', 'Open', 'In Progress', 'Resolved'],
          selected: _filter,
          onSelect: (v) => setState(() => _filter = v),
          accent: AppColors.amber,
        ),
        const SizedBox(height: 14),
        if (tickets.isEmpty)
          const EmptyBlock(message: 'No ticket in this filter.')
        else
          ...tickets.map((c) {
            final status = s(c, 'status', 'Open');
            final accent = status == 'Resolved'
                ? AppColors.emerald
                : status == 'In Progress'
                    ? AppColors.cyan
                    : AppColors.amber;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(13),
                accent: accent,
                radius: AppRadius.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('#${s(c, 'id')}', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
                        const Spacer(),
                        Pill(status, color: accent, dense: true),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(s(c, 'title', 'Ticket'), style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text)),
                    const SizedBox(height: 3),
                    Text(s(c, 'description'), style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        StatChip(label: 'Unit', value: s(c, 'unit', '—'), color: AppColors.cyan),
                        StatChip(label: 'Category', value: s(c, 'category', 'General'), color: AppColors.violet),
                        StatChip(label: 'Priority', value: s(c, 'priority', 'Normal'), color: signalFor(s(c, 'priority'))),
                      ],
                    ),
                    if (s(c, 'assigned_to').isNotEmpty) ...[
                      const SizedBox(height: 7),
                      KeyValue(label: 'Technician', value: s(c, 'assigned_to'), mono: false),
                    ],
                    if (s(c, 'resolution_notes').isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Text(s(c, 'resolution_notes'),
                          style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.emerald, height: 1.45)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GhostButton(
                          label: 'Assign & start',
                          icon: Icons.engineering_rounded,
                          dense: true,
                          color: AppColors.cyan,
                          onPressed: () => _assign(context, c),
                        ),
                        GhostButton(
                          label: 'Resolve',
                          icon: Icons.task_alt_rounded,
                          dense: true,
                          color: AppColors.emerald,
                          onPressed: () => _resolve(context, c),
                        ),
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

  Future<void> _assign(BuildContext context, dynamic ticket) async {
    final tech = TextEditingController(text: 'Suresh Plumber');
    final ok = await showAppSheet<bool>(
      context,
      title: 'Assign technician',
      subtitle: 'Moves ticket ${s(ticket, 'id')} to In Progress and notifies the resident.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppField(label: 'Technician name', controller: tech, hint: 'Suresh Plumber'),
          const SizedBox(height: 16),
          AppButton(
            label: 'Start work',
            icon: Icons.play_arrow_rounded,
            expand: true,
            onPressed: () async {
              try {
                await Api.updateComplaint(s(ticket, 'id'), 'In Progress', assignedTo: tech.text.trim());
                if (context.mounted) Navigator.of(context).pop(true);
              } catch (err) {
                if (context.mounted) toastErr(context, '$err');
              }
            },
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.onChanged();
      toastOk(context, 'Ticket assigned and in progress.');
    }
  }

  Future<void> _resolve(BuildContext context, dynamic ticket) async {
    final notes = TextEditingController(text: 'Issue fixed and verified with the resident.');
    final ok = await showAppSheet<bool>(
      context,
      title: 'Resolve ticket',
      subtitle: 'Resolution notes are written to the audit trail.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppField(label: 'Resolution notes', controller: notes, maxLines: 3),
          const SizedBox(height: 16),
          AppButton(
            label: 'Mark resolved',
            icon: Icons.task_alt_rounded,
            expand: true,
            gradient: AppGrad.mint,
            onPressed: () async {
              try {
                await Api.updateComplaint(s(ticket, 'id'), 'Resolved', notes: notes.text.trim());
                if (context.mounted) Navigator.of(context).pop(true);
              } catch (err) {
                if (context.mounted) toastErr(context, '$err');
              }
            },
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.onChanged();
      toastOk(context, 'Ticket resolved.');
    }
  }
}
