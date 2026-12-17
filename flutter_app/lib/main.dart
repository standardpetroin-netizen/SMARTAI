import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/l10n.dart';
import 'services/session.dart';

import 'screens/cctv_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/colony_gate_screen.dart';
import 'screens/drone_command_screen.dart';
import 'screens/gate_terminal_screen.dart';
import 'screens/language_screen.dart';
import 'screens/launcher_screen.dart';
import 'screens/resident_screen.dart';
import 'screens/site_admin_screen.dart';
import 'screens/society_admin_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/water_ops_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The saved language decides the very first frame, so the splash is already
  // in the user's language.
  await L10n.load();
  runApp(const SmartAiSocietyApp());
}

class SmartAiSocietyApp extends StatefulWidget {
  const SmartAiSocietyApp({super.key});

  @override
  State<SmartAiSocietyApp> createState() => _SmartAiSocietyAppState();
}

class _SmartAiSocietyAppState extends State<SmartAiSocietyApp> {
  /// Deep links such as `/app/#/gate` are honoured after the colony unlocks.
  final _navigatorKey = GlobalKey<NavigatorState>();
  String? _deepLink;

  /// Set by the splash so the language picker knows where to go next.
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    final hash = Uri.base.fragment;
    if (hash.isNotEmpty) {
      final cleaned = hash.replaceAll('#', '').trim();
      final route = cleaned.startsWith('/') ? cleaned : '/$cleaned';
      const allowed = {'/resident', '/gate', '/drone', '/water', '/committee', '/master', '/cctv', '/devices', '/devices/add'};
      if (allowed.contains(route)) _deepLink = route;
    }
  }

  void _afterUnlock() {
    final route = _deepLink;
    if (route != null) {
      _deepLink = null;
      _navigatorKey.currentState?.pushReplacementNamed(route);
    } else {
      _navigatorKey.currentState?.pushReplacementNamed('/home');
    }
  }

  /// First launch shows the language picker between the splash and the colony
  /// gate; afterwards the saved language is used straight away.
  void _afterSplash(bool unlocked) {
    _unlocked = unlocked;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!L10n.hasChosen) {
        _navigatorKey.currentState?.pushReplacementNamed('/language');
        return;
      }
      _continueOnboarding();
    });
  }

  void _continueOnboarding() {
    if (_unlocked) {
      _afterUnlock();
    } else {
      _navigatorKey.currentState?.pushReplacementNamed('/colony');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: L10n.lang,
      builder: (context, _, __) => MaterialApp(
      title: 'smartaisociety',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      navigatorKey: _navigatorKey,
      scrollBehavior: const _AppScrollBehavior(),
      locale: L10n.locale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      initialRoute: '/',
      // OWNER 17 Dec: the role decides which screens exist for this device. A guard share
      // link opens the gate console, a resident link opens the resident portal, and an admin
      // link opens everything. Anything else falls back to the launcher, never to a screen.
      routes: {
        '/': (_) => SplashScreen(onResolved: _afterSplash),
        '/language': (_) => LanguagePickerScreen(onDone: _continueOnboarding),
        '/colony': (_) => ColonyGateScreen(onUnlocked: _afterUnlock),
        '/home': (_) => const LauncherScreen(),
        '/resident': (_) => _roleRoute('resident', const ResidentScreen()),
        '/gate': (_) => _roleRoute('gate', const GateTerminalScreen()),
        '/drone': (_) => _roleRoute('drone', const DroneCommandScreen()),
        '/water': (_) => _roleRoute('water', const WaterOpsScreen()),
        '/committee': (_) => _roleRoute('committee', const SocietyAdminScreen()),
        '/master': (_) => _roleRoute('master', const SiteAdminScreen()),
        '/cctv': (_) => _roleRoute('cctv', const CctvScreen()),
        '/devices': (_) => _roleRoute('devices', const DevicesScreen()),
        '/devices/add': (_) => _roleRoute('devices', const DevicesScreen(autoAdd: true)),
      },
      ),
    );
  }
}

/// A screen the signed-in role may not open is replaced by the launcher.
Widget _roleRoute(String moduleId, Widget screen) =>
    ColonySession.canOpen(moduleId) ? screen : const LauncherScreen();

/// Lets the app be dragged with a mouse on web as well as touch.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// Shared module metadata so the launcher and app bar stay in sync.
class SocietyModule {
  const SocietyModule({
    required this.id,
    required this.title,
    required this.kicker,
    required this.blurb,
    required this.icon,
    required this.accent,
  });

  final String id;
  final String title;
  final String kicker;
  final String blurb;
  final IconData icon;
  final Color accent;
}

