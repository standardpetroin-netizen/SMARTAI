import 'package:flutter/material.dart';

import '../theme.dart';

/// Screen scaffold: ink backdrop, soft cyan glow, mono kicker + display title.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.kicker,
    required this.child,
    this.subtitle,
    this.actions = const [],
    this.onBack,
    this.accent = AppColors.cyan,
    this.floating,
  });

  final String title;
  final String kicker;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final Color accent;
  final Widget? floating;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final wide = width >= 900;

    return Scaffold(
      backgroundColor: AppColors.ink,
      floatingActionButton: floating,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.7, -1.0),
                  radius: 1.4,
                  colors: [accent.withValues(alpha: 0.16), AppColors.ink],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1180 : 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(wide ? 28 : 18, 14, wide ? 28 : 18, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (onBack != null) ...[
                                _IconTap(
                                  icon: Icons.arrow_back_rounded,
                                  onTap: onBack!,
                                  label: 'Back',
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Text(kicker.toUpperCase(), style: AppText.kicker.copyWith(color: accent)),
                              ),
                              ...actions,
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(title, style: AppText.h1.copyWith(fontSize: wide ? 36 : 28)),
                          if (subtitle != null) ...[
                            const SizedBox(height: 6),
                            Text(subtitle!, style: AppText.bodySmall),
                          ],
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconTap extends StatelessWidget {
  const _IconTap({required this.icon, required this.onTap, required this.label});
  final IconData icon;
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.surfaceHi,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.line),
          ),
          child: Icon(icon, size: 18, color: AppColors.text),
        ),
      ),
    );
  }
}

/// Frosted panel with a hairline gradient border.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.glow = false,
    this.radius = 18,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final bool glow;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tint = accent ?? AppColors.line;
    final box = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tint.withValues(alpha: accent == null ? 1 : 0.55),
            AppColors.lineSoft,
            AppColors.lineSoft,
          ],
        ),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: tint.withValues(alpha: 0.22),
                  blurRadius: 26,
                  spreadRadius: -6,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.all(1),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(radius - 1),
        ),
        child: child,
      ),
    );

    if (onTap == null) return box;
    return InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      child: box,
    );
  }
}

class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key, this.color = AppColors.cyan, this.trailing});
  final String text;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(text.toUpperCase(), style: AppText.kicker.copyWith(color: color))),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.color = AppColors.cyan, this.solid = false, this.icon});
  final String label;
  final Color color;
  final bool solid;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: solid ? 1 : 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: solid ? AppColors.ink : color),
            const SizedBox(width: 4),
          ],
          Text(
            label.toUpperCase(),
            style: AppText.monoStyle.copyWith(
              fontSize: 9.5,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w600,
              color: solid ? AppColors.ink : color,
            ),
          ),
        ],
      ),
    );
  }
}

class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.color = AppColors.emerald, this.size = 7});
  final Color color;
  final double size;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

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
        final t = 0.35 + _c.value * 0.65;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: t),
                blurRadius: 8,
                spreadRadius: 2,
              ),
            ],
          ),
        );
      },
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.caption,
    this.accent = AppColors.cyan,
    this.icon,
  });

  final String label;
  final String value;
  final String? unit;
  final String? caption;
  final Color accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(14),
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
                  style: AppText.monoStyle.copyWith(fontSize: 9.5, letterSpacing: 1.1, color: AppColors.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  style: AppText.metric.copyWith(color: accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 4),
                Text(unit!, style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted)),
              ],
            ],
          ),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!, style: AppText.bodySmall.copyWith(fontSize: 11), maxLines: 2),
          ],
        ],
      ),
    );
  }
}

class Meter extends StatelessWidget {
  const Meter({
    super.key,
    required this.value,
    this.height = 7,
    this.colors = AppColors.cyanGrad,
    this.track = AppColors.lineSoft,
  });

  final double value; // 0..1
  final double height;
  final List<Color> colors;
  final Color track;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Stack(
        children: [
          Container(height: height, color: track),
          FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(
              height: height,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors),
                boxShadow: [BoxShadow(color: colors.first.withValues(alpha: 0.45), blurRadius: 8)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({super.key, required this.label, required this.value, this.accent, this.mono = false});
  final String label;
  final String value;
  final Color? accent;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label.toUpperCase(),
              style: AppText.monoStyle.copyWith(fontSize: 9.5, letterSpacing: 1.0, color: AppColors.muted),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: (mono ? AppText.monoStyle : AppText.bodySmall).copyWith(
                color: accent ?? AppColors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.colors = AppColors.cyanGrad,
    this.ghost = false,
    this.busy = false,
    this.expand = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final List<Color> colors;
  final bool ghost;
  final bool busy;
  final bool expand;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || busy;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink),
          )
        else if (icon != null)
          Icon(icon, size: 15, color: ghost ? AppColors.text : AppColors.ink),
        if (busy || icon != null) const SizedBox(width: 7),
        Text(
          label,
          style: AppText.bodySmall.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
            color: ghost ? AppColors.text : AppColors.ink,
          ),
        ),
      ],
    );

    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: disabled ? null : onPressed,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16, vertical: dense ? 9 : 12),
            decoration: BoxDecoration(
              gradient: ghost ? null : LinearGradient(colors: colors),
              color: ghost ? AppColors.surfaceHi : null,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ghost ? AppColors.line : Colors.transparent),
              boxShadow: ghost
                  ? null
                  : [BoxShadow(color: colors.first.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.future,
    required this.builder,
    this.onRetry,
    this.loadingLabel = 'Syncing live telemetry',
  });

  final Future<T> future;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final String loadingLabel;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 42),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(height: 14),
                Text(loadingLabel.toUpperCase(), style: AppText.kicker.copyWith(color: AppColors.muted)),
              ],
            ),
          );
        }
        if (snapshot.hasError) {
          return Panel(
            accent: AppColors.red,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.wifi_off_rounded, size: 16, color: AppColors.red),
                    const SizedBox(width: 8),
                    Text('LINK OFFLINE', style: AppText.kicker.copyWith(color: AppColors.red)),
                  ],
                ),
                const SizedBox(height: 8),
                Text('${snapshot.error}', style: AppText.bodySmall),
                if (onRetry != null) ...[
                  const SizedBox(height: 12),
                  AppButton(label: 'Retry', icon: Icons.refresh_rounded, onPressed: onRetry, dense: true),
                ],
              ],
            ),
          );
        }
        return builder(snapshot.data as T);
      },
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.message, {super.key, this.icon = Icons.inbox_rounded});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.faint),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: AppText.bodySmall)),
        ],
      ),
    );
  }
}

/// Styled modal sheet used by every form in the app.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required String title,
  required String kicker,
  required Widget child,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.inkSoft,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(kicker.toUpperCase(), style: AppText.kicker),
              const SizedBox(height: 6),
              Text(title, style: AppText.h2),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    ),
  );
}

InputDecoration appField(String label, {String? hint, IconData? icon}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, size: 17, color: AppColors.muted),
    labelStyle: AppText.bodySmall,
  );
}

void toast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              size: 16,
              color: error ? AppColors.red : AppColors.emerald,
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}
