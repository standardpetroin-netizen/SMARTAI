import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../theme.dart';
import 'kit.dart';

/// One CCTV / drone camera tile.
///
/// Plays the camera stream when the colony admin has configured one and falls
/// back to a synthetic sensor feed (timestamp, scanline, motion boxes) when the
/// stream is missing or cannot be reached, so the wall never goes blank.
class LiveFeed extends StatefulWidget {
  const LiveFeed({
    super.key,
    required this.label,
    this.url,
    this.zone,
    this.recording = true,
    this.online = true,
    this.aspectRatio = 16 / 9,
    this.compact = false,
    this.onTap,
    this.overlayNote,
  });

  final String label;
  final String? url;
  final String? zone;
  final bool recording;
  final bool online;
  final double aspectRatio;
  final bool compact;
  final VoidCallback? onTap;
  final String? overlayNote;

  @override
  State<LiveFeed> createState() => _LiveFeedState();
}

class _LiveFeedState extends State<LiveFeed> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _ready = false;
  Timer? _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _start();
  }

  Future<void> _start() async {
    final url = widget.url;
    if (url == null || url.isEmpty || !widget.online) {
      setState(() => _failed = true);
      return;
    }
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(url),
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
      setState(() {
        _controller = controller;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  String get _stamp {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${_now.year}-${two(_now.month)}-${two(_now.day)}  ${two(_now.hour)}:${two(_now.minute)}:${two(_now.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.compact ? 14.0 : 18.0;
    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_ready && _controller != null)
                FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: _controller!.value.size.width,
                    height: _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
                )
              else
                _SyntheticFeed(seed: widget.label.hashCode, online: widget.online),
              // scrims
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.center,
                    colors: [Color(0xCC04070D), Color(0x0004070D)],
                    stops: [0, 1],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.center,
                    colors: [Color(0xD904070D), Color(0x0004070D)],
                    stops: [0, 1],
                  ),
                ),
              ),
              // header
              Positioned(
                top: widget.compact ? 8 : 10,
                left: widget.compact ? 8 : 11,
                right: widget.compact ? 8 : 11,
                child: Row(
                  children: [
                    if (widget.recording && widget.online) ...[
                      PulseDot(color: AppColors.red, size: 6),
                      const SizedBox(width: 5),
                      Text(
                        'REC',
                        style: AppText.monoStyle.copyWith(
                          fontSize: 9,
                          letterSpacing: 1.2,
                          color: AppColors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySmall.copyWith(
                          fontSize: widget.compact ? 10 : 11.5,
                          color: AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!widget.online)
                      Pill('OFFLINE', color: AppColors.red, dense: true)
                    else if (_failed && (widget.url ?? '').isEmpty)
                      Pill('SIM', color: AppColors.amber, dense: true),
                  ],
                ),
              ),
              // footer
              Positioned(
                bottom: widget.compact ? 8 : 10,
                left: widget.compact ? 8 : 11,
                right: widget.compact ? 8 : 11,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _stamp,
                            style: AppText.monoStyle.copyWith(
                              fontSize: widget.compact ? 8.5 : 9.5,
                              color: AppColors.cyan,
                              letterSpacing: 0.6,
                            ),
                          ),
                          if (!widget.compact && (widget.zone ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                widget.zone!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.bodySmall.copyWith(fontSize: 9.5, color: AppColors.muted),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if ((widget.overlayNote ?? '').isNotEmpty)
                      Pill(widget.overlayNote!, color: AppColors.cyan, dense: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Procedural camera feed used when no stream is configured.
class _SyntheticFeed extends StatefulWidget {
  const _SyntheticFeed({required this.seed, required this.online});
  final int seed;
  final bool online;

  @override
  State<_SyntheticFeed> createState() => _SyntheticFeedState();
}

class _SyntheticFeedState extends State<_SyntheticFeed> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => CustomPaint(
        painter: _FeedPainter(progress: _c.value, seed: widget.seed, online: widget.online),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _FeedPainter extends CustomPainter {
  _FeedPainter({required this.progress, required this.seed, required this.online});

  final double progress;
  final int seed;
  final bool online;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A1526), Color(0xFF060B14), Color(0xFF0B1A2A)],
        ).createShader(rect),
    );

    final rnd = math.Random(seed);
    // static perspective grid
    final grid = Paint()
      ..color = const Color(0xFF1C3A52).withValues(alpha: 0.55)
      ..strokeWidth = 0.8;
    for (var i = 0; i <= 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, size.height * 0.42), Offset(x * 1.25 - size.width * 0.12, size.height), grid);
    }
    for (var i = 1; i <= 5; i++) {
      final y = size.height * (0.42 + 0.58 * math.pow(i / 5, 1.7));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // horizon structures
    final block = Paint()..color = const Color(0xFF122A3D).withValues(alpha: 0.9);
    for (var i = 0; i < 5; i++) {
      final w = size.width * (0.08 + rnd.nextDouble() * 0.1);
      final h = size.height * (0.08 + rnd.nextDouble() * 0.2);
      canvas.drawRect(Rect.fromLTWH(size.width * i / 5, size.height * 0.42 - h, w, h), block);
    }

    // moving subject with motion box
    final cx = size.width * (0.18 + 0.64 * ((progress + 0.15) % 1));
    final cy = size.height * (0.62 + 0.08 * math.sin(progress * math.pi * 4));
    final body = Paint()..color = const Color(0xFF2C5F7A).withValues(alpha: 0.85);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: size.width * 0.055, height: size.height * 0.17), body);

    if (online) {
      final box = Paint()
        ..color = AppColors.cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      final r = Rect.fromCenter(center: Offset(cx, cy), width: size.width * 0.12, height: size.height * 0.26);
      canvas.drawRect(r, box);
      final corner = Paint()
        ..color = AppColors.cyan
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      final l = size.width * 0.018;
      for (final p in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        final dx = p == r.topLeft || p == r.bottomLeft ? l : -l;
        canvas.drawLine(p, p.translate(dx, 0), corner);
        final dy = p == r.topLeft || p == r.topRight ? l : -l;
        canvas.drawLine(p, p.translate(0, dy), corner);
      }
    }

    // scanline
    final scanY = size.height * progress;
    canvas.drawRect(
      Rect.fromLTWH(0, scanY, size.width, 1.6),
      Paint()..color = AppColors.cyan.withValues(alpha: 0.28),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, scanY - 22, size.width, 22),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.cyan.withValues(alpha: 0), AppColors.cyan.withValues(alpha: 0.10)],
        ).createShader(Rect.fromLTWH(0, scanY - 22, size.width, 22)),
    );

    // noise
    final noise = Paint()..color = Colors.white.withValues(alpha: 0.02);
    for (var i = 0; i < 60; i++) {
      canvas.drawRect(
        Rect.fromLTWH(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height, 1.2, 1.2),
        noise,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FeedPainter old) =>
      old.progress != progress || old.online != online;
}
