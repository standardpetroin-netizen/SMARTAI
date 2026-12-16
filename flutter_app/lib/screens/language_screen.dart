import 'package:flutter/material.dart';

import '../l10n/dict.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Shown once right after the splash, and again from the globe icon anywhere in
/// the app. Picking a language applies it immediately so the user can see it.
class LanguagePickerScreen extends StatefulWidget {
  const LanguagePickerScreen({super.key, this.onDone, this.standalone = false});

  /// Called after the first-run choice. Null when opened over an existing screen.
  final VoidCallback? onDone;

  /// Opened from the globe icon: pops itself instead of continuing onboarding.
  final bool standalone;

  @override
  State<LanguagePickerScreen> createState() => _LanguagePickerScreenState();
}

class _LanguagePickerScreenState extends State<LanguagePickerScreen> {
  late String _selected = L10n.code;

  Future<void> _pick(String code) async {
    setState(() => _selected = code);
    await L10n.choose(code);
  }

  void _finish() {
    if (widget.standalone) {
      Navigator.of(context).pop();
    } else {
      widget.onDone?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: L10n.lang,
      builder: (context, _, __) => Scaffold(
        backgroundColor: AppColors.ink,
        body: AppBackdrop(
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (widget.standalone)
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.arrow_back_rounded, color: AppColors.muted, size: 20),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            ),
                          const SmartMark(size: 38, radius: 12),
                          const SizedBox(width: 10),
                          const Text(
                            'smartaisociety',
                            style: TextStyle(
                              fontFamily: AppText.display,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: AppColors.text,
                            ),
                          ),
                          const Spacer(),
                          Pill('lang.chip'.tr, color: AppColors.cyan, dense: true),
                        ],
                      ),
                      const SizedBox(height: 28),
                      Text('lang.title'.tr, style: AppText.h1.copyWith(fontSize: 27)),
                      const SizedBox(height: 8),
                      Text(
                        'lang.subtitle'.tr,
                        style: AppText.bodyStyle.copyWith(color: AppColors.muted, height: 1.55),
                      ),
                      const SizedBox(height: 22),
                      for (final code in kLangOrder) ...[
                        _LangTile(
                          code: code,
                          selected: code == _selected,
                          onTap: () => _pick(code),
                        ),
                        const SizedBox(height: 9),
                      ],
                      const SizedBox(height: 12),
                      AppButton(
                        label: widget.standalone ? 'c.close'.tr : 'lang.continue'.tr,
                        icon: widget.standalone ? Icons.check_rounded : Icons.arrow_forward_rounded,
                        onPressed: _finish,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LangTile extends StatelessWidget {
  const _LangTile({required this.code, required this.selected, required this.onTap});

  final String code;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meta = kLangMeta[code] ?? const ['English', 'English', false];
    final native = '${meta[0]}';
    final english = '${meta[1]}';
    final rtl = meta[2] == true;
    final accent = selected ? AppColors.cyan : AppColors.line;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.cyan.withValues(alpha: 0.10) : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent, width: selected ? 1.4 : 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    native,
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    style: AppText.h3.copyWith(fontSize: 15, color: selected ? AppColors.cyan : AppColors.text),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$english · ${L10n.inLang(code, 'lang.title')}',
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 19,
              color: selected ? AppColors.cyan : AppColors.faint,
            ),
          ],
        ),
      ),
    );
  }
}
