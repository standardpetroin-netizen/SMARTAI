import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The picker imports this file for the tables, so the cycle is deliberate.
import '../screens/language_screen.dart';
import 'dict.dart';

/// The app's language, chosen once after the splash and changeable from the
/// globe icon on any screen.
class L10n {
  L10n._();

  static const _prefKey = 'app_language';

  /// Chosen language code. Defaults to the app's original Hinglish voice.
  static final ValueNotifier<String> lang = ValueNotifier<String>('hinglish');

  static bool _chosen = false;

  /// False until the user has picked a language at least once.
  static bool get hasChosen => _chosen;

  static String get code => lang.value;

  static bool get isRtl => kLangMeta[lang.value]?[2] as bool? ?? false;

  static String get nativeName => '${kLangMeta[lang.value]?[0] ?? 'English'}';

  /// Hinglish is Hindi written in Latin script, so it renders as English text.
  static Locale get locale => Locale(lang.value == 'hinglish' ? 'en' : lang.value);

  static List<Locale> get supportedLocales => [
        for (final c in kLangOrder) Locale(c == 'hinglish' ? 'en' : c),
      ];

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved != null && kLangOrder.contains(saved)) {
        lang.value = saved;
        _chosen = true;
      }
    } catch (_) {
      // A cold prefs store just means the picker shows on this launch.
    }
  }

  static Future<void> choose(String langCode) async {
    if (!kLangOrder.contains(langCode)) return;
    lang.value = langCode;
    _chosen = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, langCode);
    } catch (_) {}
  }

  /// [key] in the chosen language, falling back to English, then to the key.
  static String t(String key, {Map<String, String>? vars}) =>
      _lookup(lang.value, key, vars);

  /// The same key in a specific language, for the picker's own previews.
  static String inLang(String langCode, String key) => _lookup(langCode, key, null);

  static String _lookup(String langCode, String key, Map<String, String>? vars) {
    final row = kDict[key];
    if (row == null) return key;
    var out = row[langCode] ?? row['en'] ?? key;
    if (vars != null) {
      vars.forEach((name, value) => out = out.replaceAll('{$name}', value));
    }
    return out;
  }

  /// Opens the picker over any screen so the language can change mid-session.
  static Future<void> openPicker(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const LanguagePickerScreen(standalone: true)),
    );
  }
}

/// Short form used across the screens: `'gate.title'.tr`.
extension L10nString on String {
  String get tr => L10n.t(this);
}
