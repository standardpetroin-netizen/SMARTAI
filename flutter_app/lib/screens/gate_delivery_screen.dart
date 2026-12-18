import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_service.dart';
import '../services/photo.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// The delivery gate.
///
/// OWNER 18 Dec 2026: "guard ko ye details mil jata hai ki delivery boy order kaha le kr jaa raha
/// hai, aur delivery boy se otp maang kr match kr ke usse jane deta hai, guard ke pass delivery boy
/// ka photo v hota hai app mai."
///
/// So this desk shows the guard the three things he has to judge, and nothing else:
///   - WHO is standing there (the delivery boy's photo, from the roster or the guard's own camera),
///   - WHICH order it is and WHICH flat it is going to (order number, item, resident name),
///   - and the OTP box, because the boy only gets in when the code the flat received is typed here.
///
/// The guard never sees the code: it is delivered to the resident's phone, so the delivery boy has
/// to ask the resident for it at the door. A blocked agent is refused even with a correct code.
class GateDeliveryScreen extends StatefulWidget {
  const GateDeliveryScreen({super.key, required this.guardName});

  final String guardName;

  @override
  State<GateDeliveryScreen> createState() => _GateDeliveryScreenState();
}

class _GateDeliveryScreenState extends State<GateDeliveryScreen> {
  final _search = TextEditingController();
  final _otp = <String, TextEditingController>{};

  Map<String, dynamic>? _lookup;
  List<dynamic> _queue = const [];
  Map<String, dynamic> _summary = const {};
  List<dynamic> _agents = const [];
  bool _loading = true;
  String _busy = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    for (final c in _otp.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final queue = await Api.gateQueue();
      final agents = await Api.gateAgents();
      if (!mounted) return;
      setState(() {
        _queue = (queue['passes'] as List?) ?? const [];
        _summary = (queue['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
        _agents = (agents['agents'] as List?) ?? const [];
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

  Future<void> _searchNow() async {
    final term = _search.text.trim();
    if (term.isEmpty) {
      setState(() => _lookup = null);
      return;
    }
    setState(() => _busy = 'search');
    try {
      final result = await Api.gateLookup(term);
      if (!mounted) return;
      setState(() => _lookup = result);
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _verify(Map<String, dynamic> pass) async {
    final id = s(pass, 'id');
    final code = (_otp[id]?.text ?? '').trim();
    if (code.length != 4) {
      toastWarn(context, 'Delivery boy se 4 digit ka OTP lein.');
      return;
    }
    setState(() => _busy = id);
    try {
      final result = await Api.gateVerifyOtp(id, code, guardName: widget.guardName);
      if (!mounted) return;
      _otp[id]?.clear();
      toastOk(context, s(result, 'note', 'OTP sahi. Entry de di gayi.'));
      await _load();
      if (_lookup != null) await _searchNow();
    } catch (err) {
      if (!mounted) return;
      // The server's own words: how many tries are left, or that the pass is locked.
      toastErr(context, _messageOf(err));
      await _load();
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _reject(Map<String, dynamic> pass) async {
    final id = s(pass, 'id');
    final reason = await showAppSheet<String>(
      context,
      title: 'Refuse this delivery',
      subtitle: 'Wajah likhiye. Flat ko pata chalega aur log me daur rahega.',
      child: _RejectForm(
        onSubmit: (text) => Navigator.of(context).pop(text),
      ),
    );
    if (reason == null || reason.trim().isEmpty) return;
    setState(() => _busy = id);
    try {
      await Api.gateReject(id, reason.trim(), guardName: widget.guardName);
      if (!mounted) return;
      toastOk(context, 'Delivery refuse ho gayi. Log me darj hai.');
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _delivered(Map<String, dynamic> pass) async {
    setState(() => _busy = s(pass, 'id'));
    try {
      await Api.gateMarkDelivered(s(pass, 'id'));
      if (!mounted) return;
      toastOk(context, 'Parcel flat tak pahunch gaya. Pass band.');
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  /// The boy turned up with no pre-approval: photograph him, note the order, the flat gets the OTP.
  Future<void> _walkIn() async {
    final draft = await showAppSheet<Map<String, dynamic>>(
      context,
      title: 'Naya delivery (walk-in)',
      subtitle: 'Photo lo, order aur flat likho, OTP flat ke phone par jayega.',
      child: _WalkInForm(
        onSubmit: (data) => Navigator.of(context).pop(data),
      ),
    );
    if (draft == null) return;
    setState(() => _busy = 'walk-in');
    try {
      final result = await Api.gateWalkIn({
        ...draft,
        'guard_name': widget.guardName,
        'gate': 'Gate 02',
      });
      if (!mounted) return;
      toastOk(context, s(result, 'note', 'OTP flat ko bhej diya.'));
      await _load();
      final pass = (result['pass'] as Map?)?.cast<String, dynamic>();
      if (pass != null) {
        setState(() => _lookup = {'passes': [pass], 'agents': const []});
        _otp.putIfAbsent(s(pass, 'id'), () => TextEditingController());
      }
    } catch (err) {
      if (!mounted) return;
      toastErr(context, _messageOf(err));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _resend(Map<String, dynamic> pass) async {
    setState(() => _busy = s(pass, 'id'));
    try {
      final result = await Api.gateResendOtp(s(pass, 'id'));
      if (!mounted) return;
      toastOk(context, s(result, 'note', 'Naya OTP bhej diya.'));
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, _messageOf(err));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _toggleAgent(Map<String, dynamic> agent) async {
    final blocked = s(agent, 'status').toUpperCase() == 'BLOCKED';
    final reason = blocked
        ? ''
        : await showAppSheet<String>(
            context,
            title: 'Block ${s(agent, 'agent_name', 'this agent')}',
            subtitle: 'Wajah committee ke log me jayegi. OTP sahi hone par bhi entry nahi milegi.',
            child: _RejectForm(submitLabel: 'Block', onSubmit: (t) => Navigator.of(context).pop(t)),
          );
    if (!blocked && (reason == null || reason.trim().isEmpty)) return;
    setState(() => _busy = s(agent, 'id'));
    try {
      await Api.gateAgentStatus(s(agent, 'id'), blocked ? 'ACTIVE' : 'BLOCKED', reason: reason);
      if (!mounted) return;
      toastOk(context, blocked ? 'Agent unblock ho gaya.' : 'Agent block ho gaya. Sab gate ko pata hai.');
      await _load();
    } catch (err) {
      if (mounted) toastErr(context, '$err');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  String _messageOf(Object err) {
    final text = '$err';
    final start = text.indexOf('{');
    if (start >= 0) {
      try {
        final body = jsonDecode(text.substring(start)) as Map<String, dynamic>;
        final note = body['note'] ?? body['message'] ?? body['error'];
        if (note != null) return '$note';
      } catch (_) {}
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final today = (_summary['today'] as Map?)?.cast<String, dynamic>() ?? const {};
    final passes = (_lookup?['passes'] as List?) ?? _queue;

    return TerminalScaffold(
      title: 'Delivery gate',
      kicker: 'GATE 02 · DELIVERY',
      subtitle: 'Photo dekho, OTP milao, phir entry',
      actions: [
        GhostButton(label: 'Refresh', icon: Icons.refresh_rounded, dense: true, onPressed: _load),
        const SizedBox(width: 8),
        GhostButton(label: 'Walk-in', icon: Icons.add_a_photo_rounded, dense: true, onPressed: _walkIn),
      ],
      // TerminalScaffold already scrolls, so this desk is a plain column inside it.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Row(
              children: [
                Expanded(child: Metric(label: 'Gate par', value: '${today['awaiting_otp'] ?? 0}', icon: Icons.hourglass_bottom_rounded)),
                const SizedBox(width: 10),
                Expanded(child: Metric(label: 'Andar', value: '${today['admitted'] ?? 0}', icon: Icons.login_rounded)),
                const SizedBox(width: 10),
                Expanded(child: Metric(label: 'Refused', value: '${today['rejected'] ?? 0}', icon: Icons.block_rounded)),
              ],
            ),
            const SizedBox(height: 14),
            Glass(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppField(
                    label: 'Order no / delivery boy ka phone / flat',
                    controller: _search,
                    hint: 'AMZ-778812 ya 98765 43210',
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Dhoondo',
                          icon: Icons.search_rounded,
                          busy: _busy == 'search',
                          onPressed: _searchNow,
                        ),
                      ),
                      if (_lookup != null) ...[
                        const SizedBox(width: 10),
                        GhostButton(
                          label: 'Clear',
                          dense: true,
                          onPressed: () {
                            _search.clear();
                            setState(() => _lookup = null);
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionTitle(
              title: _lookup != null ? 'Search result' : 'Aaj gate par',
              trailing: Pill('${passes.length}', dense: true),
            ),
            if (_loading)
              const LoadingBlock()
            else if (_error != null)
              ErrorBlock(message: _error!, onRetry: _load)
            else if (passes.isEmpty)
              const EmptyBlock(
                icon: Icons.local_shipping_outlined,
                message: 'Koi delivery nahi. Delivery boy aaye to uska order number ya phone dhoondo, ya Walk-in se naya pass banao.',
              )
            else
              ...passes.map((raw) {
                final pass = (raw as Map).cast<String, dynamic>();
                final id = s(pass, 'id');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PassCard(
                    pass: pass,
                    busy: _busy == id,
                    otpController: _otp.putIfAbsent(id, () => TextEditingController()),
                    onVerify: () => _verify(pass),
                    onReject: () => _reject(pass),
                    onResend: () => _resend(pass),
                    onDelivered: () => _delivered(pass),
                  ),
                );
              }),
            const SizedBox(height: 10),
            SectionTitle(title: 'Delivery boys', trailing: Pill('${_agents.length}', dense: true)),
            if (_agents.isEmpty)
              const EmptyBlock(
                icon: Icons.badge_outlined,
                message: 'Roster khali hai. Walk-in me photo liya to uska record yahin ban jayega, ya committee se enrol karwayein.',
              )
            else
              ..._agents.map((raw) {
                final agent = (raw as Map).cast<String, dynamic>();
                final blocked = s(agent, 'status').toUpperCase() == 'BLOCKED';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Glass(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        _Face(pass: agent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${s(agent, 'agent_name', 'Delivery boy')} · ${s(agent, 'agency', 'Courier')}',
                                  style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                              const SizedBox(height: 2),
                              Text('${s(agent, 'phone', '—')} · ${s(agent, 'entries_count', '0')} entries',
                                  style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted)),
                              if (blocked && s(agent, 'blocked_reason').isNotEmpty)
                                Text('Blocked: ${s(agent, 'blocked_reason')}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.bodyStyle.copyWith(fontSize: 10.5, color: AppColors.red)),
                            ],
                          ),
                        ),
                        GhostButton(
                          label: blocked ? 'Unblock' : 'Block',
                          dense: true,
                          color: blocked ? AppColors.emerald : AppColors.red,
                          onPressed: _busy == s(agent, 'id') ? null : () => _toggleAgent(agent),
                        ),
                      ],
                    ),
                  ),
                );
              }),
        ],
      ),
    );
  }
}

/// One delivery pass: the face, the order, the flat, and the OTP box.
class _PassCard extends StatelessWidget {
  const _PassCard({
    required this.pass,
    required this.busy,
    required this.otpController,
    required this.onVerify,
    required this.onReject,
    required this.onResend,
    required this.onDelivered,
  });

  final Map<String, dynamic> pass;
  final bool busy;
  final TextEditingController otpController;
  final VoidCallback onVerify;
  final VoidCallback onReject;
  final VoidCallback onResend;
  final VoidCallback onDelivered;

  @override
  Widget build(BuildContext context) {
    final status = s(pass, 'status', 'AWAITING_OTP');
    final awaiting = status == 'AWAITING_OTP';
    final admitted = status == 'ADMITTED';
    final delivered = status == 'DELIVERED';
    final rejected = status == 'REJECTED';
    final expired = status == 'EXPIRED';
    final colour = admitted || delivered
        ? AppColors.emerald
        : rejected || expired
            ? AppColors.red
            : AppColors.amber;

    return Glass(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Face(pass: pass),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${s(pass, 'carrier', 'Courier')} · ${s(pass, 'order_ref', 'no order no')}',
                              style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 13)),
                        ),
                        Pill(_statusLabel(status), color: colour),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(s(pass, 'item_desc', 'Order details nahi diye'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.text.withValues(alpha: 0.8))),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.apartment_rounded, size: 13, color: AppColors.violet),
                        const SizedBox(width: 5),
                        Text('Flat ${s(pass, 'unit', '—')} · ${s(pass, 'resident_name', 'resident')}',
                            style: AppText.monoStyle.copyWith(fontSize: 10.5, color: AppColors.violet)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.door_front_door_outlined, size: 13, color: AppColors.muted),
                        const SizedBox(width: 5),
                        Text('${s(pass, 'permission', 'Doorstep')} · ${s(pass, 'agent_name', 'name nahi')}',
                            style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (awaiting) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AppField(
                    label: 'Delivery boy se OTP lein',
                    controller: otpController,
                    hint: '4 digit',
                    keyboard: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 10),
                AppButton(label: 'Verify', icon: Icons.verified_rounded, busy: busy, onPressed: onVerify),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${s(pass, 'attempts_left', '5')} koshish baaki',
                    style: AppText.monoStyle.copyWith(fontSize: 9.5, color: AppColors.muted)),
                const Spacer(),
                GhostButton(label: 'OTP dobara', dense: true, onPressed: busy ? null : onResend),
                const SizedBox(width: 8),
                GhostButton(label: 'Refuse', dense: true, color: AppColors.red, onPressed: busy ? null : onReject),
              ],
            ),
          ],
          if (admitted) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text('Andar · ${s(pass, 'admitted_at').replaceAll('T', ' ').split('.').first}',
                      style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.emerald)),
                ),
                GhostButton(label: 'Delivered', dense: true, color: AppColors.emerald, onPressed: busy ? null : onDelivered),
              ],
            ),
          ],
          if (rejected) ...[
            const SizedBox(height: 8),
            Text('Refused: ${s(pass, 'rejection_reason', 'reason not noted')}',
                style: AppText.bodyStyle.copyWith(fontSize: 11, color: AppColors.red)),
          ],
          if (expired) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text('OTP ka time khatam. Flat se naya code bhejwayein.',
                      style: AppText.bodyStyle.copyWith(fontSize: 11, color: AppColors.red)),
                ),
                GhostButton(label: 'Naya OTP', dense: true, onPressed: busy ? null : onResend),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'AWAITING_OTP':
        return 'OTP ka wait';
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

/// The delivery boy's face. This is the whole point of the desk: the guard recognises the person,
/// not just the parcel.
class _Face extends StatelessWidget {
  const _Face({required this.pass});

  static const double size = 54;

  final Map<String, dynamic> pass;

  @override
  Widget build(BuildContext context) {
    final photo = s(pass, 'photo');
    final name = s(pass, 'agent_name', s(pass, 'carrier', 'D'));
    Widget child;
    if (photo.startsWith('data:image')) {
      try {
        child = Image.memory(
          base64Decode(photo.split(',').last),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      } catch (_) {
        child = _initials(name);
      }
    } else {
      child = _initials(name);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size / 3.2),
        border: Border.all(color: AppColors.violet.withValues(alpha: 0.35)),
        color: AppColors.violet.withValues(alpha: 0.10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (!photo.startsWith('data:image'))
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 1),
                color: AppColors.red.withValues(alpha: 0.85),
                child: Text('NO PHOTO',
                    textAlign: TextAlign.center,
                    style: AppText.monoStyle.copyWith(fontSize: 6.5, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _initials(String name) {
    final letter = name.trim().isEmpty ? 'D' : name.trim()[0].toUpperCase();
    return Center(
      child: Text(letter, style: AppText.metric.copyWith(fontSize: size * 0.42, color: AppColors.violet)),
    );
  }
}

/// The walk-in form: the guard photographs the boy, then notes the order and the flat.
class _WalkInForm extends StatefulWidget {
  const _WalkInForm({required this.onSubmit});

  final ValueChanged<Map<String, dynamic>> onSubmit;

  @override
  State<_WalkInForm> createState() => _WalkInFormState();
}

class _WalkInFormState extends State<_WalkInForm> {
  final _unit = TextEditingController();
  final _carrier = TextEditingController(text: 'Zomato');
  final _order = TextEditingController();
  final _item = TextEditingController();
  final _agentName = TextEditingController();
  final _agentPhone = TextEditingController();
  String? _photo;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_unit, _carrier, _order, _item, _agentName, _agentPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _capture() async {
    XFile? shot;
    try {
      shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 78,
      );
    } catch (err) {
      if (mounted) toastErr(context, 'Camera nahi khula: $err');
      return;
    }
    if (shot == null) return;
    setState(() => _busy = true);
    try {
      final png = await PhotoBytes.squarePng(await shot.readAsBytes());
      if (mounted) setState(() => _photo = png);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.violet.withValues(alpha: 0.4)),
                color: AppColors.violet.withValues(alpha: 0.08),
              ),
              clipBehavior: Clip.antiAlias,
              child: _photo == null
                  ? const Icon(Icons.person_search_rounded, color: AppColors.violet)
                  : Image.memory(base64Decode(_photo!.split(',').last), fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Delivery boy ka photo', style: AppText.bodyStyle.copyWith(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 12.5)),
                  const SizedBox(height: 3),
                  Text('Guard hi photo leta hai, taaki entry ke saath chehra record rahe.',
                      style: AppText.bodyStyle.copyWith(fontSize: 10.5, color: AppColors.muted)),
                  const SizedBox(height: 8),
                  GhostButton(label: _photo == null ? 'Photo lo' : 'Photo badlo', dense: true, icon: Icons.photo_camera_rounded, onPressed: _busy ? null : _capture),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppField(label: 'Flat', controller: _unit, hint: 'B-402'),
        const SizedBox(height: 10),
        AppField(label: 'Company', controller: _carrier, hint: 'Zomato / Amazon / BlueDart'),
        const SizedBox(height: 10),
        AppField(label: 'Order no', controller: _order, hint: 'ZOM-99231'),
        const SizedBox(height: 10),
        AppField(label: 'Kya laaya hai', controller: _item, hint: '2 pizzas'),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: AppField(label: 'Boy ka naam', controller: _agentName, hint: 'Sunil Yadav')),
            const SizedBox(width: 10),
            Expanded(child: AppField(label: 'Phone', controller: _agentPhone, hint: '+91 98765 43210', keyboard: TextInputType.phone)),
          ],
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'OTP flat ko bhejo',
          icon: Icons.send_rounded,
          expand: true,
          onPressed: () {
            if (_unit.text.trim().isEmpty) {
              toastWarn(context, 'Flat number likhiye.');
              return;
            }
            widget.onSubmit({
              'unit': _unit.text.trim().toUpperCase(),
              'carrier': _carrier.text.trim(),
              'order_ref': _order.text.trim(),
              'item_desc': _item.text.trim(),
              'agent_name': _agentName.text.trim(),
              'agent_phone': _agentPhone.text.trim(),
              if (_photo != null) 'photo_png': _photo,
            });
          },
        ),
      ],
    );
  }
}

class _RejectForm extends StatefulWidget {
  const _RejectForm({required this.onSubmit, this.submitLabel = 'Refuse'});

  final ValueChanged<String> onSubmit;
  final String submitLabel;

  @override
  State<_RejectForm> createState() => _RejectFormState();
}

class _RejectFormState extends State<_RejectForm> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppField(label: 'Wajah', controller: _reason, hint: 'Resident ne mana kiya / galat OTP / ID nahi'),
        const SizedBox(height: 14),
        AppButton(label: widget.submitLabel, icon: Icons.block_rounded, expand: true, onPressed: () => widget.onSubmit(_reason.text)),
      ],
    );
  }
}
