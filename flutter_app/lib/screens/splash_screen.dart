import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Branded launch screen: mark, wordmark and the colony being opened.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onResolved});

  /// Receives true when a saved colony is still valid.
  final ValueChanged<bool> onResolved;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  String _status = 'Starting secure terminals';

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await ColonySession.restore();
    final saved = ColonySession.colony.value;
    if (saved != null) {
      setState(() => _status = 'Opening ${saved.name}');
      try {
        final profile = await Api.colonyProfile();
        final society = profile['society'];
        if (society is Map) {
          await ColonySession.save(ColonyInfo.fromSociety(asMap(society)), ColonySession.token);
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
                    child: const SmartMark(size: 92, radius: 26),
                  ),
                  const SizedBox(height: 26),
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
                  const SizedBox(height: 34),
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
                  const SizedBox(height: 18),
                  Text(
                    colony == null ? _status : '${_status} · ${colony.city}',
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
                    colony != null ? colony.code : 'One app · every society terminal',
                    style: AppText.monoStyle.copyWith(fontSize: 10.5, letterSpacing: 1.4, color: AppColors.muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    colony != null ? 'Unlocked colony' : 'Colony access code required',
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
