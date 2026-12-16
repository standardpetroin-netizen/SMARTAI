import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import 'screens/cctv_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/colony_gate_screen.dart';
import 'screens/drone_command_screen.dart';
import 'screens/gate_terminal_screen.dart';
import 'screens/launcher_screen.dart';
import 'screens/resident_screen.dart';
import 'screens/site_admin_screen.dart';
import 'screens/society_admin_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/water_ops_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'smartaisociety',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      navigatorKey: _navigatorKey,
      scrollBehavior: const _AppScrollBehavior(),
      initialRoute: '/',
      routes: {
        '/': (_) => SplashScreen(
              onResolved: (unlocked) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (unlocked) {
                    _afterUnlock();
                  } else {
                    _navigatorKey.currentState?.pushReplacementNamed('/colony');
                  }
                });
              },
            ),
        '/colony': (_) => ColonyGateScreen(onUnlocked: _afterUnlock),
        '/home': (_) => const LauncherScreen(),
        '/resident': (_) => const ResidentScreen(),
        '/gate': (_) => const GateTerminalScreen(),
        '/drone': (_) => const DroneCommandScreen(),
        '/water': (_) => const WaterOpsScreen(),
        '/committee': (_) => const SocietyAdminScreen(),
        '/master': (_) => const SiteAdminScreen(),
        '/cctv': (_) => const CctvScreen(),
        '/devices': (_) => const DevicesScreen(),
        '/devices/add': (_) => const DevicesScreen(autoAdd: true),
      },
    );
  }
}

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

