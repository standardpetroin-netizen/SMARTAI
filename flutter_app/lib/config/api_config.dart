import 'package:flutter/foundation.dart';

/// Backend endpoints for the smartaisociety app.
///
/// On the web build the app is served from the same origin as the Express
/// API (`https://smartaisociety.com/app`), so requests use a relative base.
/// Native builds talk to the live Hostinger deployment directly.
class ApiConfig {
  static const String productionHost = 'https://smartaisociety.com';

  /// Override at build time:
  /// flutter build web --dart-define=API_BASE=https://smartaisociety.com
  static const String _override = String.fromEnvironment('API_BASE');

  static String get base {
    if (_override.isNotEmpty) return _override;
    if (kIsWeb) return '';
    return productionHost;
  }

  static String path(String p) => '$base$p';

  static Map<String, String> get headers => const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
}
