import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A colony the app has been unlocked into.
class ColonyInfo {
  const ColonyInfo({
    required this.id,
    required this.name,
    required this.code,
    this.city = '',
    this.emblem = 'SC',
    this.tagline = '',
    this.isDemo = false,
    this.adminName = '',
    this.adminRole = '',
    this.registrationNumber = '',
    this.logoUrl = '',
  });

  final String id;
  final String name;
  final String code;
  final String city;
  final String emblem;
  final String tagline;
  final bool isDemo;
  final String adminName;
  final String adminRole;
  final String registrationNumber;

  /// The logo the colony admin uploaded for this society (inline image or URL).
  final String logoUrl;

  factory ColonyInfo.fromSociety(Map<String, dynamic> society) {
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = society[k];
        if (v != null && '$v'.isNotEmpty) return '$v';
      }
      return '';
    }

    return ColonyInfo(
      id: pick(['id']),
      name: pick(['name']),
      code: pick(['colony_code', 'subdomain']),
      city: pick(['city']),
      emblem: pick(['logo_emblem']).isEmpty ? 'SC' : pick(['logo_emblem']),
      tagline: pick(['tagline']),
      isDemo: '${society['is_demo'] ?? 0}' == '1',
      adminName: pick(['admin_name']),
      adminRole: pick(['admin_role']),
      registrationNumber: pick(['registration_number']),
      logoUrl: pick(['logo_url']),
    );
  }
}

/// Persists the unlocked colony so the app reopens straight into it.
class ColonySession {
  static const _kId = 'colony_id';
  static const _kName = 'colony_name';
  static const _kCode = 'colony_code';
  static const _kCity = 'colony_city';
  static const _kEmblem = 'colony_emblem';
  static const _kTagline = 'colony_tagline';
  static const _kDemo = 'colony_demo';
  static const _kAdmin = 'colony_admin';
  static const _kRole = 'colony_role';
  static const _kReg = 'colony_reg';
  static const _kLogo = 'colony_logo';
  static const _kToken = 'colony_token';
  static const _kUserRole = 'colony_user_role';
  static const _kUnit = 'colony_unit';
  static const _kPerson = 'colony_person';
  static const _kLoginId = 'colony_login_id';

  static final ValueNotifier<ColonyInfo?> colony = ValueNotifier<ColonyInfo?>(null);
  static String token = '';

  /// OWNER 17 Dec: three roles, three sets of features.
  /// 'admin'  - the society admin: everything, including hardware and the treasury.
  /// 'guard'  - the gate console: visitors, deliveries, checkpoints, alarms, cameras.
  /// 'resident' - their own flat: dues, visitors, tickets, notices, amenities.
  static String role = 'admin';

  /// The flat a resident is bound to ('' until they link it).
  static String unit = '';

  /// The name on the ID the society issued, and the ID itself ('' for an admin code login).
  static String personName = '';
  static String loginId = '';

  static bool get isAdmin => role == 'admin';
  static bool get isGuard => role == 'guard';
  static bool get isResident => role == 'resident';
  static bool get isViewer => !isAdmin;

  /// The only screens this device may open. A deep link to anything else is refused.
  static const Map<String, List<String>> _allowed = {
    'admin': ['resident', 'gate', 'drone', 'water', 'cctv', 'devices', 'committee', 'master'],
    'guard': ['gate', 'cctv'],
    'resident': ['resident', 'cctv'],
  };

  static bool canOpen(String moduleId) => (_allowed[role] ?? const ['resident']).contains(moduleId);

  static List<String> get modules => _allowed[role] ?? const ['resident'];

  static Future<void> bindUnit(String flat, String freshToken) async {
    unit = flat;
    if (freshToken.isNotEmpty) token = freshToken;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUnit, unit);
    if (freshToken.isNotEmpty) await prefs.setString(_kToken, freshToken);
  }

  static bool get isUnlocked => colony.value != null && token.isNotEmpty;

  static Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_kId);
    if (id == null || id.isEmpty) return;
    token = prefs.getString(_kToken) ?? '';
    role = prefs.getString(_kUserRole) ?? 'admin';
    unit = prefs.getString(_kUnit) ?? '';
    personName = prefs.getString(_kPerson) ?? '';
    loginId = prefs.getString(_kLoginId) ?? '';
    colony.value = ColonyInfo(
      id: id,
      name: prefs.getString(_kName) ?? id,
      code: prefs.getString(_kCode) ?? '',
      city: prefs.getString(_kCity) ?? '',
      emblem: prefs.getString(_kEmblem) ?? 'SC',
      tagline: prefs.getString(_kTagline) ?? '',
      isDemo: prefs.getBool(_kDemo) ?? false,
      adminName: prefs.getString(_kAdmin) ?? '',
      adminRole: prefs.getString(_kRole) ?? '',
      registrationNumber: prefs.getString(_kReg) ?? '',
      logoUrl: prefs.getString(_kLogo) ?? '',
    );
  }

  static Future<void> save(
    ColonyInfo info,
    String sessionToken, {
    String userRole = 'admin',
    String flat = '',
    String name = '',
    String id = '',
  }) async {
    token = sessionToken;
    role = userRole;
    unit = flat;
    personName = name;
    loginId = id;
    colony.value = info;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kId, info.id);
    await prefs.setString(_kName, info.name);
    await prefs.setString(_kCode, info.code);
    await prefs.setString(_kCity, info.city);
    await prefs.setString(_kEmblem, info.emblem);
    await prefs.setString(_kTagline, info.tagline);
    await prefs.setBool(_kDemo, info.isDemo);
    await prefs.setString(_kAdmin, info.adminName);
    await prefs.setString(_kRole, info.adminRole);
    await prefs.setString(_kReg, info.registrationNumber);
    await prefs.setString(_kLogo, info.logoUrl);
    await prefs.setString(_kToken, sessionToken);
    await prefs.setString(_kUserRole, userRole);
    await prefs.setString(_kUnit, flat);
    await prefs.setString(_kPerson, name);
    await prefs.setString(_kLoginId, id);
  }

  /// Updates the branding of the unlocked colony without a re-login.
  static Future<void> applyBranding({String? logoUrl, String? emblem, String? tagline}) async {
    final current = colony.value;
    if (current == null) return;
    final next = ColonyInfo(
      id: current.id,
      name: current.name,
      code: current.code,
      city: current.city,
      emblem: emblem == null || emblem.isEmpty ? current.emblem : emblem,
      tagline: tagline ?? current.tagline,
      isDemo: current.isDemo,
      adminName: current.adminName,
      adminRole: current.adminRole,
      registrationNumber: current.registrationNumber,
      logoUrl: logoUrl ?? current.logoUrl,
    );
    colony.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEmblem, next.emblem);
    await prefs.setString(_kTagline, next.tagline);
    await prefs.setString(_kLogo, next.logoUrl);
  }

  static Future<void> clear() async {
    token = '';
    colony.value = null;
    final prefs = await SharedPreferences.getInstance();
    role = 'admin';
    unit = '';
    personName = '';
    loginId = '';
    for (final key in [_kId, _kName, _kCode, _kCity, _kEmblem, _kTagline, _kAdmin, _kRole, _kReg, _kLogo, _kToken, _kUserRole]) {
      await prefs.remove(key);
    }
    await prefs.remove(_kDemo);
  }
}
