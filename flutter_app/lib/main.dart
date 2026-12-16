import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';

import 'screens/drone_command_screen.dart';
import 'screens/gate_terminal_screen.dart';
import 'screens/launcher_screen.dart';
import 'screens/resident_screen.dart';
import 'screens/site_admin_screen.dart';
import 'screens/society_admin_screen.dart';
import 'screens/water_ops_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartAiSocietyApp());
}

class SmartAiSocietyApp extends StatelessWidget {
  const SmartAiSocietyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'smartaisociety',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      scrollBehavior: const _AppScrollBehavior(),
      initialRoute: '/',
      routes: {
        '/': (_) => const LauncherScreen(),
        '/resident': (_) => const ResidentScreen(),
        '/gate': (_) => const GateTerminalScreen(),
        '/drone': (_) => const DroneCommandScreen(),
        '/water': (_) => const WaterOpsScreen(),
        '/committee': (_) => const SocietyAdminScreen(),
        '/master': (_) => const SiteAdminScreen(),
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
