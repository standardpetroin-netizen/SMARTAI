import 'dart:async';
import 'dart:math' as math;

import 'dart:convert';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'package:intl/intl.dart';

import '../theme.dart';

/* ===========================================================================
   Value helpers - the API returns raw records, so everything is defensive.
   =========================================================================== */

String s(dynamic row, String key, [String fallback = '']) {
  if (row is Map) {
    final v = row[key];
    if (v == null) return fallback;
    final text = '$v'.trim();
    return text.isEmpty ? fallback : text;
  }
  return fallback;
}

num numOf(dynamic row, String key, [num fallback = 0]) {
  if (row is Map) {
    final v = row[key];
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? fallback;
  }
  return fallback;
}

bool boolOf(dynamic row, String key, [bool fallback = false]) {
  if (row is Map) {
    final v = row[key];
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v == '1' || v.toLowerCase() == 'true';
  }
  return fallback;
}

List<dynamic> listOf(dynamic row, String key) {
  if (row is Map && row[key] is List) return row[key] as List;
  return const [];
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'SA';
  if (parts.length == 1) return parts.first.substring(0, math.min(2, parts.first.length)).toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

String money(num value) => _inr.format(value.round());

String compactMoney(num value) {
  if (value >= 10000000) return '₹${(value / 10000000).toStringAsFixed(2)}Cr';
  if (value >= 100000) return '₹${(value / 100000).toStringAsFixed(2)}L';
  if (value >= 1000) return '₹${(value / 1000).toStringAsFixed(1)}k';
  return money(value);
}

String litres(num value) {
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}k L';
  return '${value.round()} L';
}

String prettyDate(String raw) {
  if (raw.isEmpty) return '—';
  final parsed = DateTime.tryParse(raw.replaceAll(' ', 'T'));
  if (parsed == null) return raw;
  return DateFormat('d MMM yyyy').format(parsed);
}

String prettyDateTime(String raw) {
  if (raw.isEmpty) return '—';
  final parsed = DateTime.tryParse(raw.replaceAll(' ', 'T'));
  if (parsed == null) return raw;
  return DateFormat('d MMM · HH:mm').format(parsed);
}

/* ===========================================================================
   Toasts
   =========================================================================== */

void toastOk(BuildContext context, String message) => _toast(context, message, AppColors.emerald);
void toastWarn(BuildContext context, String message) => _toast(context, message, AppColors.amber);
void toastErr(BuildContext context, String message) => _toast(context, message, AppColors.red);

void _toast(BuildContext context, String message, Color accent) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      backgroundColor: AppColors.surfaceHi,
      duration: const Duration(seconds: 4),
      content: Row(
        children: [
          Container(width: 3, height: 30, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: AppText.bodyStyle.copyWith(color: AppColors.text))),
        ],
      ),
    ));
}

/* ===========================================================================
   Shell
   =========================================================================== */

class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(gradient: AppGrad.page),
          child: SizedBox.expand(),
        ),
        Positioned(
          top: -180,
          right: -120,
          child: _Bloom(color: AppColors.cyan, size: 380),
        ),
        Positioned(
          bottom: -200,
          left: -140,
          child: _Bloom(color: AppColors.blue, size: 420),
        ),
        child,
      ],
    );
  }
}

class _Bloom extends StatelessWidget {
  const _Bloom({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0.0)]),
        ),
      ),
    );
  }
}

/// Standard terminal page frame: backdrop, optional back button, header, body.
class TerminalScaffold extends StatelessWidget {
  const TerminalScaffold({
    super.key,
    required this.title,
    required this.kicker,
    this.subtitle,
    this.onBack,
    this.actions = const [],
    this.headerExtra,
    this.body,
    this.child,
    this.padded = true,
    this.maxWidth = 1180,
    this.footer,
  });

  final String title;
  final String kicker;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final Widget? headerExtra;
  final Widget? body;
  final Widget? child;
  final bool padded;
  final double maxWidth;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final content = child ?? body ?? const SizedBox.shrink();
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: AppBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(padded ? 18 : 0, 10, padded ? 18 : 0, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _TerminalHeader(
                            title: title,
                            kicker: kicker,
                            subtitle: subtitle,
                            onBack: onBack,
                            actions: actions,
                          ),
                          if (headerExtra != null) ...[const SizedBox(height: 16), headerExtra!],
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(padded ? 18 : 0, 8, padded ? 18 : 0, 28),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        content,
                        if (footer != null) ...[const SizedBox(height: 22), footer!],
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TerminalHeader extends StatelessWidget {
  const _TerminalHeader({
    required this.title,
    required this.kicker,
    this.subtitle,
    this.onBack,
    this.actions = const [],
  });

  final String title;
  final String kicker;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (onBack != null) ...[
              _CircleButton(icon: Icons.arrow_back_rounded, onTap: onBack!, tooltip: 'c.back'.tr),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kicker.toUpperCase(), style: AppText.kicker),
                  const SizedBox(height: 6),
                  Text(title, style: AppText.h2, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            ...actions,
            const SizedBox(width: 8),
            _CircleButton(
              icon: Icons.language_rounded,
              onTap: () => L10n.openPicker(context),
              tooltip: 'c.change_language'.tr,
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: AppText.bodySmall.copyWith(height: 1.5)),
        ],
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.surfaceHi,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        child: Icon(icon, size: 18, color: AppColors.textSoft),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/* ===========================================================================
   Surfaces
   =========================================================================== */

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.radius = AppRadius.lg,
    this.onTap,
    this.glow = false,
    this.tint,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final double radius;
  final VoidCallback? onTap;
  final bool glow;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final border = accent ?? Colors.white;
    final container = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (tint ?? AppColors.surface).withValues(alpha: 0.92),
            AppColors.inkSoft.withValues(alpha: 0.96),
          ],
        ),
        border: Border.all(color: border.withValues(alpha: accent == null ? 0.07 : 0.28)),
        boxShadow: [
          const BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 14)),
          if (glow && accent != null)
            BoxShadow(color: accent!.withValues(alpha: 0.22), blurRadius: 32, spreadRadius: -6),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return container;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: container,
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({
    super.key,
    required this.title,
    this.kicker,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? kicker;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kicker != null) ...[
                  Text(kicker!.toUpperCase(), style: AppText.kicker.copyWith(color: AppColors.faint)),
                  const SizedBox(height: 4),
                ],
                Text(title, style: AppText.h3.copyWith(fontSize: 17)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: AppText.bodySmall),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.color, this.icon, this.dense = false});

  final String label;
  final Color? color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = color ?? signalFor(label);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.36)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 10 : 12, color: c),
            const SizedBox(width: 5),
          ] else ...[
            Container(width: 5, height: 5, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 6),
          ],
          Text(
            label.replaceAll('_', ' ').toUpperCase(),
            style: AppText.monoStyle.copyWith(
              fontSize: dense ? 9 : 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color = AppColors.emerald, this.size = 8});
  final Color color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return SizedBox(
          width: widget.size * 2.4,
          height: widget.size * 2.4,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1 + t * 1.4),
                height: widget.size * (1 + t * 1.4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.28 * (1 - t)),
                ),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
              ),
            ],
          ),
        );
      },
    );
  }
}

/* ===========================================================================
   Metrics
   =========================================================================== */

class Metric extends StatelessWidget {
  const Metric({
    super.key,
    required this.label,
    required this.value,
    this.sub,
    this.accent = AppColors.cyan,
    this.icon,
    this.trailing,
  });

  final String label;
  final String value;
  final String? sub;
  final Color accent;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(14),
      accent: accent,
      radius: AppRadius.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: accent),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppText.metric.copyWith(fontSize: 24, color: AppColors.text)),
          ),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(sub!, style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.35), maxLines: 2),
          ],
        ],
      ),
    );
  }
}

class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children, this.columns = 2});
  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final cols = constraints.maxWidth > 900 ? columns + 2 : (constraints.maxWidth > 620 ? columns + 1 : columns);
      final spacing = 10.0;
      final width = (constraints.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: children.map((c) => SizedBox(width: width, child: c)).toList(),
      );
    });
  }
}

class Ring extends StatelessWidget {
  const Ring({
    super.key,
    required this.value,
    this.size = 84,
    this.color = AppColors.cyan,
    this.label,
    this.sub,
    this.thickness = 8,
  });

  final double value; // 0..1
  final double size;
  final Color color;
  final String? label;
  final String? sub;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(value: value.clamp(0, 1), color: color, thickness: thickness),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label ?? '${(value * 100).round()}%',
                style: AppText.metric.copyWith(fontSize: size * 0.24, color: AppColors.text),
              ),
              if (sub != null)
                Text(sub!, style: AppText.monoStyle.copyWith(fontSize: 8, letterSpacing: 0.6, color: AppColors.faint)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.thickness});
  final double value;
  final Color color;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(thickness / 2, thickness / 2) & Size(size.width - thickness, size.height - thickness);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..color = AppColors.line;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);

    final shader = SweepGradient(
      startAngle: -math.pi / 2,
      endAngle: math.pi * 1.5,
      colors: [color.withValues(alpha: 0.55), color],
    ).createShader(rect);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = thickness
      ..shader = shader;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.color != color || old.thickness != thickness;
}

class LevelBar extends StatelessWidget {
  const LevelBar({
    super.key,
    required this.value,
    this.color = AppColors.cyan,
    this.height = 8,
    this.threshold = 0.95,
    this.showThreshold = true,
  });

  final double value; // 0..1
  final Color color;
  final double height;
  final double threshold;
  final bool showThreshold;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      return SizedBox(
        height: height,
        child: Stack(
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(color: AppColors.lineSoft, borderRadius: BorderRadius.circular(999)),
            ),
            Container(
              height: height,
              width: math.max(4, w * value.clamp(0, 1)),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(colors: [color.withValues(alpha: 0.7), color]),
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12)],
              ),
            ),
            if (showThreshold)
              Positioned(
                left: w * threshold,
                child: Container(width: 1.5, height: height, color: AppColors.red.withValues(alpha: 0.7)),
              ),
          ],
        ),
      );
    });
  }
}

class KeyValue extends StatelessWidget {
  const KeyValue({super.key, required this.label, required this.value, this.mono = true, this.color});
  final String label;
  final String value;
  final bool mono;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: AppText.bodySmall.copyWith(fontSize: 11.5)),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: (mono ? AppText.monoStyle : AppText.bodySmall).copyWith(
                fontSize: 11.5,
                color: color ?? AppColors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DividerLabel extends StatelessWidget {
  const DividerLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Text(text.toUpperCase(), style: AppText.kicker.copyWith(color: color ?? AppColors.faint, fontSize: 9.5)),
          const SizedBox(width: 10),
          const Expanded(child: Divider(color: AppColors.lineSoft, height: 1)),
        ],
      ),
    );
  }
}

/* ===========================================================================
   Actions
   =========================================================================== */

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.gradient = AppGrad.cyan,
    this.expand = false,
    this.busy = false,
    this.dense = false,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final List<Color> gradient;
  final bool expand;
  final bool busy;
  final bool dense;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF04121A)),
          )
        else if (icon != null)
          Icon(icon, size: dense ? 14 : 16, color: const Color(0xFF04121A)),
        if (busy || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.bodySmall.copyWith(
              fontSize: dense ? 11.5 : 13,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF04121A),
              letterSpacing: 0.1,
            ),
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16, vertical: dense ? 9 : 13),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: color != null ? [color!, color!] : gradient),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: (color ?? gradient.last).withValues(alpha: 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.color = AppColors.cyan,
    this.dense = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool dense;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: dense ? 11 : 14, vertical: dense ? 8 : 11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: color.withValues(alpha: 0.34)),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: dense ? 13 : 15, color: color), const SizedBox(width: 7)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySmall.copyWith(
                    fontSize: dense ? 11 : 12.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ActionCard extends StatelessWidget {
  const ActionCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.accent = AppColors.cyan,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color accent;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Glass(
      onTap: onTap,
      padding: const EdgeInsets.all(13),
      radius: AppRadius.md,
      accent: accent,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [accent.withValues(alpha: 0.9), accent.withValues(alpha: 0.45)]),
              borderRadius: BorderRadius.circular(12),
              boxShadow: AppShadow.glow(accent, blur: 16, opacity: 0.28),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFF04121A)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppText.bodySmall.copyWith(fontSize: 11), maxLines: 2),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing! else const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.faint),
        ],
      ),
    );
  }
}

class ChipSelector extends StatelessWidget {
  const ChipSelector({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
    this.accent = AppColors.cyan,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelect;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final option = options[i];
          final active = option == selected;
          return GestureDetector(
            onTap: () => onSelect(option),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? accent.withValues(alpha: 0.16) : AppColors.surfaceHi,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: active ? accent.withValues(alpha: 0.55) : AppColors.line),
              ),
              child: Text(
                option,
                style: AppText.bodySmall.copyWith(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                  color: active ? accent : AppColors.muted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/* ===========================================================================
   Alerts
   =========================================================================== */

class AlertStrip extends StatelessWidget {
  const AlertStrip({
    super.key,
    required this.title,
    required this.message,
    this.detail,
    this.severity = 'CRITICAL',
    this.actions = const [],
    this.icon = Icons.warning_amber_rounded,
  });

  final String title;
  final String message;
  final String? detail;
  final String severity;
  final List<Widget> actions;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final critical = severity.toUpperCase() == 'CRITICAL';
    final accent = critical ? AppColors.red : AppColors.amber;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        gradient: LinearGradient(
          colors: [accent.withValues(alpha: 0.20), AppColors.surface.withValues(alpha: 0.9)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.18), blurRadius: 26, spreadRadius: -6)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PulseDot(color: accent, size: 8),
              const SizedBox(width: 8),
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: AppText.monoStyle.copyWith(fontSize: 10, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: accent),
                ),
              ),
              Pill(severity, color: accent, dense: true),
            ],
          ),
          const SizedBox(height: 9),
          Text(message, style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13.5)),
          if (detail != null) ...[
            const SizedBox(height: 5),
            Text(detail!, style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.45)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/* ===========================================================================
   Async states
   =========================================================================== */

class AsyncView<T> extends StatefulWidget {
  const AsyncView({
    super.key,
    required this.future,
    required this.builder,
    this.onRetry,
    this.loading,
  });

  final Future<T> future;
  final Widget Function(BuildContext context, T data) builder;
  final VoidCallback? onRetry;
  final Widget? loading;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.future;

  @override
  void didUpdateWidget(covariant AsyncView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.future != widget.future) _future = widget.future;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return widget.loading ?? const LoadingBlock();
        }
        if (snapshot.hasError) {
          return ErrorBlock(
            message: '${snapshot.error}',
            onRetry: widget.onRetry == null
                ? null
                : () {
                    setState(() => _future = widget.future);
                    widget.onRetry!.call();
                  },
          );
        }
        return widget.builder(context, snapshot.data as T);
      },
    );
  }
}

class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key, this.height = 130});
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      alignment: Alignment.center,
      child: const SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.cyan),
      ),
    );
  }
}

class ErrorBlock extends StatelessWidget {
  const ErrorBlock({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Glass(
      accent: AppColors.red,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_off_rounded, size: 16, color: AppColors.red),
              const SizedBox(width: 8),
              Text('LINK INTERRUPTED', style: AppText.kicker.copyWith(color: AppColors.red)),
            ],
          ),
          const SizedBox(height: 8),
          Text(message, style: AppText.bodySmall.copyWith(height: 1.5)),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            GhostButton(label: 'Retry', icon: Icons.refresh_rounded, onPressed: onRetry, color: AppColors.red, dense: true),
          ],
        ],
      ),
    );
  }
}

class EmptyBlock extends StatelessWidget {
  const EmptyBlock({super.key, required this.message, this.icon = Icons.inbox_rounded});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Column(
        children: [
          Icon(icon, size: 22, color: AppColors.faint),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: AppText.bodySmall),
        ],
      ),
    );
  }
}

/* ===========================================================================
   Forms
   =========================================================================== */

Future<T?> showAppSheet<T>(BuildContext context, {required String title, required Widget child, String? subtitle}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.inkSoft,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                const SizedBox(height: 16),
                Text(title, style: AppText.h3.copyWith(fontSize: 18)),
                if (subtitle != null) ...[
                  const SizedBox(height: 5),
                  Text(subtitle, style: AppText.bodySmall),
                ],
                const SizedBox(height: 16),
                child,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class AppField extends StatelessWidget {
  const AppField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.keyboard,
    this.maxLines = 1,
    this.obscure = false,
    this.mono = false,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboard;
  final int maxLines;
  final bool obscure;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboard,
          maxLines: maxLines,
          obscureText: obscure,
          style: (mono ? AppText.monoStyle : AppText.bodyStyle).copyWith(color: AppColors.text, fontSize: 13),
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}

class AppSelect extends StatelessWidget {
  const AppSelect({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.surfaceHi,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.line),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: options.contains(value) ? value : options.first,
              isExpanded: true,
              dropdownColor: AppColors.surfaceHi,
              icon: const Icon(Icons.expand_more_rounded, size: 18, color: AppColors.muted),
              style: AppText.bodyStyle.copyWith(color: AppColors.text, fontSize: 13),
              items: options
                  .map((o) => DropdownMenuItem(value: o, child: Text(o, style: AppText.bodyStyle.copyWith(fontSize: 13, color: AppColors.text))))
                  .toList(),
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Simple inline data table that adapts to narrow screens.
class MiniTable extends StatelessWidget {
  const MiniTable({super.key, required this.columns, required this.rows, this.emptyMessage = 'No rows'});

  final List<String> columns;
  final List<List<Widget>> rows;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyBlock(message: emptyMessage);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 34,
        dataRowMinHeight: 40,
        dataRowMaxHeight: 54,
        horizontalMargin: 8,
        columnSpacing: 18,
        headingTextStyle: AppText.monoStyle.copyWith(fontSize: 9.5, letterSpacing: 1, color: AppColors.faint),
        dataTextStyle: AppText.bodySmall.copyWith(fontSize: 12, color: AppColors.textSoft),
        columns: columns.map((c) => DataColumn(label: Text(c.toUpperCase()))).toList(),
        rows: rows
            .map((cells) => DataRow(
                  cells: cells.map((c) => DataCell(c)).toList(),
                ))
            .toList(),
      ),
    );
  }
}

class StatChip extends StatelessWidget {
  const StatChip({super.key, required this.label, required this.value, this.color = AppColors.cyan, this.icon});
  final String label;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.26)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 6)],
          Text(
            label,
            style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.muted),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: AppText.monoStyle.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }
}

/// Tiny sparkline used in audit trails and telemetry footers.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, this.color = AppColors.cyan, this.height = 34});
  final List<double> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(values: values, color: color)),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({required this.values, required this.color});
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final span = (maxV - minV).abs() < 0.001 ? 1 : maxV - minV;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - ((values[i] - minV) / span) * (size.height - 6) - 3;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.32), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.values != values || old.color != color;
}

/// The smartaisociety app mark: a signal crown over a living city block.
class SmartMark extends StatelessWidget {
  const SmartMark({super.key, this.size = 56, this.radius = 16});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF22D3EE), Color(0xFF2563EB)],
        ),
        boxShadow: AppShadow.glow(AppColors.cyan, blur: 26, opacity: 0.30),
      ),
      child: CustomPaint(painter: _SmartMarkPainter()),
    );
  }
}

class _SmartMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final k = w / 48; // the site logo is drawn on a 48x48 grid

    Offset p(double x, double y) => Offset(x * k, y * k);

    // Same isometric towers as the smartaisociety brand mark.
    final left = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF38BDF8), Color(0xFF1D4ED8)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    final right = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF818CF8), Color(0xFF312E81)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    final top = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, Color(0xFF93C5FD)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    Path face(List<Offset> points) => Path()..addPolygon(points, true);

    // back tower
    canvas.drawPath(face([p(28, 8), p(36, 12), p(36, 32), p(28, 28)]), right..color = right.color.withValues(alpha: 0.8));
    canvas.drawPath(face([p(20, 12), p(28, 8), p(28, 28), p(20, 32)]), left..color = left.color.withValues(alpha: 0.8));
    canvas.drawPath(face([p(28, 8), p(36, 12), p(28, 16), p(20, 12)]), top..color = top.color.withValues(alpha: 0.9));

    // front high-rise
    canvas.drawPath(face([p(24, 16), p(34, 21), p(34, 42), p(24, 37)]), right..color = right.color.withValues(alpha: 1));
    canvas.drawPath(face([p(14, 21), p(24, 16), p(24, 37), p(14, 42)]), left..color = left.color.withValues(alpha: 1));
    canvas.drawPath(face([p(24, 16), p(34, 21), p(24, 26), p(14, 21)]), top..color = top.color.withValues(alpha: 1));

    // architectural grid lines
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 0.75 * k
      ..strokeCap = StrokeCap.round;
    for (final dy in [26.0, 31.0, 36.0]) {
      canvas.drawLine(p(16, dy), p(22, dy - 3), line);
      canvas.drawLine(p(26, dy - 3), p(32, dy), line);
    }

    // orbit ring
    canvas.save();
    canvas.translate(w / 2, h * 25 / 48);
    canvas.rotate(-15 * math.pi / 180);
    final ring = Paint()
      ..color = const Color(0xFF38BDF8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * k;
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 36 * k, height: 14 * k), ring);
    canvas.restore();

    // beacon sensor
    canvas.drawCircle(p(36, 20), 4 * k, Paint()..color = const Color(0xFF34D399).withValues(alpha: 0.35));
    canvas.drawCircle(
      p(36, 20),
      2.2 * k,
      Paint()
        ..shader = const LinearGradient(colors: [Color(0xFF10B981), Color(0xFF059669)])
            .createShader(Rect.fromCircle(center: p(36, 20), radius: 2.2 * k)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Square emblem used for a colony's initials.
class EmblemBadge extends StatelessWidget {
  const EmblemBadge({super.key, required this.text, this.size = 40, this.accent});

  final String text;
  final double size;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppColors.cyan;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.06)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontFamily: AppText.display,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          color: color,
        ),
      ),
    );
  }
}

/// The colony's own logo, wherever the app brands itself. Falls back to the
/// short emblem letters when no logo has been uploaded, and to the emblem again
/// if the uploaded image cannot be decoded.
class ColonyLogo extends StatelessWidget {
  const ColonyLogo({
    super.key,
    required this.emblem,
    this.url = '',
    this.size = 40,
    this.accent,
    this.rounded = false,
  });

  final String emblem;
  final String url;
  final double size;
  final Color? accent;

  /// Fully rounded (a circle) instead of the default squircle.
  final bool rounded;

  static ImageProvider? providerFor(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('data:image/')) {
      final comma = raw.indexOf(',');
      if (comma < 0) return null;
      try {
        return MemoryImage(base64Decode(raw.substring(comma + 1).replaceAll(RegExp(r'\s'), '')));
      } catch (_) {
        return null;
      }
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) return NetworkImage(raw);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppColors.cyan;
    final radius = rounded ? size : size * 0.3;
    final image = providerFor(url);

    if (image == null) {
      return EmblemBadge(text: emblem, size: size, accent: accent);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.surfaceHi,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image(
        image: image,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, _, __) => EmblemBadge(text: emblem, size: size, accent: accent),
      ),
    );
  }
}
