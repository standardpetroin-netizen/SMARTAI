import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../society_admin_screen.dart';

class FlatsTab extends StatefulWidget {
  const FlatsTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  State<FlatsTab> createState() => _FlatsTabState();
}

class _FlatsTabState extends State<FlatsTab> {
  final _search = TextEditingController();
  String _filter = 'ALL';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    var rows = widget.data.residents.where((r) {
      if (query.isEmpty) return true;
      return s(r, 'unit').toLowerCase().contains(query) ||
          s(r, 'owner_name').toLowerCase().contains(query) ||
          s(r, 'block').toLowerCase().contains(query);
    }).toList();
    if (_filter != 'ALL') rows = rows.where((r) => s(r, 'resident_type') == _filter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Residential units directory',
          kicker: 'Flats & directory',
          subtitle: 'Manage flats, parking slots and resident profiles in SQL',
          trailing: GhostButton(
            label: 'Add flat',
            icon: Icons.add_rounded,
            dense: true,
            color: AppColors.emerald,
            onPressed: () => _addFlat(context),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: AppText.bodyStyle.copyWith(color: AppColors.text, fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'Search unit, resident or tower',
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: AppColors.faint),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ChipSelector(
          options: const ['ALL', 'Owner', 'Tenant'],
          selected: _filter,
          onSelect: (v) => setState(() => _filter = v),
          accent: AppColors.emerald,
        ),
        const SizedBox(height: 14),
        MetricGrid(
          columns: 3,
          children: [
            Metric(label: 'Total flats', value: '${widget.data.residents.length}', accent: AppColors.cyan, icon: Icons.home_work_rounded),
            Metric(label: 'Owners', value: '${widget.data.owners}', accent: AppColors.emerald, icon: Icons.key_rounded),
            Metric(label: 'Tenants', value: '${widget.data.tenants}', accent: AppColors.amber, icon: Icons.vpn_key_rounded),
          ],
        ),
        const SizedBox(height: 16),
        if (rows.isEmpty)
          const EmptyBlock(message: 'No flat matches this search.')
        else
          ...rows.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Glass(
                  padding: const EdgeInsets.all(13),
                  radius: AppRadius.md,
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.cyan.withValues(alpha: 0.28)),
                        ),
                        alignment: Alignment.center,
                        child: Text(s(r, 'unit', '—'),
                            style: AppText.monoStyle.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.cyan)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(s(r, 'owner_name', 'Resident'),
                                      style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text),
                                      maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                                Pill(s(r, 'resident_type', 'Owner'), dense: true),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text('${s(r, 'block', 'Tower')} · ${s(r, 'phone', '—')}',
                                style: AppText.bodySmall.copyWith(fontSize: 10.5)),
                            Text(
                              '${s(r, 'email', '—')} · parking ${s(r, 'parking_slot', 'unassigned')}',
                              style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _delete(context, r),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.faint),
                        tooltip: 'Remove flat',
                      ),
                    ],
                  ),
                ),
              )),
        const SizedBox(height: 18),
        SectionTitle(title: 'Society staff', kicker: 'Roster', subtitle: 'Committee members and facility staff on record'),
        ...widget.data.staff.map((st) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.all(12),
                radius: AppRadius.md,
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.violet.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(initials(s(st, 'name', 'S')),
                          style: AppText.monoStyle.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.violet)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s(st, 'name', 'Staff'), style: AppText.bodyStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                          Text('${s(st, 'role', '—')} · ${s(st, 'phone', '—')}', style: AppText.bodySmall.copyWith(fontSize: 10)),
                        ],
                      ),
                    ),
                    Pill(s(st, 'status', 'Active'), dense: true),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Future<void> _addFlat(BuildContext context) async {
    final unit = TextEditingController();
    final name = TextEditingController();
    final phone = TextEditingController();
    final email = TextEditingController();
    final parking = TextEditingController();
    var block = 'Tower A';
    var type = 'Owner';

    final ok = await showAppSheet<bool>(
      context,
      title: 'Enrol new resident flat',
      subtitle: 'Writes the flat into the society SQL registry immediately.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Flat / unit', controller: unit, hint: 'B-501'),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Block / tower',
              value: block,
              options: const ['Tower A', 'Tower B', 'Tower C', 'Tower D'],
              onChanged: (v) => setSheet(() => block = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Resident name', controller: name, hint: 'Amitabh Sen'),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Tenancy',
              value: type,
              options: const ['Owner', 'Tenant'],
              onChanged: (v) => setSheet(() => type = v),
            ),
            const SizedBox(height: 12),
            AppField(label: 'Phone', controller: phone, hint: '+91 98765 43210', keyboard: TextInputType.phone),
            const SizedBox(height: 12),
            AppField(label: 'Email', controller: email, hint: 'resident@example.com', keyboard: TextInputType.emailAddress),
            const SizedBox(height: 12),
            AppField(label: 'Parking slot', controller: parking, hint: 'B1-P24'),
            const SizedBox(height: 18),
            AppButton(
              label: 'Enrol flat',
              icon: Icons.add_home_rounded,
              expand: true,
              onPressed: () async {
                if (unit.text.trim().isEmpty || name.text.trim().isEmpty) {
                  toastWarn(context, 'Flat number and resident name are required.');
                  return;
                }
                try {
                  await Api.addResident({
                    'unit': unit.text.trim(),
                    'block': block,
                    'owner_name': name.text.trim(),
                    'resident_type': type,
                    'phone': phone.text.trim(),
                    'email': email.text.trim(),
                    'parking_slot': parking.text.trim(),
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
      toastOk(context, 'Flat enrolled in the society registry.');
    }
  }

  Future<void> _delete(BuildContext context, dynamic resident) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHi,
        title: Text('Remove unit ${s(resident, 'unit')}?', style: AppText.h3.copyWith(fontSize: 16)),
        content: Text('This removes the flat and resident profile from the SQL registry.',
            style: AppText.bodySmall.copyWith(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove', style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await Api.deleteResident(s(resident, 'id'));
      widget.onChanged();
      if (context.mounted) toastOk(context, 'Unit removed from the registry.');
    } catch (err) {
      if (context.mounted) toastErr(context, '$err');
    }
  }
}
