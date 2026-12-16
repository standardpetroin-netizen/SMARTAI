import 'package:flutter/material.dart';

/// Design tokens lifted from the smartaisociety.com web theme:
/// ink navy surfaces, cyan accent (#06B6D4), brand blue (#2563EB),
/// Outfit for display, Plus Jakarta Sans for body, JetBrains Mono for telemetry.
class AppColors {
  static const ink = Color(0xFF05070D);
  static const inkSoft = Color(0xFF0A0F1A);
  static const surface = Color(0xFF0B1220);
  static const surfaceHi = Color(0xFF111A2B);
  static const line = Color(0xFF1E293B);
  static const lineSoft = Color(0xFF162033);

  static const brandDark = Color(0xFF0F172A);
  static const blue = Color(0xFF2563EB);
  static const cyan = Color(0xFF06B6D4);
  static const emerald = Color(0xFF10B981);
  static const amber = Color(0xFFF59E0B);
  static const red = Color(0xFFEF4444);
  static const violet = Color(0xFF8B5CF6);

  static const text = Color(0xFFE6EDF7);
  static const textSoft = Color(0xFFB6C4D8);
  static const muted = Color(0xFF8FA3BF);
  static const faint = Color(0xFF64748B);

  static const cyanGrad = [cyan, blue];
  static const mintGrad = [Color(0xFF34D399), Color(0xFF06B6D4)];
  static const amberGrad = [Color(0xFFFBBF24), Color(0xFFF97316)];
  static const dangerGrad = [Color(0xFFFB7185), Color(0xFFEF4444)];
  static const violetGrad = [Color(0xFFA78BFA), Color(0xFF6366F1)];
}

class AppText {
  static const display = 'Outfit';
  static const body = 'PlusJakartaSans';
  static const mono = 'JetBrainsMono';

  /// Devanagari, Arabic, Tamil, Telugu, Kannada, Malayalam, Bengali, Gujarati,
  /// Gurmukhi and Odia all ship with the app, so a language switch never shows
  /// empty boxes and never waits on a font download.
  static const scriptFallback = <String>[
    'NotoDevanagari',
    'NotoArabic',
    'NotoTamil',
    'NotoTelugu',
    'NotoKannada',
    'NotoMalayalam',
    'NotoBengali',
    'NotoGujarati',
    'NotoGurmukhi',
    'NotoOriya',
  ];

  static const h1 = TextStyle(
    fontFamily: display,
    fontFamilyFallback: scriptFallback,
    fontSize: 34,
    height: 1.05,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.1,
    color: AppColors.text,
  );
  static const h2 = TextStyle(
    fontFamily: display,
    fontFamilyFallback: scriptFallback,
    fontSize: 22,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: AppColors.text,
  );
  static const h3 = TextStyle(
    fontFamily: display,
    fontFamilyFallback: scriptFallback,
    fontSize: 16,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    color: AppColors.text,
  );
  static const bodyStyle = TextStyle(
    fontFamily: body,
    fontFamilyFallback: scriptFallback,
    fontSize: 13.5,
    height: 1.5,
    color: AppColors.textSoft,
  );
  static const bodySmall = TextStyle(
    fontFamily: body,
    fontFamilyFallback: scriptFallback,
    fontSize: 12,
    height: 1.45,
    color: AppColors.muted,
  );
  static const monoStyle = TextStyle(
    fontFamily: mono,
    fontFamilyFallback: scriptFallback,
    fontSize: 11.5,
    height: 1.4,
    letterSpacing: 0.2,
    color: AppColors.textSoft,
  );
  static const kicker = TextStyle(
    fontFamily: mono,
    fontFamilyFallback: scriptFallback,
    fontSize: 10,
    height: 1.2,
    letterSpacing: 1.8,
    fontWeight: FontWeight.w600,
    color: AppColors.cyan,
  );
  static const metric = TextStyle(
    fontFamily: display,
    fontFamilyFallback: scriptFallback,
    fontSize: 26,
    height: 1.05,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    color: AppColors.text,
  );
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.ink,
    canvasColor: AppColors.ink,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.cyan,
      secondary: AppColors.blue,
      surface: AppColors.surface,
      error: AppColors.red,
      onPrimary: Color(0xFF04121A),
      onSurface: AppColors.text,
    ),
    fontFamily: AppText.body,
    fontFamilyFallback: AppText.scriptFallback,
    splashFactory: InkSparkle.splashFactory,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: AppText.body,
      fontFamilyFallback: AppText.scriptFallback,
      bodyColor: AppColors.textSoft,
      displayColor: AppColors.text,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: AppColors.text,
    ),
    dividerTheme: const DividerThemeData(color: AppColors.lineSoft, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceHi,
      contentTextStyle: AppText.bodyStyle,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.cyan),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceHi,
      hintStyle: AppText.bodySmall,
      labelStyle: AppText.bodySmall,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.cyan),
      ),
    ),
  );
}

/// Colour helper: maps a status string from the API to a signal colour.
Color signalFor(String? value) {
  final v = (value ?? '').toUpperCase();
  if (v.contains('CRITICAL') ||
      v.contains('BREACH') ||
      v.contains('ACTIVE') ||
      v.contains('OVERDUE') ||
      v.contains('PENDING') ||
      v.contains('OPEN') ||
      v.contains('MISSED') ||
      v.contains('BLIND')) {
    return AppColors.red;
  }
  if (v.contains('WARN') ||
      v.contains('DUE') ||
      v.contains('MEDIUM') ||
      v.contains('IDLE') ||
      v.contains('HOVER') ||
      v.contains('DOCK') ||
      v.contains('SCHEDULED') ||
      v.contains('PARTIAL')) {
    return AppColors.amber;
  }
  if (v.contains('RUNNING') ||
      v.contains('PAID') ||
      v.contains('CLEARED') ||
      v.contains('RESOLVED') ||
      v.contains('ADMITTED') ||
      v.contains('OPTIMAL') ||
      v.contains('ONLINE') ||
      v.contains('NORMAL') ||
      v.contains('HEALTHY') ||
      v.contains('ACTIVE')) {
    return AppColors.emerald;
  }
  return AppColors.cyan;
}

/// Gradient + shadow presets used across the terminals.
class AppGrad {
  static const cyan = [Color(0xFF22D3EE), Color(0xFF2563EB)];
  static const mint = [Color(0xFF34D399), Color(0xFF059669)];
  static const sun = [Color(0xFFFBBF24), Color(0xFFF97316)];
  static const rose = [Color(0xFFFB7185), Color(0xFFDC2626)];
  static const violet = [Color(0xFFA78BFA), Color(0xFF6366F1)];
  static const slate = [Color(0xFF1E293B), Color(0xFF0B1220)];

  static LinearGradient of(List<Color> colors, {double opacity = 1}) => LinearGradient(
        colors: colors.map((c) => c.withValues(alpha: opacity)).toList(),
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  /// Subtle page backdrop: ink base with two accent blooms.
  static const page = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF05070D), Color(0xFF070C16), Color(0xFF04060B)],
    stops: [0, 0.55, 1],
  );
}

class AppShadow {
  static List<BoxShadow> glow(Color color, {double blur = 26, double opacity = 0.35}) => [
        BoxShadow(color: color.withValues(alpha: opacity), blurRadius: blur, spreadRadius: -2),
      ];

  static const lift = [
    BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12)),
  ];
}

class AppRadius {
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 28.0;
}
