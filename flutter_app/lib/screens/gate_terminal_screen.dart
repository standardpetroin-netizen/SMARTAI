import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

class GateTerminalScreen extends StatefulWidget {
  const GateTerminalScreen({super.key});

  @override
  State<GateTerminalScreen> createState() => _GateTerminalScreenState();
}

class _GateTerminalScreenState extends State<GateTerminalScreen> {
  late Future<List<dynamic>> _data;
  final _otp = TextEditingController();
  bool _verifying = false;
  String? _scanning;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _load() async {
    final results = await Future.wait([
      Api.guardProfile(),
      Api.checkpoints(),
      Api.alerts(),
      Api.visitorInvites(),
    ]);
    return results;
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _scan(String id) async {
    setState(() => _scanning = id);
    try {
      await Api.scanCheckpoint(id);
      if (!mounted) return;
      toast(context, 'Checkpoint $id cleared with geofence validation');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Scan failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _scanning = null);
    }
  }

  Future<void> _verify() async {
    final code = _otp.text.trim();
    if (code.length < 4) {
      toast(context, 'Enter the 4 digit visitor OTP', error: true);
      return;
    }
    setState(() => _verifying = true);
    try {
      final result = await Api.verifyOtp(code);
      if (!mounted) return;
      if (result.isEmpty || result['error'] != null) {
        toast(context, 'No pending pass matches $code', error: true);
      } else {
        toast(context, 'Barrier cleared for ${text(result['visitor_name'], 'visitor')}');
        _otp.clear();
        _reload();
      }
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Verification failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _panic() async {
    try {
      await Api.raiseAlert(
        type: 'FORCED_ENTRY',
        location: 'Gate 01 - Main Entrance Barrier',
        description: 'Panic button pressed at Gate 01 terminal',
        severity: 'CRITICAL',
      );
      if (!mounted) return;
      toast(context, 'Panic alert broadcast to committee and control room');
      _reload();
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Could not raise alert: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      kicker: 'Gate 01 · Guard terminal',
      title: 'Perimeter &\naccess control.',
      subtitle: 'Geofenced NFC rounds, courier OTP clearance and live incident escalation.',
      onBack: () => Navigator.of(context).pop(),
      accent: AppColors.amber,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _reload,
          icon: const Icon(Icons.refresh_rounded, size: 19, color: AppColors.muted),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
        children: [
          AsyncView<List<dynamic>>(
            future: _data,
            onRetry: _reload,
            builder: (data) {
              final profile = data[0] as Map<String, dynamic>;
              final checkpoints = data[1] as List<Map<String, dynamic>>;
              final alerts = data[2] as List<Map<String, dynamic>>;
              final invites = data[3] as List<Map<String, dynamic>>;

              final cleared = checkpoints.where((c) => text(c['status']).toLowerCase() == 'cleared').length;
              final activeAlerts = alerts.where((a) => text(a['status']).toUpperCase() == 'ACTIVE').toList();
              final pendingPasses = invites.where((i) => text(i['status']).toLowerCase().contains('pending')).toList();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DutyCard(profile: profile, cleared: cleared, total: checkpoints.length),
                  const SizedBox(height: 16),
                  Text('COURIER / VISITOR OTP CLEARANCE', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  Panel(
                    accent: AppColors.amber,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _otp,
                                keyboardType: TextInputType.number,
                                maxLength: 4,
                                style: AppText.metric.copyWith(fontSize: 22, letterSpacing: 8),
                                decoration: const InputDecoration(
                                  counterText: '',
                                  hintText: '••••',
                                  labelText: 'Visitor OTP',
                                ),
                                onSubmitted: (_) => _verify(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            AppButton(
                              label: 'Verify',
                              icon: Icons.door_sliding_rounded,
                              busy: _verifying,
                              colors: AppColors.mintGrad,
                              onPressed: _verify,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${pendingPasses.length} pre-approved passes waiting at the gate',
                          style: AppText.bodySmall.copyWith(fontSize: 11),
                        ),
                        for (final pass in pendingPasses.take(3)) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.qr_code_rounded, size: 13, color: AppColors.cyan),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${text(pass['visitor_name'])} · ${text(pass['visitor_type'])} · ${text(pass['unit'])}',
                                  style: AppText.bodySmall.copyWith(fontSize: 11),
                                ),
                              ),
                              Text(text(pass['otp_code'], '----'), style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.cyan)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Round progress',
                          value: '$cleared/${checkpoints.length}',
                          accent: cleared == checkpoints.length ? AppColors.emerald : AppColors.amber,
                          icon: Icons.route_rounded,
                          caption: 'Night patrol 00:00 - 06:00',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Active alerts',
                          value: '${activeAlerts.length}',
                          accent: activeAlerts.isEmpty ? AppColors.emerald : AppColors.red,
                          icon: Icons.warning_amber_rounded,
                          caption: 'Escalated to committee',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('NFC CHECKPOINT ROUNDS', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  for (final cp in checkpoints) ...[
                    _CheckpointRow(
                      checkpoint: cp,
                      busy: _scanning == text(cp['id']),
                      onScan: () => _scan(text(cp['id'])),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Text('INCIDENT LOG', style: AppText.kicker.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  if (alerts.isEmpty) const EmptyNote('No incidents reported on this shift.'),
                  for (final alert in alerts.take(8)) ...[
                    Panel(
                      accent: text(alert['status']).toUpperCase() == 'ACTIVE' ? AppColors.red : null,
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  text(alert['alert_type']).replaceAll('_', ' '),
                                  style: AppText.h3.copyWith(fontSize: 13),
                                ),
                              ),
                              Pill(text(alert['status'], 'ACTIVE'), color: signalFor(text(alert['status']))),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${text(alert['location'])} · ${text(alert['guard_name'])} · ${text(alert['created_at'])}',
                            style: AppText.bodySmall.copyWith(fontSize: 11),
                          ),
                          if (text(alert['status']).toUpperCase() == 'ACTIVE') ...[
                            const SizedBox(height: 10),
                            AppButton(
                              label: 'Mark resolved',
                              icon: Icons.check_rounded,
                              dense: true,
                              ghost: true,
                              onPressed: () async {
                                try {
                                  await Api.resolveAlert(text(alert['id']));
                                  if (!mounted) return;
                                  toast(context, 'Incident marked resolved');
                                  _reload();
                                } catch (e) {
                                  if (!mounted) return;
                                  toast(context, 'Could not resolve: $e', error: true);
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 12),
                  AppButton(
                    label: 'SOS · Raise perimeter alert',
                    icon: Icons.campaign_rounded,
                    colors: AppColors.dangerGrad,
                    expand: true,
                    onPressed: _panic,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DutyCard extends StatelessWidget {
  const _DutyCard({required this.profile, required this.cleared, required this.total});
  final Map<String, dynamic> profile;
  final int cleared;
  final int total;

  @override
  Widget build(BuildContext context) {
    final name = text(profile['name'] ?? profile['guard_name'], 'Guard Ram Singh');
    final badge = text(profile['badge_number'], 'SEC-0891');
    final gate = text(profile['gate_id'], 'Gate 01');
    final status = text(profile['duty_status'] ?? profile['status'], 'On Duty');

    return Panel(
      accent: AppColors.amber,
      glow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: AppColors.amberGrad),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.badge_rounded, color: AppColors.ink, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppText.h3.copyWith(fontSize: 15)),
                    Text('$badge · $gate', style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted)),
                  ],
                ),
              ),
              Row(
                children: [
                  const LiveDot(color: AppColors.emerald),
                  const SizedBox(width: 6),
                  Text(status.toUpperCase(), style: AppText.kicker.copyWith(color: AppColors.emerald, fontSize: 9)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Meter(value: total == 0 ? 0 : cleared / total, colors: AppColors.mintGrad),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('SHIFT ROUND COMPLETION', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint)),
              const Spacer(),
              Text('${(total == 0 ? 0 : (cleared / total) * 100).round()}%', style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.emerald)),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckpointRow extends StatelessWidget {
  const _CheckpointRow({required this.checkpoint, required this.busy, required this.onScan});
  final Map<String, dynamic> checkpoint;
  final bool busy;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final cleared = text(checkpoint['status']).toLowerCase() == 'cleared';
    final accent = cleared ? AppColors.emerald : AppColors.amber;

    return Panel(
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
            ),
            child: Icon(cleared ? Icons.check_rounded : Icons.nfc_rounded, size: 17, color: accent),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${text(checkpoint['id'])} · ${text(checkpoint['name'])}', style: AppText.h3.copyWith(fontSize: 12.5)),
                const SizedBox(height: 3),
                Text(
                  cleared
                      ? 'Cleared ${text(checkpoint['last_scanned_time'])} by ${text(checkpoint['scanned_by'])}'
                      : '${text(checkpoint['location'])} · ${text(checkpoint['radius_meters'], '25')}m geofence',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            label: cleared ? 'Re-scan' : 'Scan',
            dense: true,
            ghost: cleared,
            busy: busy,
            colors: cleared ? AppColors.mintGrad : AppColors.amberGrad,
            onPressed: onScan,
          ),
        ],
      ),
    );
  }
}
