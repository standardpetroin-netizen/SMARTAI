import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// Free phone alerts, with nothing to buy and nothing to paste.
///
/// OWNER 18 Dec 2026: "iski jagah koi free option batao agar ye free hai tho thik hai". WhatsApp,
/// SMS and Firebase all want a vendor account. ntfy.sh does not: the flat turns this on once, the
/// server mints a private topic, and every gate OTP, alarm and dues reminder arrives as an ordinary
/// phone notification through the free ntfy app. This card is where that switch lives.
class PhoneAlertsCard extends StatefulWidget {
  const PhoneAlertsCard({super.key});

  @override
  State<PhoneAlertsCard> createState() => _PhoneAlertsCardState();
}

class _PhoneAlertsCardState extends State<PhoneAlertsCard> {
  bool _loading = true;
  bool _busy = false;
  bool _enabled = false;
  String _unit = '';
  String _topic = '';
  String _subscribeUrl = '';
  String? _note;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Api.phoneAlertStatus();
      if (!mounted) return;
      final topic = (result['topic'] as Map?)?.cast<String, dynamic>();
      setState(() {
        _unit = '${result['unit'] ?? ''}';
        _enabled = result['enabled'] == true;
        _topic = '${topic?['topic'] ?? ''}';
        _subscribeUrl = '${topic?['subscribe_url'] ?? ''}';
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = '$err';
        _loading = false;
      });
    }
  }

  Future<void> _enable() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final result = await Api.phoneAlertEnable();
      final topic = (result['topic'] as Map?)?.cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _enabled = true;
        _topic = '${topic?['topic'] ?? ''}';
        _subscribeUrl = '${topic?['subscribe_url'] ?? ''}';
        _note = 'Alerts on. Ab is link par tap karke ntfy app me subscribe karein.';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _note = 'On nahi ho paya: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final result = await Api.phoneAlertTest();
      if (!mounted) return;
      final ok = result['ok'] == true;
      setState(() => _note = ok
          ? 'Test alert bhej diya. Phone par notification aaya to sab set hai.'
          : 'Test fail: ${(result['result'] as Map?)?['error'] ?? 'topic subscribe nahi hua'}');
    } catch (err) {
      if (!mounted) return;
      setState(() => _note = 'Test fail: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disable() async {
    setState(() => _busy = true);
    try {
      await Api.phoneAlertDisable();
      if (!mounted) return;
      setState(() {
        _enabled = false;
        _note = 'Alerts off. Gate OTP phir sirf app me dikhega.';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _note = 'Off nahi ho paya: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    setState(() => _note = 'Topic copy ho gaya.');
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Pill('Rs 0', color: AppColors.emerald),
              const SizedBox(width: 8),
              Expanded(
                child: SectionTitle(
                  title: 'Phone alerts',
                  kicker: 'Free delivery',
                  subtitle: _enabled
                      ? 'Gate OTP aur alarm seedha phone par'
                      : 'Free alerts on karein, koi recharge nahi',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_error != null)
            Text(_error!, style: AppText.bodyStyle.copyWith(color: AppColors.red, fontSize: 12))
          else ...[
            if (!_enabled) ...[
              Text(
                'WhatsApp ya SMS ke liye paid account chahiye. Ye free hai: ntfy app install karein, ek tap me subscribe, bas.',
                style: AppText.bodyStyle.copyWith(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  AppButton(
                    label: _busy ? 'On kar rahe...' : 'Phone alerts on',
                    icon: Icons.notifications_active_outlined,
                    onPressed: _busy ? null : _enable,
                    dense: true,
                  ),
                ],
              ),
            ] else ...[
              KeyValue(label: 'Flat', value: _unit.isEmpty ? '-' : _unit),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Subscribe link', style: AppText.monoStyle.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.faint)),
                    const SizedBox(height: 4),
                    SelectableText(
                      _subscribeUrl.isEmpty ? '-' : _subscribeUrl,
                      style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.text),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  GhostButton(
                    label: 'Link copy',
                    icon: Icons.copy_all_outlined,
                    onPressed: () => _copy(_subscribeUrl),
                  ),
                  GhostButton(
                    label: 'Topic copy',
                    icon: Icons.tag,
                    onPressed: () => _copy(_topic),
                  ),
                  GhostButton(
                    label: 'Test bhejo',
                    icon: Icons.send_outlined,
                    onPressed: _busy ? null : _test,
                  ),
                  GhostButton(
                    label: 'Off',
                    icon: Icons.notifications_off_outlined,
                    onPressed: _busy ? null : _disable,
                  ),
                ],
              ),
            ],
            if (_note != null) ...[
              const SizedBox(height: 10),
              Text(_note!, style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.muted)),
            ],
          ],
        ],
      ),
    );
  }
}
