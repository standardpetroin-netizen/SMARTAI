import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/l10n.dart';
import '../../services/api_service.dart';
import '../../services/photo.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// OWNER 17 Dec: "ye admin ab guard enrollment, resident enrolment krega unka room number, photo,
/// id proof le kr uske baad unko id dega ussi id se wo resident or guard login kr paayega. hr
/// resident ka apna unique id hoga aur guard ka v."
///
/// So this is the door-keeper screen: the admin enrols a person with their room number, a photo
/// and an ID proof, and the society issues a unique login ID plus a 4-digit PIN. The PIN is shown
/// once, here, and can be reissued at any time.
class AccessTab extends StatefulWidget {
  const AccessTab({super.key, required this.onChanged});
  final Future<void> Function() onChanged;

  @override
  State<AccessTab> createState() => _AccessTabState();
}

class _AccessTabState extends State<AccessTab> {
  late Future<List<dynamic>> _future = Api.credentials();
  String _filter = '';

  void _reload() => setState(() => _future = Api.credentials(role: _filter));

  Future<void> _openEnrolSheet(String role) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _EnrolSheet(role: role, onDone: () { _reload(); widget.onChanged(); }),
    );
  }

  Future<void> _reissue(Map<String, dynamic> row) async {
    final id = s(row, 'id');
    try {
      final out = await Api.reissuePin(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('New PIN'),
          content: Text('${s(row, 'name')}\nID: ${s(out, 'login_id')}\nPIN: ${s(out, 'pin')}',
              style: AppText.monoStyle.copyWith(fontSize: 14, color: AppColors.text)),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(title: 'Enrolment', kicker: 'Issue a society ID'),
        const SizedBox(height: 10),
        Glass(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A resident is enrolled with their room number, a photo and an ID proof. A guard is enrolled with a photo and an ID proof. Each one gets a unique ID and a 4-digit PIN, and only that ID opens their own screens.',
                style: AppText.bodySmall.copyWith(fontSize: 12, height: 1.5, color: AppColors.muted),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'Enrol resident',
                      icon: Icons.apartment_rounded,
                      onPressed: () => _openEnrolSheet('resident'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      label: 'Enrol guard',
                      icon: Icons.shield_rounded,
                      gradient: AppGrad.mint,
                      onPressed: () => _openEnrolSheet('guard'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionTitle(title: 'Issued IDs', kicker: 'Who can sign in'),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final f in const ['', 'resident', 'guard'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () { setState(() => _filter = f); _reload(); },
                  child: Pill(
                    f.isEmpty ? 'All' : (f == 'guard' ? 'Guards' : 'Residents'),
                    color: _filter == f ? AppColors.cyan : AppColors.muted,
                    dense: true,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<dynamic>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Glass(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2));
            }
            final rows = snap.data ?? const [];
            if (rows.isEmpty) {
              return const EmptyBlock(message: 'No ID issued yet. Enrol the first resident or guard above.');
            }
            return Column(
              children: rows.map((r) {
                final row = asMap(r);
                final photo = s(row, 'photo_url');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Glass(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        _Avatar(photo: photo, label: s(row, 'name')),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s(row, 'name'), style: AppText.bodyStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                '${s(row, 'login_id')}${s(row, 'unit').isEmpty ? '' : ' · ${s(row, 'unit')}'}',
                                style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.cyan),
                              ),
                            ],
                          ),
                        ),
                        Pill(s(row, 'role') == 'guard' ? 'Guard' : 'Resident',
                            color: s(row, 'role') == 'guard' ? AppColors.emerald : AppColors.cyan, dense: true),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: () => _reissue(row),
                          icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.muted),
                          tooltip: 'Reissue PIN',
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.photo, required this.label});
  final String photo;
  final String label;

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (photo.startsWith('data:image')) {
      try {
        child = Image.memory(base64Decode(photo.split(',').last), fit: BoxFit.cover);
      } catch (_) {
        child = _initials();
      }
    } else if (photo.startsWith('http')) {
      child = Image.network(photo, fit: BoxFit.cover);
    } else {
      child = _initials();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(width: 44, height: 44, child: child),
    );
  }

  Widget _initials() => Container(
        color: AppColors.surfaceHi,
        alignment: Alignment.center,
        child: Text(
          label.trim().isEmpty ? '?' : label.trim().split(' ').first.characters.first.toUpperCase(),
          style: AppText.h3.copyWith(fontSize: 16, color: AppColors.cyan),
        ),
      );
}

class _EnrolSheet extends StatefulWidget {
  const _EnrolSheet({required this.role, required this.onDone});
  final String role;
  final VoidCallback onDone;

  @override
  State<_EnrolSheet> createState() => _EnrolSheetState();
}

class _EnrolSheetState extends State<_EnrolSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _unit = TextEditingController();
  final _gate = TextEditingController(text: 'Gate 01');
  String _photo = '';
  String _photoPng = '';
  String _idProof = '';
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _issued;

  Future<void> _pick({required bool proof}) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 62,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final b64 = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      // The same photo is also kept as a square PNG: that is the copy the guard's
      // vigilance round is matched against, because the server can decode PNG directly.
      String png = '';
      if (!proof) {
        try {
          png = await PhotoBytes.squarePng(bytes);
        } catch (_) {
          png = '';
        }
      }
      setState(() {
        if (proof) {
          _idProof = b64;
        } else {
          _photo = b64;
          _photoPng = png;
        }
      });
    } catch (e) {
      setState(() => _error = 'Could not open the camera: $e');
    }
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name is required.');
      return;
    }
    if (widget.role == 'resident' && _unit.text.trim().isEmpty) {
      setState(() => _error = 'Room number is required for a resident.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final out = await Api.enrollPerson(
        role: widget.role,
        name: name,
        phone: _phone.text.trim(),
        unit: _unit.text.trim().toUpperCase(),
        gate: _gate.text.trim(),
        photo: _photo,
        photoPng: _photoPng,
        idProof: _idProof,
      );
      if (!mounted) return;
      setState(() { _busy = false; _issued = out; });
      widget.onDone();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _error = e.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isGuard = widget.role == 'guard';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: _issued != null ? _issuedCard() : _form(isGuard),
        ),
      ),
    );
  }

  Widget _issuedCard() {
    final out = asMap(_issued);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.check_circle_rounded, color: AppColors.emerald, size: 34),
        const SizedBox(height: 10),
        Text('ID issued', style: AppText.h2.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Hand these two to ${s(out, 'name')}. The PIN is shown only now; you can reissue it any time from the list.',
            style: AppText.bodySmall.copyWith(fontSize: 12, color: AppColors.muted, height: 1.5)),
        const SizedBox(height: 16),
        Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('LOGIN ID', style: AppText.kicker.copyWith(fontSize: 9)),
              const SizedBox(height: 4),
              SelectableText(s(out, 'login_id'), style: AppText.monoStyle.copyWith(fontSize: 18, color: AppColors.cyan, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Text('PIN', style: AppText.kicker.copyWith(fontSize: 9)),
              const SizedBox(height: 4),
              SelectableText(s(out, 'pin'), style: AppText.monoStyle.copyWith(fontSize: 22, color: AppColors.amber, fontWeight: FontWeight.w800, letterSpacing: 6)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppButton(label: 'Done', icon: Icons.done_rounded, onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }

  Widget _form(bool isGuard) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(isGuard ? 'Enrol a guard' : 'Enrol a resident', style: AppText.h2.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text(isGuard ? 'Photo and ID proof, then the gate they are posted at.' : 'Room number, photo and ID proof.',
            style: AppText.bodySmall.copyWith(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 16),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Full name')),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (10 digits)')),
        const SizedBox(height: 10),
        if (isGuard)
          TextField(controller: _gate, decoration: const InputDecoration(labelText: 'Posted at (gate)'))
        else
          TextField(controller: _unit, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Room / flat number')),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _ShotTile(
                label: 'Photo',
                done: _photo.isNotEmpty,
                icon: Icons.photo_camera_rounded,
                onTap: () => _pick(proof: false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ShotTile(
                label: 'ID proof',
                done: _idProof.isNotEmpty,
                icon: Icons.badge_rounded,
                onTap: () => _pick(proof: true),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: AppText.bodySmall.copyWith(color: AppColors.red)),
        ],
        const SizedBox(height: 16),
        AppButton(label: 'Issue ID', icon: Icons.vpn_key_rounded, busy: _busy, onPressed: _busy ? null : _submit),
      ],
    );
  }
}

class _ShotTile extends StatelessWidget {
  const _ShotTile({required this.label, required this.done, required this.icon, required this.onTap});
  final String label;
  final bool done;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 84,
        decoration: BoxDecoration(
          color: done ? AppColors.emerald.withValues(alpha: 0.12) : AppColors.surfaceHi,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: done ? AppColors.emerald.withValues(alpha: 0.5) : AppColors.line),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(done ? Icons.check_circle_rounded : icon, size: 22, color: done ? AppColors.emerald : AppColors.cyan),
            const SizedBox(height: 6),
            Text(done ? '$label added' : 'Add $label', style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}
