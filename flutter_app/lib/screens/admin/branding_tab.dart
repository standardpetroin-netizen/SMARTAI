import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/l10n.dart';
import '../../services/api_service.dart';
import '../../services/session.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The colony admin's own branding: upload the society logo, set the short
/// emblem letters and tagline, and pick the two brand colours. Everything here
/// shows up across the app - splash, unlock screen, home and every terminal.
class BrandingTab extends StatefulWidget {
  const BrandingTab({super.key, required this.society, required this.onChanged});

  final Map<String, dynamic> society;
  final Future<void> Function() onChanged;

  @override
  State<BrandingTab> createState() => _BrandingTabState();
}

class _BrandingTabState extends State<BrandingTab> {
  static const _maxBytes = 300 * 1024;

  late final TextEditingController _emblem =
      TextEditingController(text: '${widget.society['logo_emblem'] ?? 'SC'}');
  late final TextEditingController _tagline =
      TextEditingController(text: '${widget.society['tagline'] ?? ''}');
  late final TextEditingController _url =
      TextEditingController(text: _initialUrl());

  String _logo = '';
  String _primary = '#06B6D4';
  String _secondary = '#2563EB';
  bool _saving = false;
  String? _error;
  String? _note;

  static const _palette = <String>[
    '#06B6D4',
    '#2563EB',
    '#10B981',
    '#F59E0B',
    '#EF4444',
    '#8B5CF6',
    '#EC4899',
    '#14B8A6',
  ];

  String _initialUrl() {
    final raw = '${widget.society['logo_url'] ?? ''}';
    return raw.startsWith('http') ? raw : '';
  }

  @override
  void initState() {
    super.initState();
    final raw = '${widget.society['logo_url'] ?? ''}';
    _logo = raw;
    final primary = '${widget.society['primary_color'] ?? ''}';
    final secondary = '${widget.society['secondary_color'] ?? ''}';
    if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(primary)) _primary = primary.toUpperCase();
    if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(secondary)) _secondary = secondary.toUpperCase();
  }

  @override
  void dispose() {
    _emblem.dispose();
    _tagline.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _note = null;
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 88,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > _maxBytes) {
        setState(() => _error = 'c.logo_too_big'.tr);
        return;
      }
      final mime = _mimeOf(picked.name, bytes);
      final encoded = 'data:$mime;base64,${base64Encode(bytes)}';
      setState(() {
        _logo = encoded;
        _url.clear();
        _note = 'c.logo_ready'.tr;
      });
    } catch (err) {
      setState(() => _error = '$err');
    }
  }

  String _mimeOf(String name, Uint8List bytes) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    if (bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50) return 'image/png';
    return 'image/jpeg';
  }

  Future<void> _save() async {
    final emblem = _emblem.text.trim().toUpperCase();
    if (emblem.isEmpty) {
      setState(() => _error = 'c.logo_emblem_needed'.tr);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _note = null;
    });
    try {
      final logo = _url.text.trim().isEmpty ? _logo : _url.text.trim();
      final result = await Api.saveColonyBranding(
        logo: logo,
        emblem: emblem,
        tagline: _tagline.text.trim(),
        primaryColor: _primary,
        secondaryColor: _secondary,
      );
      final society = asMap(result['society']);
      await ColonySession.applyBranding(
        logoUrl: '${society['logo_url'] ?? ''}',
        emblem: emblem,
        tagline: _tagline.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _note = 'c.logo_saved'.tr;
      });
      await widget.onChanged();
    } on ApiException catch (err) {
      setState(() {
        _saving = false;
        _error = err.message;
      });
    } catch (err) {
      setState(() {
        _saving = false;
        _error = '$err';
      });
    }
  }

  Future<void> _remove() async {
    setState(() {
      _saving = true;
      _error = null;
      _note = null;
    });
    try {
      await Api.clearColonyLogo();
      await ColonySession.applyBranding(logoUrl: '');
      if (!mounted) return;
      setState(() {
        _logo = '';
        _url.clear();
        _saving = false;
        _note = 'c.logo_removed'.tr;
      });
      await widget.onChanged();
    } catch (err) {
      setState(() {
        _saving = false;
        _error = '$err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.society['name'] ?? ''}';
    final hasLogo = _logo.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Glass(
          padding: const EdgeInsets.all(15),
          accent: AppColors.cyan,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('c.logo_heading'.tr, style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
              const SizedBox(height: 10),
              Row(
                children: [
                  ColonyLogo(
                    emblem: _emblem.text.trim().isEmpty ? 'SC' : _emblem.text.trim(),
                    url: _url.text.trim().isEmpty ? _logo : _url.text.trim(),
                    size: 64,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: AppText.h3.copyWith(fontSize: 15), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 3),
                        Text(
                          hasLogo ? 'c.logo_uploaded'.tr : 'c.logo_none'.tr,
                          style: AppText.bodySmall.copyWith(fontSize: 11, color: hasLogo ? AppColors.emerald : AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppButton(
                    label: hasLogo ? 'c.logo_replace'.tr : 'c.logo_upload'.tr,
                    icon: Icons.upload_rounded,
                    dense: true,
                    onPressed: _saving ? null : _pick,
                  ),
                  if (hasLogo)
                    GhostButton(
                      label: 'c.logo_remove'.tr,
                      icon: Icons.delete_outline_rounded,
                      dense: true,
                      color: AppColors.red,
                      onPressed: _saving ? null : _remove,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'c.logo_help'.tr,
                style: AppText.bodySmall.copyWith(fontSize: 10.5, height: 1.5),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _url,
                onChanged: (_) => setState(() {}),
                style: AppText.bodySmall.copyWith(fontSize: 12, color: AppColors.text),
                decoration: _decoration('c.logo_url_hint'.tr, Icons.link_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Glass(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('c.logo_identity'.tr, style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('c.logo_emblem'.tr, style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _emblem,
                          onChanged: (_) => setState(() {}),
                          maxLength: 4,
                          textCapitalization: TextCapitalization.characters,
                          style: AppText.monoStyle.copyWith(fontSize: 14, letterSpacing: 1.5, color: AppColors.text),
                          decoration: _decoration('SC', Icons.short_text_rounded).copyWith(counterText: ''),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ColonyLogo(
                    emblem: _emblem.text.trim().isEmpty ? 'SC' : _emblem.text.trim(),
                    url: _url.text.trim().isEmpty ? _logo : _url.text.trim(),
                    size: 44,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('c.logo_tagline'.tr, style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted)),
              const SizedBox(height: 6),
              TextField(
                controller: _tagline,
                maxLength: 120,
                style: AppText.bodySmall.copyWith(fontSize: 12, color: AppColors.text),
                decoration: _decoration('c.logo_tagline_hint'.tr, Icons.format_quote_rounded).copyWith(counterText: ''),
              ),
              const SizedBox(height: 12),
              Text('c.logo_colours'.tr, style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in _palette)
                    GestureDetector(
                      onTap: () => setState(() => _primary = hex),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: _hexColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _primary == hex ? Colors.white : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: _primary == hex
                            ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in _palette)
                    GestureDetector(
                      onTap: () => setState(() => _secondary = hex),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: _hexColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _secondary == hex ? Colors.white : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: AppText.bodySmall.copyWith(color: AppColors.red)),
              ],
              if (_note != null) ...[
                const SizedBox(height: 12),
                Text(_note!, style: AppText.bodySmall.copyWith(color: AppColors.emerald)),
              ],
              const SizedBox(height: 14),
              AppButton(
                label: 'c.logo_save'.tr,
                icon: Icons.check_rounded,
                busy: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _hexColor(String hex) {
    final value = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x06B6D4;
    return Color(0xFF000000 | value);
  }

  InputDecoration _decoration(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        hintStyle: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.faint),
        prefixIcon: Icon(icon, size: 16, color: AppColors.cyan),
        isDense: true,
        filled: true,
        fillColor: const Color(0xFF0A1120),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.cyan, width: 1.3)),
      );
}
