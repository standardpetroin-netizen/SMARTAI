import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../services/api_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Two-step onboarding: colony ID first, then the access code its admin issued.
class ColonyGateScreen extends StatefulWidget {
  const ColonyGateScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<ColonyGateScreen> createState() => _ColonyGateScreenState();
}

class _ColonyGateScreenState extends State<ColonyGateScreen> {
  final _codeController = TextEditingController();
  final _accessController = TextEditingController();
  final _codeFocus = FocusNode();
  final _accessFocus = FocusNode();

  bool _stepTwo = false;
  /// OWNER 17 Dec: "usme question poocha jaayega are you admin, agar haan bolega tho admin code jo
  /// mila tha uss se login ho jaayega". Yes -> admin code. No -> the ID the society issued.
  bool _isAdmin = true;
  final _idController = TextEditingController();
  final _pinController = TextEditingController();
  String _role = 'admin';
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _colony;
  List<dynamic> _known = const [];

  @override
  void initState() {
    super.initState();
    _loadKnownColonies();
    _applyJoinLink();
  }

  /// Admin share links look like /app/?colony=NYC-INDORE&code=DEMO2026
  Future<void> _applyJoinLink() async {
    final params = Uri.base.queryParameters;
    final colonyParam = (params['colony'] ?? '').trim();
    if (colonyParam.isEmpty) return;
    _codeController.text = colonyParam.toUpperCase();

    // Residents get their own share link: ?colony=CODE&role=resident
    // OWNER 17 Dec: three kinds of people, three doors. A guard share link opens the gate
    // console, a resident link opens the resident portal, and only the admin asks for the
    // society access code.
    final roleParam = (params['role'] ?? params['as'] ?? '').toLowerCase();
    if (roleParam == 'guard' || roleParam == 'security' || roleParam == 'resident' || roleParam == 'viewer' || roleParam == 'owner' || roleParam == 'tenant') {
      _isAdmin = false;
    }

    final codeParam = (params['code'] ?? '').trim();
    await _lookup();
    if (!mounted) return;
    if (_role != 'admin') {
      await _unlock();
      return;
    }
    if (codeParam.isNotEmpty) {
      _accessController.text = codeParam;
      await _unlock();
    }
  }

  Future<void> _loadKnownColonies() async {
    try {
      final list = await Api.colonies();
      if (mounted) setState(() => _known = list);
    } catch (_) {}
  }

  @override
  void dispose() {
    _codeController.dispose();
    _accessController.dispose();
    _codeFocus.dispose();
    _accessFocus.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'gate.err_empty'.tr);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final colony = await Api.lookupColony(code);
      setState(() {
        _colony = colony;
        _stepTwo = true;
        _busy = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _accessFocus.requestFocus());
    } on ApiException catch (err) {
      setState(() {
        _busy = false;
        _error = err.status == 404 ? 'gate.err_notfound'.tr : err.message;
      });
    }
  }

  Future<void> _unlock() async {
    final access = _accessController.text.trim();
    if (access.isEmpty) {
      setState(() => _error = 'gate.err_code_empty'.tr);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await Api.unlockColony(_codeController.text.trim(), access, role: 'admin');
      final profile = asMap(result['profile']);
      final society = asMap(profile['society']);
      final info = ColonyInfo.fromSociety(society);
      await ColonySession.save(info, '${result['token'] ?? ''}', userRole: 'admin');
      if (!mounted) return;
      setState(() => _busy = false);
      // OWNER 17 Dec: "resident ke paas resident ka hota hai" - a resident token has to say
      // WHICH flat, or every flat's dues would be readable by every resident. The flat is
      // proved against the phone the society already has on file.
      if (ColonySession.isResident && ColonySession.unit.isEmpty) {
        await _linkFlat();
      }
      if (!mounted) return;
      widget.onUnlocked();
    } on ApiException catch (err) {
      setState(() {
        _busy = false;
        _error = err.status == 401 ? 'gate.err_code_wrong'.tr : err.message;
      });
    }
  }

  /// One-time link between this device and the resident's own flat.
  Future<void> _linkFlat() async {
    final unitCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text('gate.link_title'.tr),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('gate.link_sub'.tr, style: AppText.bodyStyle.copyWith(color: AppColors.muted)),
              const SizedBox(height: 12),
              TextField(
                controller: unitCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: 'gate.link_unit'.tr),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'gate.link_phone'.tr),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!, style: const TextStyle(color: AppColors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: Text('gate.link_skip'.tr),
            ),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      setLocal(() { busy = true; err = null; });
                      try {
                        final res = await Api.bindResidentFlat(unitCtrl.text.trim(), phoneCtrl.text.trim());
                        await ColonySession.bindUnit('${res['unit'] ?? ''}'.toUpperCase(), '${res['token'] ?? ''}');
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      } on ApiException catch (e) {
                        setLocal(() { busy = false; err = e.message; });
                      }
                    },
              child: Text('gate.link_save'.tr),
            ),
          ],
        ),
      ),
    );
    unitCtrl.dispose();
    phoneCtrl.dispose();
  }

  /// Sign in with the ID the society issued and its PIN. The role and the flat come back from
  /// the server, so a guard cannot open a resident door and a resident cannot open the gate.
  Future<void> _loginWithId() async {
    final id = _idController.text.trim().toUpperCase();
    final pin = _pinController.text.trim();
    if (id.isEmpty || pin.isEmpty) {
      setState(() => _error = 'gate.err_id_empty'.tr);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await Api.colonyLogin(_codeController.text.trim(), id, pin);
      final profile = asMap(result['profile']);
      final society = asMap(profile['society']);
      final info = ColonyInfo.fromSociety(society);
      await ColonySession.save(
        info,
        '${result['token'] ?? ''}',
        userRole: '${result['role'] ?? 'resident'}',
        flat: '${result['unit'] ?? ''}'.toUpperCase(),
        name: '${result['name'] ?? ''}',
        id: '${result['login_id'] ?? id}',
      );
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onUnlocked();
    } on ApiException catch (err) {
      setState(() {
        _busy = false;
        _error = err.status == 401 ? 'gate.err_id_wrong'.tr : err.message;
      });
    }
  }

  void _useColony(String code) {
    _codeController.text = code;
    setState(() {
      _stepTwo = false;
      _error = null;
    });
    _lookup();
  }

  @override
  Widget build(BuildContext context) {
    final colony = _colony;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppGrad.page),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 470),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (_stepTwo)
                          IconButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      _stepTwo = false;
                                      _error = null;
                                      _accessController.clear();
                                    }),
                            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.muted, size: 20),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          ),
                        ColonyLogo(
                          emblem: ColonySession.colony.value?.emblem ?? 'SC',
                          url: ColonySession.colony.value?.logoUrl ?? '',
                          size: 38,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'smartaisociety',
                          style: TextStyle(
                            fontFamily: AppText.display,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: AppColors.text,
                          ),
                        ),
                        const Spacer(),
                        Pill(_stepTwo ? 'STEP 2 / 2' : 'STEP 1 / 2', color: AppColors.cyan, dense: true),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'c.change_language'.tr,
                          onPressed: () => L10n.openPicker(context),
                          icon: const Icon(Icons.language_rounded, size: 18, color: AppColors.muted),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                        ),
                      ],
                    ),
                    const SizedBox(height: 30),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      child: _stepTwo ? _accessStep(colony) : _colonyStep(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _colonyStep() {
    final demo = _known.where((c) => '${asMap(c)['is_demo'] ?? 0}' == '1').toList();
    final others = _known.where((c) => '${asMap(c)['is_demo'] ?? 0}' != '1').toList();
    return Column(
      key: const ValueKey('colony'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('gate.title'.tr, style: AppText.h1.copyWith(fontSize: 27)),
        const SizedBox(height: 8),
        Text(
          'gate.subtitle'.tr,
          style: AppText.bodyStyle.copyWith(color: AppColors.muted, height: 1.55),
        ),
        const SizedBox(height: 24),
        Glass(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('gate.colony_id'.tr, style: AppText.kicker.copyWith(fontSize: 9.5)),
              const SizedBox(height: 10),
              TextField(
                controller: _codeController,
                focusNode: _codeFocus,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _lookup(),
                style: AppText.monoStyle.copyWith(
                  fontSize: 16,
                  letterSpacing: 2,
                  color: AppColors.text,
                  fontWeight: FontWeight.w600,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-_]')),
                  LengthLimitingTextInputFormatter(24),
                ],
                decoration: InputDecoration(
                  hintText: 'NYC-INDORE',
                  hintStyle: AppText.monoStyle.copyWith(fontSize: 15, color: AppColors.muted.withValues(alpha: 0.6), letterSpacing: 2),
                  prefixIcon: const Icon(Icons.apartment_rounded, size: 18, color: AppColors.cyan),
                  filled: true,
                  fillColor: const Color(0xFF0A1120),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.cyan, width: 1.4)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: AppText.bodySmall.copyWith(color: AppColors.red)),
              ],
              const SizedBox(height: 16),
              AppButton(
                label: 'gate.continue'.tr,
                icon: Icons.arrow_forward_rounded,
                busy: _busy,
                onPressed: _busy ? null : _lookup,
              ),
            ],
          ),
        ),
        if (demo.isNotEmpty) ...[
          const SizedBox(height: 22),
          SectionTitle(kicker: 'gate.demo_kicker'.tr, title: 'gate.demo_title'.tr, subtitle: 'gate.demo_sub'.tr),
          const SizedBox(height: 12),
          for (final item in demo) _DemoColonyCard(colony: asMap(item), onTap: () => _useColony('${asMap(item)['colony_code']}')),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text('gate.others'.tr, style: AppText.kicker.copyWith(fontSize: 9.5)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in others)
                GestureDetector(
                  onTap: () => _useColony('${asMap(item)['colony_code']}'),
                  child: Pill('${asMap(item)['colony_code']}', color: AppColors.muted, icon: Icons.domain_rounded),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Text(
          'gate.note'.tr,
          style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5),
        ),
      ],
    );
  }

  Widget _accessStep(Map<String, dynamic>? colony) {
    final name = '${colony?['name'] ?? ''}';
    final city = '${colony?['city'] ?? ''}';
    final emblem = '${colony?['logo_emblem'] ?? 'SC'}';
    final isDemo = '${colony?['is_demo'] ?? 0}' == '1';
    return Column(
      key: const ValueKey('access'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Glass(
          padding: const EdgeInsets.all(16),
          accent: AppColors.cyan,
          child: Row(
            children: [
              ColonyLogo(emblem: emblem, url: '${colony?['logo_url'] ?? ''}', size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppText.h3.copyWith(fontSize: 16), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(
                      '${colony?['colony_code'] ?? ''}${city.isEmpty ? '' : ' · $city'}',
                      style: AppText.monoStyle.copyWith(fontSize: 10.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (isDemo) Pill('DEMO', color: AppColors.amber, dense: true),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text('gate.role_title'.tr, style: AppText.h1.copyWith(fontSize: 23)),
        const SizedBox(height: 8),
        Text(
          'gate.role_sub'.tr,
          style: AppText.bodyStyle.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _RoleTile(
                selected: _isAdmin,
                icon: Icons.admin_panel_settings_rounded,
                title: 'gate.ask_admin_yes'.tr,
                subtitle: 'gate.role_admin_sub'.tr,
                onTap: _busy ? null : () => setState(() { _isAdmin = true; _error = null; }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _RoleTile(
                selected: !_isAdmin,
                icon: Icons.badge_rounded,
                title: 'gate.ask_admin_no'.tr,
                subtitle: 'gate.ask_admin_no_sub'.tr,
                onTap: _busy ? null : () => setState(() { _isAdmin = false; _error = null; }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          _isAdmin ? 'gate.access_heading'.tr : 'gate.id_heading'.tr,
          style: AppText.h1.copyWith(fontSize: 25),
        ),
        const SizedBox(height: 8),
        Text(
          _isAdmin ? 'gate.access_sub'.tr : 'gate.id_sub'.tr,
          style: AppText.bodyStyle.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        Glass(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isAdmin) ...[
              Text('gate.access_title'.tr, style: AppText.kicker.copyWith(fontSize: 9.5)),
              const SizedBox(height: 10),
              TextField(
                controller: _accessController,
                focusNode: _accessFocus,
                obscureText: true,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _unlock(),
                style: AppText.monoStyle.copyWith(fontSize: 16, letterSpacing: 3, color: AppColors.text, fontWeight: FontWeight.w600),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-_]')),
                  LengthLimitingTextInputFormatter(32),
                ],
                decoration: InputDecoration(
                  hintText: '••••••••',
                  hintStyle: AppText.monoStyle.copyWith(fontSize: 16, color: AppColors.muted.withValues(alpha: 0.6)),
                  prefixIcon: const Icon(Icons.key_rounded, size: 18, color: AppColors.cyan),
                  filled: true,
                  fillColor: const Color(0xFF0A1120),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.cyan, width: 1.4)),
                ),
              ),
              ] else ...[
                // The ID the admin issued at enrolment. The server reads the role from it.
                TextField(
                  controller: _idController,
                  textCapitalization: TextCapitalization.characters,
                  style: AppText.monoStyle.copyWith(fontSize: 16, letterSpacing: 2, color: AppColors.text, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: 'NYC-B101-4821',
                    prefixIcon: const Icon(Icons.badge_rounded, size: 18, color: AppColors.cyan),
                    filled: true,
                    fillColor: const Color(0xFF0A1120),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.cyan, width: 1.4)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _loginWithId(),
                  style: AppText.monoStyle.copyWith(fontSize: 16, letterSpacing: 6, color: AppColors.text, fontWeight: FontWeight.w600),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  decoration: InputDecoration(
                    hintText: '••••',
                    prefixIcon: const Icon(Icons.password_rounded, size: 18, color: AppColors.cyan),
                    filled: true,
                    fillColor: const Color(0xFF0A1120),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppColors.cyan, width: 1.4)),
                  ),
                ),
                const SizedBox(height: 10),
                Text('gate.id_note'.tr, style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5, color: AppColors.muted)),
              ],
              if (isDemo) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.amber),
                    const SizedBox(width: 6),
                    Text('Demo colony access code: DEMO2026', style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.amber)),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: AppText.bodySmall.copyWith(color: AppColors.red)),
              ],
              const SizedBox(height: 16),
              AppButton(
                label: _isAdmin ? 'gate.unlock'.tr : 'gate.id_login'.tr,
                icon: Icons.lock_open_rounded,
                busy: _busy,
                onPressed: _busy ? null : (_isAdmin ? _unlock : _loginWithId),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: _busy ? null : () => setState(() {
              _stepTwo = false;
              _error = null;
              _accessController.clear();
            }),
            child: Text('gate.different'.tr, style: AppText.bodySmall.copyWith(color: AppColors.cyan, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

class _DemoColonyCard extends StatelessWidget {
  const _DemoColonyCard({required this.colony, required this.onTap});

  final Map<String, dynamic> colony;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        padding: const EdgeInsets.all(14),
        accent: AppColors.amber,
        child: Row(
          children: [
            ColonyLogo(
              emblem: '${colony['logo_emblem'] ?? 'NY'}',
              url: '${colony['logo_url'] ?? ''}',
              size: 42,
              accent: AppColors.amber,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${colony['name'] ?? ''}', style: AppText.h3.copyWith(fontSize: 14.5)),
                  const SizedBox(height: 3),
                  Text(
                    '${colony['colony_code'] ?? ''} · ${colony['city'] ?? ''}',
                    style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_rounded, size: 16, color: AppColors.amber),
          ],
        ),
      ),
    );
  }
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = selected ? AppColors.cyan : AppColors.line;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected ? AppColors.cyan.withValues(alpha: 0.10) : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: accent, width: selected ? 1.3 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: selected ? AppColors.cyan : AppColors.muted),
            const SizedBox(height: 9),
            Text(title, style: AppText.h3.copyWith(fontSize: 12.5)),
            const SizedBox(height: 3),
            Text(subtitle, style: AppText.bodySmall.copyWith(fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}
