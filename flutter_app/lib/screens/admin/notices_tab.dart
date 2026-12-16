import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class NoticesTab extends StatefulWidget {
  const NoticesTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  State<NoticesTab> createState() => _NoticesTabState();
}

class _NoticesTabState extends State<NoticesTab> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Society circulars & notice board',
          kicker: 'Broadcast',
          subtitle: 'Published circulars appear on every resident portal instantly',
          trailing: GhostButton(
            label: 'Broadcast',
            icon: Icons.campaign_rounded,
            dense: true,
            color: AppColors.violet,
            onPressed: () => _broadcast(context),
          ),
        ),
        if (widget.data.notices.isEmpty)
          const EmptyBlock(message: 'No circular published yet.')
        else
          ...widget.data.notices.map((n) {
            final priority = s(n, 'priority', 'Normal');
            final important = priority.toLowerCase() == 'important';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                padding: const EdgeInsets.all(13),
                accent: important ? AppColors.amber : AppColors.cyan,
                radius: AppRadius.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Pill('$priority · ${s(n, 'category', 'General')}', color: important ? AppColors.amber : AppColors.cyan, dense: true),
                        const Spacer(),
                        IconButton(
                          onPressed: () => _delete(context, n),
                          icon: const Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.faint),
                          tooltip: 'Delete circular',
                        ),
                      ],
                    ),
                    Text(s(n, 'title', 'Circular'), style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text)),
                    const SizedBox(height: 4),
                    Text(s(n, 'content'), style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.45)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text('${s(n, 'posted_by', 'Committee')} · ${prettyDate(s(n, 'created_at'))}',
                              style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        Text('till ${prettyDate(s(n, 'valid_until'))}', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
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

  Future<void> _broadcast(BuildContext context) async {
    final title = TextEditingController();
    final content = TextEditingController();
    final valid = TextEditingController(text: '${DateTime.now().year}-12-31');
    var category = 'General';
    var priority = 'Normal';

    final ok = await showAppSheet<bool>(
      context,
      title: 'Broadcast society notice',
      subtitle: 'Residents see this on their portal notice board immediately.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Circular title', controller: title, hint: 'Water tank cleaning schedule'),
            const SizedBox(height: 12),
            AppField(label: 'Message', controller: content, maxLines: 4, hint: 'Tanks will be cleaned on Sunday 10 AM to 1 PM.'),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Category',
              value: category,
              options: const ['General', 'Maintenance', 'Meeting', 'Event', 'Security', 'Finance'],
              onChanged: (v) => setSheet(() => category = v),
            ),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Priority',
              value: priority,
              options: const ['Normal', 'Important'],
              onChanged: (v) => setSheet(() => priority = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Valid until (YYYY-MM-DD)', controller: valid, hint: '2026-12-31'),
            const SizedBox(height: 18),
            AppButton(
              label: 'Publish circular',
              icon: Icons.send_rounded,
              expand: true,
              gradient: AppGrad.violet,
              onPressed: () async {
                if (title.text.trim().isEmpty || content.text.trim().isEmpty) {
                  toastWarn(context, 'Title and message are required.');
                  return;
                }
                try {
                  await Api.createNotice({
                    'title': title.text.trim(),
                    'content': content.text.trim(),
                    'category': category,
                    'priority': priority,
                    'posted_by': 'Managing Committee',
                    'valid_until': valid.text.trim(),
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
      widget.onChanged();
      toastOk(context, 'Circular published to all resident portals.');
    }
  }

  Future<void> _delete(BuildContext context, dynamic notice) async {
    try {
      await Api.deleteNotice(s(notice, 'id'));
      widget.onChanged();
      if (context.mounted) toastOk(context, 'Circular withdrawn.');
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }
}
