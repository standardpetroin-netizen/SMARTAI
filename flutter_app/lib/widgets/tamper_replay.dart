import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../config/api_config.dart';
import '../theme.dart';
import 'kit.dart';

/// Drone response replay: the CCTV-tamper film from smartaisociety.com, played inside the app.
///
/// The colony admin, the guard on duty and every resident see the same evidence clip: a masked
/// man runs along the compound wall, a cloth goes over the camera lens, the feed dies, our drone
/// arrives with its spotlight, locks on the runner and the siren reaches the guard cabin. The
/// rotor sound is part of the film, so it stays in sync; it starts muted because a phone should
/// not shout in someone's pocket, and the SOUND chip turns it on.
class TamperReplay extends StatefulWidget {
  const TamperReplay({super.key, this.compact = false});

  final bool compact;

  @override
  State<TamperReplay> createState() => _TamperReplayState();
}

class _TamperReplayState extends State<TamperReplay> {
  static const String filmPath = '/tamper-film.mp4';

  VideoPlayerController? _controller;
  bool _failed = false;
  bool _sound = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(ApiConfig.path(filmPath)),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggleSound() async {
    final controller = _controller;
    if (controller == null) return;
    final next = !_sound;
    await controller.setVolume(next ? 1 : 0);
    if (!mounted) return;
    setState(() => _sound = next);
    if (next && !controller.value.isPlaying) {
      unawaited(controller.play());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Glass(
      accent: AppColors.red,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.videocam_rounded, size: 15, color: AppColors.red),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Drone response replay', style: AppText.h3.copyWith(fontSize: 14)),
                    const SizedBox(height: 1),
                    Text(
                      'Camera covered at 02:14 · drone airborne in 4 s · subject tracked · alarm raised',
                      style: AppText.bodySmall.copyWith(fontSize: 10.5),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: _toggleSound,
                child: Pill(
                  _sound ? 'SOUND ON' : 'SOUND OFF',
                  color: _sound ? AppColors.cyan : AppColors.muted,
                  icon: _sound ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  dense: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: const Color(0xFF070B12)),
                  if (controller != null && controller.value.isInitialized)
                    FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(
                        width: controller.value.size.width,
                        height: controller.value.size.height,
                        child: VideoPlayer(controller),
                      ),
                    )
                  else if (_failed)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          'Replay needs an internet connection. The clip is also on smartaisociety.com.',
                          textAlign: TextAlign.center,
                          style: AppText.bodySmall.copyWith(fontSize: 11),
                        ),
                      ),
                    )
                  else
                    const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.cyan),
                      ),
                    ),
                  // HUD, matching the website scene
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.videocam_off_rounded, size: 11, color: AppColors.red),
                          const SizedBox(width: 5),
                          Text(
                            'CAM-04 · TAMPERED',
                            style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.red, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.flight_rounded, size: 11, color: AppColors.cyan),
                          const SizedBox(width: 5),
                          Text(
                            'SENTINEL-01',
                            style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.cyan, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.red.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.warning_amber_rounded, size: 12, color: Colors.white),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'ALARM RAISED · SUBJECT TRACKED · GUARD ALERTED',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodySmall.copyWith(
                                fontSize: 9,
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!widget.compact) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: const [
                Pill('1 CCTV covered', color: AppColors.red, dense: true),
                Pill('2 Drone launched', color: AppColors.cyan, dense: true),
                Pill('3 Subject tracked', color: AppColors.emerald, dense: true),
                Pill('4 Alarm raised', color: AppColors.amber, dense: true),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
