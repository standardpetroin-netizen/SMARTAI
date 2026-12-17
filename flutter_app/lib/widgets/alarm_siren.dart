import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// The siren that proves a human saw the alarm.
///
/// OWNER 17 Dec 2026, after the gap list: "thik hai ye sb features add kro". A colony alarm used
/// to sit in a list; if nobody opened the app, nothing happened. This bar polls the alarm board,
/// rings red for the loudest unacknowledged alarm, counts the seconds down and lets the resident
/// or the guard acknowledge it. Silence past the deadline escalates on the server to the committee
/// and then to the whole colony, so the countdown is real, not decoration.
class AlarmSirenBar extends StatefulWidget {
  const AlarmSirenBar({super.key, this.by = ''});

  /// Who is acknowledging: the flat number for a resident, the badge for a guard.
  final String by;

  @override
  State<AlarmSirenBar> createState() => _AlarmSirenBarState();
}

class _AlarmSirenBarState extends State<AlarmSirenBar> {
  Timer? _timer;
  Map<String, dynamic>? _alarm;
  bool _acking = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final out = asMap(await Api.alarmSiren());
      final alarm = out['alarm'];
      if (!mounted) return;
      setState(() => _alarm = alarm is Map ? Map<String, dynamic>.from(alarm as Map) : null);
    } on ApiException {
      // a quiet network is not an alarm state; keep the last known banner
    }
  }

  Future<void> _ack() async {
    final id = '${_alarm?['id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() => _acking = true);
    try {
      await Api.alarmAck(id, widget.by);
      if (!mounted) return;
      toastOk(context, 'Acknowledged. The committee knows you have seen it.');
      setState(() => _alarm = null);
    } on ApiException catch (err) {
      if (mounted) toastErr(context, err.message);
    } finally {
      if (mounted) setState(() => _acking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final alarm = _alarm;
    if (alarm == null) return const SizedBox.shrink();
    final left = alarm['seconds_left'] is num ? (alarm['seconds_left'] as num).toInt() : 0;
    final escalated = (alarm['escalations'] is num ? (alarm['escalations'] as num).toInt() : 0) > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [AppColors.red.withValues(alpha: 0.22), AppColors.amber.withValues(alpha: 0.12)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.red.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _PulseRing(),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ALARM · ${alarm['alert_type'] ?? 'SECURITY'}',
                  style: AppText.h3.copyWith(fontSize: 12.5, color: AppColors.red, letterSpacing: 0.6),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Pill(escalated ? 'ESCALATED' : '${left}s TO ACK', color: escalated ? AppColors.red : AppColors.amber, dense: true),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${alarm['location'] ?? ''} · ${alarm['description'] ?? ''}',
            style: AppText.bodySmall.copyWith(fontSize: 11),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  escalated
                      ? 'Nobody answered in time, so the committee and guard cabin were alerted.'
                      : 'Acknowledge so the escalation stops here.',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.text.withValues(alpha: 0.8)),
                ),
              ),
              const SizedBox(width: 8),
              AppButton(
                label: _acking ? 'Sending…' : 'I have seen it',
                icon: Icons.check_circle_rounded,
                dense: true,
                gradient: AppGrad.rose,
                busy: _acking,
                onPressed: _acking ? null : _ack,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PulseRing extends StatefulWidget {
  const _PulseRing();

  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          width: 12 + t * 6,
          height: 12 + t * 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.red.withValues(alpha: 0.25 + t * 0.4),
            boxShadow: [BoxShadow(color: AppColors.red.withValues(alpha: 0.35 * t), blurRadius: 10 * t)],
          ),
        );
      },
    );
  }
}
