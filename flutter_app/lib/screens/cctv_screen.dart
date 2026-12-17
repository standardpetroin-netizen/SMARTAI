import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';
import '../widgets/live_feed.dart';
import '../widgets/tamper_replay.dart';

/// Colony CCTV wall: every camera the admin has mapped, live.
class CctvScreen extends StatefulWidget {
  const CctvScreen({super.key, this.canManage = false, this.embedded = false});

  final bool canManage;
  final bool embedded;

  @override
  State<CctvScreen> createState() => _CctvScreenState();
}

class _CctvScreenState extends State<CctvScreen> {
  late Future<List<dynamic>> _future;
  Timer? _poll;
  String _zone = 'All';

  @override
  void initState() {
    super.initState();
    _future = Api.cameras();
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _future = Api.cameras());
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _reload() => setState(() => _future = Api.cameras());

  Future<void> _addCamera() async {
    final result = await showAppSheet<Map<String, dynamic>>(
      context,
      title: 'Add camera',
      subtitle: 'Stream URL supports MP4 or HLS. RTSP cameras need an HLS gateway URL.',
      child: const _CameraForm(),
    );
    if (result == null) return;
    try {
      await Api.addCamera(result);
      _reload();
      if (mounted) toastOk(context, 'Camera added to the wall');
    } on ApiException catch (err) {
      if (mounted) toastErr(context, err.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colony = ColonySession.colony.value;
    final body = AsyncView<List<dynamic>>(
      future: _future,
      onRetry: _reload,
      builder: (context, cameras) {
        final zones = <String>{'All'};
        for (final cam in cameras) {
          final zone = '${asMap(cam)['zone'] ?? ''}'.trim();
          if (zone.isNotEmpty) zones.add(zone);
        }
        final visible = _zone == 'All'
            ? cameras
            : cameras.where((c) => '${asMap(c)['zone'] ?? ''}' == _zone).toList();
        final online = cameras.where((c) => '${asMap(c)['status'] ?? ''}'.toUpperCase() == 'ONLINE').length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The evidence film: a covered camera is not a blind spot, and everyone on this
            // terminal can watch what the drone saw.
            const TamperReplay(),
            const SizedBox(height: 16),
            Row(
              children: [
                Metric(label: 'CAMERAS', value: '${cameras.length}', sub: 'mapped in ${colony?.name ?? 'colony'}'),
                const SizedBox(width: 18),
                Metric(label: 'ONLINE', value: '$online', sub: 'streaming now', accent: AppColors.emerald),
                const Spacer(),
                IconButton(
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (zones.length > 1)
              SizedBox(
                height: 30,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final zone in zones)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => setState(() => _zone = zone),
                          child: Pill(
                            zone,
                            color: _zone == zone ? AppColors.cyan : AppColors.muted,
                            dense: true,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            if (cameras.isEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EmptyBlock(
                    icon: Icons.videocam_off_rounded,
                    message: widget.canManage
                        ? 'No cameras mapped yet. Add the first camera and the live wall starts working for every terminal in this colony.'
                        : 'No cameras mapped yet. Ask your colony admin to map the CCTV cameras for this colony.',
                  ),
                  if (widget.canManage) ...[
                    const SizedBox(height: 12),
                    AppButton(label: 'Add camera', icon: Icons.add_rounded, onPressed: _addCamera, dense: true),
                  ],
                ],
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth > 760;
                  final columns = wide ? 2 : 1;
                  final spacing = 12.0;
                  final tileWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final cam in visible)
                        SizedBox(
                          width: tileWidth,
                          child: _CameraCard(
                            camera: asMap(cam),
                            canManage: widget.canManage,
                            onOpen: () => _openFullscreen(asMap(cam)),
                            onDelete: widget.canManage
                                ? () async {
                                    try {
                                      await Api.deleteCamera('${asMap(cam)['id']}');
                                      _reload();
                                      if (mounted) toastOk(context, 'Camera removed');
                                    } on ApiException catch (err) {
                                      if (mounted) toastErr(context, err.message);
                                    }
                                  }
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
            if (widget.canManage) ...[
              const SizedBox(height: 16),
              AppButton(
                label: 'Add camera to this colony',
                icon: Icons.add_a_photo_rounded,
                gradient: AppGrad.violet,
                onPressed: _addCamera,
              ),
            ],
          ],
        );
      },
    );

    if (widget.embedded) return body;
    return TerminalScaffold(
      kicker: 'term.cctv.kicker'.tr,
      title: 'term.cctv.title'.tr,
      subtitle: 'Every mapped camera of ${colony?.name ?? 'this colony'} streaming in one wall.',
      child: body,
    );
  }

  void _openFullscreen(Map<String, dynamic> camera) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.86),
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Glass(
            padding: const EdgeInsets.all(12),
            accent: AppColors.violet,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('${camera['name'] ?? 'Camera'}', style: AppText.h3.copyWith(fontSize: 15)),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LiveFeed(
                  label: '${camera['name'] ?? 'Camera'}',
                  url: '${camera['stream_url'] ?? ''}',
                  zone: '${camera['location'] ?? ''}',
                  recording: '${camera['is_recording'] ?? 1}' == '1',
                  online: '${camera['status'] ?? 'ONLINE'}'.toUpperCase() == 'ONLINE',
                  overlayNote: '${camera['resolution'] ?? '1080p'}',
                  aspectRatio: 16 / 9,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Pill('ZONE ${camera['zone'] ?? '-'}', color: AppColors.cyan, dense: true),
                          Pill('${camera['resolution'] ?? '1080p'}', color: AppColors.muted, dense: true),
                          Pill('${camera['status'] ?? 'ONLINE'}', dense: true),
                          if ('${camera['ptz_enabled'] ?? 0}' == '1') Pill('PTZ', color: AppColors.violet, dense: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.camera, required this.canManage, required this.onOpen, this.onDelete});

  final Map<String, dynamic> camera;
  final bool canManage;
  final VoidCallback onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final online = '${camera['status'] ?? 'ONLINE'}'.toUpperCase() == 'ONLINE';
    return Glass(
      padding: const EdgeInsets.all(8),
      accent: online ? AppColors.violet : AppColors.red,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LiveFeed(
            label: '${camera['name'] ?? 'Camera'}',
            url: '${camera['stream_url'] ?? ''}',
            zone: '${camera['location'] ?? ''}',
            recording: '${camera['is_recording'] ?? 1}' == '1',
            online: online,
            overlayNote: '${camera['resolution'] ?? '1080p'}',
            onTap: onOpen,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${camera['name'] ?? 'Camera'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.text, fontWeight: FontWeight.w600),
                ),
              ),
              if (canManage && onDelete != null)
                GestureDetector(
                  onTap: onDelete,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.red),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${camera['zone'] ?? ''} · ${camera['location'] ?? ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.bodySmall.copyWith(fontSize: 10, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _CameraForm extends StatefulWidget {
  const _CameraForm();

  @override
  State<_CameraForm> createState() => _CameraFormState();
}

class _CameraFormState extends State<_CameraForm> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _zone = TextEditingController(text: 'Gate 01');
  final _url = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _zone.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(label: 'Camera name', controller: _name, hint: 'Basement Parking B2'),
        const SizedBox(height: 12),
        AppField(label: 'Location', controller: _location, hint: 'Ramp facing the EV bays'),
        const SizedBox(height: 12),
        AppField(label: 'Zone', controller: _zone, hint: 'Basement B2'),
        const SizedBox(height: 12),
        AppField(label: 'Stream URL', controller: _url, hint: 'https://…/live.m3u8 or .mp4'),
        const SizedBox(height: 18),
        AppButton(
          label: 'Save camera',
          icon: Icons.check_rounded,
          onPressed: () {
            if (_name.text.trim().isEmpty) {
              toastErr(context, 'Camera name required');
              return;
            }
            Navigator.of(context).pop({
              'name': _name.text.trim(),
              'location': _location.text.trim(),
              'zone': _zone.text.trim(),
              'stream_url': _url.text.trim(),
              'stream_type': _url.text.trim().contains('.m3u8') ? 'HLS' : 'MP4',
              'status': 'ONLINE',
              'is_recording': 1,
            });
          },
        ),
      ],
    );
  }
}

/// Compact horizontal live strip used inside the gate and drone terminals.
class CctvStrip extends StatefulWidget {
  const CctvStrip({super.key, this.limit = 3, this.zone, this.title = 'Live colony cameras'});

  final int limit;
  final String? zone;
  final String title;

  @override
  State<CctvStrip> createState() => _CctvStripState();
}

class _CctvStripState extends State<CctvStrip> {
  late Future<List<dynamic>> _future = Api.cameras();

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<dynamic>>(
      future: _future,
      onRetry: () => setState(() => _future = Api.cameras()),
      loading: const LoadingBlock(height: 120),
      builder: (context, cameras) {
        final filtered = widget.zone == null
            ? cameras
            : cameras.where((c) => '${asMap(c)['zone'] ?? ''}'.toLowerCase().contains(widget.zone!.toLowerCase())).toList();
        final list = (filtered.isEmpty ? cameras : filtered).take(widget.limit).toList();
        if (list.isEmpty) {
          return Glass(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                const Icon(Icons.videocam_off_rounded, size: 16, color: AppColors.faint),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No cameras mapped for this colony yet.',
                    style: AppText.bodySmall.copyWith(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const PulseDot(color: AppColors.red, size: 6),
                const SizedBox(width: 6),
                Text(widget.title.toUpperCase(), style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.of(context).pushNamed('/cctv'),
                  child: Text('Open wall', style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.cyan, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 132,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final cam = asMap(list[index]);
                  return SizedBox(
                    width: 214,
                    child: LiveFeed(
                      label: '${cam['name'] ?? 'Camera'}',
                      url: '${cam['stream_url'] ?? ''}',
                      zone: '${cam['zone'] ?? ''}',
                      recording: '${cam['is_recording'] ?? 1}' == '1',
                      online: '${cam['status'] ?? 'ONLINE'}'.toUpperCase() == 'ONLINE',
                      compact: true,
                      onTap: () => Navigator.of(context).pushNamed('/cctv'),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
