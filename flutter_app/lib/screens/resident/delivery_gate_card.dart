import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The resident's half of the delivery gate.
///
/// OWNER 18 Dec 2026: the guard now checks the delivery boy's photo, the order and the flat, and
/// asks him for an OTP before letting him in. That code has to come from the flat, so this card is
/// where it lives: the resident pre-approves the delivery, sees the 4-digit code big enough to read
/// out at the door, and can send a fresh one if the boy loses it.
class ResidentDeliveryGateCard extends StatefulWidget {
  const ResidentDeliveryGateCard({super.key, required this.unit});

  final String unit;

  @override
  State<ResidentDeliveryGateCard> createState() => _ResidentDeliveryGateCardState();
}

class _ResidentDeliveryGateCardState extends State<ResidentDeliveryGateCard> {
  List<dynamic> _passes = const [];
  bool _loading = true;
  String? _error;
  String _busy = '';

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
      final result = await Api.gateMyPasses();
      if (!mounted) return;
      setState(() {
        _passes = (result['passes'] as List?) ?? const [];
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

  Future<void> _preApprove() async {
    final carrier = TextEditingController(text: 'Amazon');
    final order = TextEditingController();
    final item = TextEditingController();
    var permission = 'Doorstep';

    final body = await showAppSheet<Map<String, dynamic>>(
      context,
      title: 'Delivery pre-approve karein',
      subtitle: 'Guard ko order, flat aur photo dikhega. OTP aapke phone par aayega.',
      child: StatefulBuilder(builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(label: 'Company', controller: carrier, hint: 'Amazon / Zomato / BlueDart'),
            const SizedBox(height: 12),
            AppField(label: 'Order no', controller: order, hint: 'AMZ-778812'),
            const SizedBox(height: 12),
            AppField(label: 'Kya aa raha hai', controller: item, hint: '2kg whey protein'),
            const SizedBox(height: 12),
            AppSelect(
              label: 'Kahan dena hai',
              value: permission,
              options: const ['Doorstep', 'Leave at Gate'],
              onChanged: (v) => setSheet(() => permission = v),
            ),
            const SizedBox(height: 18),
            AppButton(
              label: 'OTP banaiye',
              icon: Icons.password_rounded,
              expand: true,
              onPressed: () => Navigator.of(context).pop({
                'unit': widget.unit,
                'carrier': carrier.text.trim(),
                'order_ref': order.text.trim(),
                'item_desc': item.text.trim(),
                'permission': permission,
              }),
            ),
          ],
        );
      }),
    );
    if (body == null) return;
    if (body['carrier'] == '') {
      if (mounted) toastWarn(context, 'Company ka naam likhiye.');
      return;
    }

    setState(() => _busy = 'new');
    try {
      final result = await Api.gatePreApprove(body);
      if (!mounted) return;
      final otp = '${result['otp'] ?? ''}';
      if (otp.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: otp));
      }
      toastOk(context, 'OTP $otp ban gaya. Yahi code delivery boy ko dein.');
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _resend(Map<String, dynamic> pass) async {
    final id = s(pass, 'id');
    setState(() => _busy = id);
    try {
      final result = await Api.gateResendOtp(id);
      if (!mounted) return;
      final otp = '${result['otp'] ?? ''}';
      if (otp.isNotEmpty) await Clipboard.setData(ClipboardData(text: otp));
      toastOk(context, 'Naya OTP $otp. Purana code band ho gaya.');
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: 'Delivery gate',
          kicker: 'Guard se pehle aapki permission',
          subtitle: 'Guard photo dekhta hai, phir aapka OTP maangta hai.',
          trailing: GhostButton(
            label: 'Pre-approve',
            icon: Icons.add_rounded,
            dense: true,
            color: AppColors.violet,
            onPressed: _busy == 'new' ? null : _preApprove,
          ),
        ),
        if (_loading)
          const LoadingBlock()
        else if (_error != null)
          ErrorBlock(message: _error!, onRetry: _load)
        else if (_passes.isEmpty)
          const EmptyBlock(
            icon: Icons.local_shipping_outlined,
            message: 'Abhi koi delivery nahi. Parcel aane wala ho to pre-approve karein, guard ko flat aur order pehle hi dikh jayega.',
          )
        else
          ..._passes.map((raw) {
            final pass = (raw as Map).cast<String, dynamic>();
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ResidentPassCard(
                pass: pass,
                busy: _busy == s(pass, 'id'),
                onResend: () => _resend(pass),
                onDelivered: () async {
                  setState(() => _busy = s(pass, 'id'));
                  try {
                    await Api.gateMarkDelivered(s(pass, 'id'));
                    await _load();
                    if (mounted) toastOk(context, 'Parcel mil gaya. Pass band.');
                  } catch (err) {
                    if (mounted) toastErr(context, '$err');
                  } finally {
                    if (mounted) setState(() => _busy = '');
                  }
                },
              ),
            );
          }),
      ],
    );
  }
}

class _ResidentPassCard extends StatelessWidget {
  const _ResidentPassCard({
    required this.pass,
    required this.busy,
    required this.onResend,
    required this.onDelivered,
  });

  final Map<String, dynamic> pass;
  final bool busy;
  final VoidCallback onResend;
  final VoidCallback onDelivered;

  @override
  Widget build(BuildContext context) {
    final status = s(pass, 'status', 'AWAITING_OTP');
    final awaiting = status == 'AWAITING_OTP';
    final admitted = status == 'ADMITTED';
    final delivered = status == 'DELIVERED';
    final photo = s(pass, 'photo');
    final accent = delivered
        ? AppColors.muted
        : admitted
            ? AppColors.emerald
            : status == 'REJECTED' || status == 'EXPIRED'
                ? AppColors.red
                : AppColors.violet;

    return Glass(
      padding: const EdgeInsets.all(14),
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHi,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: AppColors.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: photo.startsWith('data:image')
                    ? Image.memory(base64Decode(photo.split(',').last), fit: BoxFit.cover, gaplessPlayback: true)
                    : const Icon(Icons.inventory_2_rounded, size: 18, color: AppColors.violet),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s(pass, 'carrier', 'Courier')} · ${s(pass, 'order_ref', 'order')}',
                        style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                    Text(
                      s(pass, 'item_desc', 'Parcel').isEmpty ? 'Parcel' : s(pass, 'item_desc'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySmall.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              Pill(_label(status), color: accent, dense: true),
            ],
          ),
          if (awaiting) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.violet.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.violet.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  Text('GATE OTP', style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.violet, letterSpacing: 2)),
                  const SizedBox(height: 4),
                  Text(s(pass, 'otp', '----'),
                      style: AppText.metric.copyWith(fontSize: 30, letterSpacing: 8, color: AppColors.text)),
                  const SizedBox(height: 2),
                  Text('Yahi code delivery boy ko batayein, guard isi se entry dega.',
                      textAlign: TextAlign.center,
                      style: AppText.bodySmall.copyWith(fontSize: 10)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${s(pass, 'attempts_left', '5')} koshish baaki',
                    style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted)),
                const Spacer(),
                GhostButton(label: 'Naya OTP', dense: true, onPressed: busy ? null : onResend),
              ],
            ),
          ],
          if (admitted) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.login_rounded, size: 14, color: AppColors.emerald),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Delivery boy gate se andar aa gaya. ${s(pass, 'permission', 'Doorstep')}.',
                      style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.emerald)),
                ),
                GhostButton(label: 'Mil gaya', dense: true, color: AppColors.emerald, onPressed: busy ? null : onDelivered),
              ],
            ),
          ],
          if (status == 'REJECTED') ...[
            const SizedBox(height: 8),
            Text('Guard ne entry nahi di: ${s(pass, 'rejection_reason', 'reason not noted')}',
                style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.red)),
          ],
          if (status == 'EXPIRED') ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text('OTP expire ho gaya. Naya code banaiye.',
                      style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.red)),
                ),
                GhostButton(label: 'Naya OTP', dense: true, onPressed: busy ? null : onResend),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _label(String status) {
    switch (status) {
      case 'AWAITING_OTP':
        return 'Gate par';
      case 'ADMITTED':
        return 'Andar';
      case 'DELIVERED':
        return 'Delivered';
      case 'REJECTED':
        return 'Refused';
      case 'EXPIRED':
        return 'Expired';
      default:
        return status;
    }
  }
}
