import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/api_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Branded launch screen: the site mark, a drone lifting off over the colony,
/// and the colony being opened.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onResolved});

  /// Receives true when a saved colony is still valid.
  final ValueChanged<bool> onResolved;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  /// Drives the drone flight: take-off, patrol arc, scan beam and rotor spin.
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  )..repeat();

  String _status = 'splash.starting'.tr;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await ColonySession.restore();
    final saved = ColonySession.colony.value;
    if (saved != null) {
      setState(() => _status = L10n.t('splash.opening', vars: {'name': saved.name}));
      try {
        final profile = await Api.colonyProfile();
        final society = profile['society'];
        if (society is Map) {
          await ColonySession.save(
            ColonyInfo.fromSociety(asMap(society)),
            ColonySession.token,
            userRole: ColonySession.role,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
        widget.onResolved(true);
        return;
      } on ApiException catch (err) {
        // A revoked or rotated code must send the user back to the gate.
        if (err.status == 401 || err.status == 404) {
          await ColonySession.clear();
        }
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    widget.onResolved(false);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colony = ColonySession.colony.value;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppGrad.page),
        child: Stack(
          children: [
            Positioned(
              top: -140,
              right: -120,
              child: _Bloom(color: AppColors.cyan.withValues(alpha: 0.20), size: 340),
            ),
            Positioned(
              bottom: -160,
              left: -110,
              child: _Bloom(color: AppColors.blue.withValues(alpha: 0.16), size: 320),
            ),
            // The colony skyline the drone patrols over.
            Positioned(
              left: 0,
              right: 0,
              bottom: 120,
              height: 210,
              child: CustomPaint(painter: _SkylinePainter()),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _flight,
                  builder: (context, _) => CustomPaint(
                    painter: _DroneFlightPainter(progress: _flight.value),
                  ),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.cyan.withValues(alpha: 0.18 + _pulse.value * 0.22),
                            blurRadius: 44 + _pulse.value * 26,
                            spreadRadius: -6,
                          ),
                        ],
                      ),
                      child: child,
                    ),
                    child: colony != null && colony.logoUrl.isNotEmpty
                        ? ColonyLogo(emblem: colony.emblem, url: colony.logoUrl, size: 92)
                        : const SmartMark(size: 92, radius: 26),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'smartaisociety',
                    style: TextStyle(
                      fontFamily: AppText.display,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.1,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('SMART LIVING OS', style: AppText.kicker.copyWith(letterSpacing: 3.4)),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: 190,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: const LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: Color(0xFF16233A),
                        valueColor: AlwaysStoppedAnimation(AppColors.cyan),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    colony == null ? _status : '$_status · ${colony.city}',
                    style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 28,
              left: 0,
              right: 0,
              child: Column(
                children: [
                  Text(
                    colony != null ? colony.code : 'splash.one_app'.tr,
                    style: AppText.monoStyle.copyWith(fontSize: 10.5, letterSpacing: 1.4, color: AppColors.muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    colony != null
                        ? (ColonySession.isAdmin ? 'splash.admin_unlocked'.tr : 'splash.resident_view'.tr)
                        : 'splash.code_required'.tr,
                    style: AppText.bodySmall.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bloom extends StatelessWidget {
  const _Bloom({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

/// Simple colony skyline so the drone has something to patrol over.
class _SkylinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final base = size.height;
    final paint = Paint()..color = const Color(0xFF0B1220);
    final edge = Paint()
      ..color = AppColors.cyan.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    final towers = <Rect>[
      Rect.fromLTWH(size.width * 0.06, base - 74, 34, 74),
      Rect.fromLTWH(size.width * 0.16, base - 118, 42, 118),
      Rect.fromLTWH(size.width * 0.29, base - 62, 30, 62),
      Rect.fromLTWH(size.width * 0.40, base - 148, 46, 148),
      Rect.fromLTWH(size.width * 0.54, base - 92, 36, 92),
      Rect.fromLTWH(size.width * 0.65, base - 126, 44, 126),
      Rect.fromLTWH(size.width * 0.78, base - 70, 32, 70),
      Rect.fromLTWH(size.width * 0.87, base - 104, 38, 104),
    ];

    for (final tower in towers) {
      final rounded = RRect.fromRectAndRadius(tower, const Radius.circular(3));
      canvas.drawRRect(rounded, paint);
      canvas.drawRRect(rounded, edge);
    }

    // lit windows
    final window = Paint()..color = AppColors.cyan.withValues(alpha: 0.55);
    for (final tower in towers) {
      for (double y = tower.top + 10; y < tower.bottom - 8; y += 16) {
        for (double x = tower.left + 7; x < tower.right - 6; x += 13) {
          if (((x + y) ~/ 3) % 3 == 0) canvas.drawRect(Rect.fromLTWH(x, y, 4, 6), window);
        }
      }
    }

    final ground = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x0006B6D4), Color(0x3306B6D4)],
      ).createShader(Rect.fromLTWH(0, base - 26, size.width, 26));
    canvas.drawRect(Rect.fromLTWH(0, base - 26, size.width, 26), ground);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A quadcopter taking off, arcing over the colony and returning to its dock,
/// with a scanning beam under it and spinning rotors.
class _DroneFlightPainter extends CustomPainter {
  _DroneFlightPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    // Flight path: rise from the dock, sweep across, settle back.
    final t = progress;
    final width = size.width;
    final height = size.height;

    final lane = height * 0.30;
    final x = width * (0.18 + 0.64 * (0.5 - 0.5 * math.cos(t * 2 * math.pi)));
    final lift = 22 + 14 * math.sin(t * 2 * math.pi * 2);
    final y = lane + lift;
    final tilt = 0.22 * math.sin(t * 2 * math.pi);
    final scale = 0.85 + 0.15 * math.sin(t * 2 * math.pi);

    final center = Offset(x, y);

    // scanning beam cone to the ground
    final beamTop = center + const Offset(0, 16);
    final beamBottom = Offset(x + 26 * math.sin(t * 2 * math.pi), height * 0.86);
    final beam = Path()
      ..moveTo(beamTop.dx - 8, beamTop.dy)
      ..lineTo(beamTop.dx + 8, beamTop.dy)
      ..lineTo(beamBottom.dx + 58, beamBottom.dy)
      ..lineTo(beamBottom.dx - 58, beamBottom.dy)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.cyan.withValues(alpha: 0.30),
            AppColors.cyan.withValues(alpha: 0.02),
          ],
        ).createShader(Rect.fromPoints(beamTop, beamBottom)),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    canvas.scale(scale);

    final body = Paint()..color = const Color(0xFFE6EDF7);
    final accent = Paint()..color = AppColors.cyan;
    final dark = Paint()..color = const Color(0xFF0B1220);

    // arms
    final arm = Paint()
      ..color = const Color(0xFFB6C4D8)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-26, -6), const Offset(26, -6), arm);
    canvas.drawLine(const Offset(-26, 6), const Offset(26, 6), arm);

    // rotor discs with motion blur
    final spin = math.sin(t * 2 * math.pi * 12) * 2;
    for (final dx in [-26.0, 26.0]) {
      for (final dy in [-6.0, 6.0]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(dx + spin, dy), width: 26, height: 6),
          Paint()..color = AppColors.cyan.withValues(alpha: 0.22),
        );
        canvas.drawCircle(Offset(dx, dy), 2.4, accent);
      }
    }

    // fuselage
    final hull = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 30, height: 13),
      const Radius.circular(6),
    );
    canvas.drawRRect(hull, body);
    canvas.drawCircle(const Offset(-8, 0), 3.4, dark);
    canvas.drawCircle(const Offset(-8, 0), 1.6, accent);

    // gimbal camera with FLIR lens
    canvas.drawCircle(const Offset(4, 7), 4.2, dark);
    canvas.drawCircle(const Offset(4, 7), 2.0, Paint()..color = AppColors.emerald);

    // navigation lights
    final blink = (math.sin(t * 2 * math.pi * 6) + 1) / 2;
    canvas.drawCircle(
      const Offset(16, -1),
      2.2,
      Paint()..color = AppColors.red.withValues(alpha: 0.35 + 0.65 * blink),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DroneFlightPainter oldDelegate) => oldDelegate.progress != progress;
}
