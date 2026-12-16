import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Device fabric — the connection layer between the colony and real hardware
/// that is sold and serviced across India: water level controllers and pump
/// relays, biometric attendance terminals, CCTV cameras and NVRs, inspection
/// drones, gate barriers, energy meters and the IoT gateways that bridge them.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  late Future<_Fabric> _data = _load();
  String _filter = 'all';
  String? _busyId;
  Timer? _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _data = _load());
    });
  }

  @override
  void dispose() {
    _pulse?.cancel();
    super.dispose();
  }

  Future<_Fabric> _load() async {
    final results = await Future.wait([
      Api.iotDevices(),
      Api.iotSummary(),
      Api.iotEvents(limit: 14),
    ]);
    return _Fabric(
      devices: (results[0] as List).cast<dynamic>(),
      summary: results[1] as Map<String, dynamic>,
      events: (results[2] as List).cast<dynamic>(),
    );
  }

  void _refresh() => setState(() => _data = _load());

  Future<void> _test(String id) async {
    setState(() => _busyId = id);
    try {
      final result = await Api.testDevice(id);
      if (!mounted) return;
      _toast('${result['status'] ?? 'UNKNOWN'} · ${result['detail'] ?? ''}');
      _refresh();
    } catch (err) {
      if (mounted) _toast('Test failed: $err');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _command(String id, String command, String label) async {
    setState(() => _busyId = id);
    try {
      final result = await Api.deviceCommand(id, command);
      if (!mounted) return;
      _toast('${result['summary'] ?? '$label sent'}');
      _refresh();
    } catch (err) {
      if (mounted) _toast('$label failed: $err');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  /// Demo of the automatic path: a camera reports it has been disturbed.
  Future<void> _tamper(String id, String name) async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: const BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('TAMPER REPORT', style: AppText.kicker.copyWith(fontSize: 9.5, color: AppColors.faint)),
            const SizedBox(height: 6),
            Text(name, style: AppText.h3.copyWith(fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              'A disturbed camera is a colony incident: every resident is alarmed and the drone launches on its own.',
              style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.5),
            ),
            const SizedBox(height: 14),
            ...[
              ('LENS_COVERED', 'Lens covered or sprayed', Icons.visibility_off_rounded),
              ('VIEW_PUSHED', 'Camera view pushed away', Icons.swap_horiz_rounded),
              ('CABLE_PULLED', 'Cable pulled / power cut', Icons.power_off_rounded),
              ('HOUSING_HIT', 'Housing struck', Icons.hardware_rounded),
            ].map((option) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: GhostButton(
                    label: option.$2,
                    icon: option.$3,
                    color: AppColors.red,
                    expand: true,
                    onPressed: () => Navigator.pop(context, option.$1),
                  ),
                )),
          ],
        ),
      ),
    );
    if (kind == null) return;
    setState(() => _busyId = id);
    try {
      final result = await Api.reportTamper(id, kind: kind);
      if (!mounted) return;
      _toast('Tamper raised · alarm sent · drone launching');
      _refresh();
      final drone = asMap(result['drone']);
      if (drone.isNotEmpty && mounted) {
        _toast('${drone['callsign'] ?? 'Drone'} airborne over ${drone['telemetry'] != null ? 'the zone' : 'the colony'}');
      }
    } catch (err) {
      if (mounted) _toast('Could not raise tamper: $err');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _disconnect(String id, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHi,
        title: Text('Disconnect $name?', style: AppText.h3.copyWith(fontSize: 16)),
        content: Text(
          'The terminal keeps working, but this unit stops reporting telemetry and can no longer be commanded.',
          style: AppText.bodyStyle.copyWith(color: AppColors.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await Api.disconnectDevice(id);
      if (mounted) {
        _toast('$name disconnected');
        _refresh();
      }
    } catch (err) {
      if (mounted) _toast('Could not disconnect: $err');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppText.bodyStyle.copyWith(fontSize: 12)),
        backgroundColor: AppColors.surfaceHi,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openCatalog() async {
    final connected = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ConnectSheet(),
    );
    if (connected == true) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      title: 'Device Fabric',
      kicker: 'IoT · biometric · CCTV · drone',
      subtitle: 'Every physical unit in the colony on one connection layer, over the protocol it actually speaks.',
      onBack: () => Navigator.pushReplacementNamed(context, '/home'),
      actions: [
        GhostButton(label: 'Refresh', icon: Icons.refresh_rounded, onPressed: _refresh),
        if (ColonySession.isAdmin)
          AppButton(label: 'Connect device', icon: Icons.add_link_rounded, onPressed: _openCatalog),
      ],
      child: AsyncView<_Fabric>(
        future: _data,
        onRetry: _refresh,
        builder: (context, fabric) {
          final devices = _filter == 'all'
              ? fabric.devices
              : fabric.devices.where((d) => (d as Map)['category'] == _filter).toList();

          // TerminalScaffold already scrolls and pads; a nested ListView here
          // would be given unbounded height.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ColonySession.isViewer) ...[
                const Glass(
                  accent: AppColors.cyan,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.visibility_rounded, size: 15, color: AppColors.cyan),
                      SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'Resident view: you see every unit, its live status and every alarm. Only the society admin can connect, test or command hardware.',
                          style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 11.5, height: 1.5, color: AppColors.textSoft),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _summaryRow(fabric),
              const SizedBox(height: 16),
              SectionTitle(
                kicker: 'live fabric',
                title: 'Connected hardware',
                subtitle: '${devices.length} of ${fabric.devices.length} units shown',
                trailing: GhostButton(
                  label: 'Catalog',
                  icon: Icons.menu_book_rounded,
                  dense: true,
                  onPressed: _openCatalog,
                ),
              ),
              ChipSelector(
                options: const ['all', 'water', 'biometric', 'cctv', 'drone', 'access', 'energy', 'gateway'],
                selected: _filter,
                onSelect: (value) => setState(() => _filter = value),
              ),
              const SizedBox(height: 14),
              if (devices.isEmpty)
                const EmptyBlock(
                  message: 'Nothing connected in this lane yet. Open the catalog and connect a unit: the ingest token and protocol settings are generated for you.',
                  icon: Icons.cable_rounded,
                )
              else
                ...devices.map((device) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _DeviceCard(
                        device: device as Map<String, dynamic>,
                        busy: _busyId == device['id'],
                        canControl: ColonySession.isAdmin,
                        onTest: () => _test('${device['id']}'),
                        onCommand: (command, label) => _command('${device['id']}', command, label),
                        onTamper: () => _tamper('${device['id']}', '${device['name']}'),
                        onDisconnect: () => _disconnect('${device['id']}', '${device['name']}'),
                      ),
                    )),
              const SizedBox(height: 10),
              SectionTitle(
                kicker: 'ingest stream',
                title: 'Device events',
                subtitle: 'Telemetry, health probes and commands, newest first',
              ),
              Glass(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    if (fabric.events.isEmpty)
                      Text('No events yet.', style: AppText.bodyStyle.copyWith(color: AppColors.muted))
                    else
                      ...fabric.events.map((event) {
                        final row = event as Map<String, dynamic>;
                        final kind = '${row['kind']}';
                        final color = switch (kind) {
                          'error' => AppColors.red,
                          'command' => AppColors.amber,
                          'pair' => AppColors.violet,
                          'health' => AppColors.emerald,
                          _ => AppColors.cyan,
                        };
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Pill(kind.toUpperCase(), color: color, dense: true),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${row['summary']}',
                                  style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.muted),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${row['created_at']}'.split(' ').last,
                                style: AppText.monoStyle.copyWith(fontSize: 10, color: AppColors.faint),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryRow(_Fabric fabric) {
    final summary = fabric.summary;
    final byCategory = ((summary['by_category'] as List?) ?? const [])
        .map((item) => item as Map<String, dynamic>)
        .toList();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Metric(
                label: 'Connected',
                value: '${summary['online'] ?? 0}/${summary['total'] ?? 0}',
                sub: 'units reporting',
                icon: Icons.sensors_rounded,
                accent: AppColors.emerald,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Metric(
                label: 'Catalog',
                value: '${summary['catalog_size'] ?? 0}',
                sub: 'India-available models',
                icon: Icons.inventory_2_rounded,
                accent: AppColors.cyan,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Metric(
                label: 'Needs attention',
                value: '${summary['offline'] ?? 0}',
                sub: 'offline / degraded',
                icon: Icons.warning_amber_rounded,
                accent: AppColors.amber,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: byCategory
              .map((row) => Pill(
                    '${row['label']} ${row['online']}/${row['total']}',
                    color: _categoryColor('${row['category']}'),
                    dense: true,
                  ))
              .toList(),
        ),
      ],
    );
  }
}

class _Fabric {
  _Fabric({required this.devices, required this.summary, required this.events});
  final List<dynamic> devices;
  final Map<String, dynamic> summary;
  final List<dynamic> events;
}

Color _categoryColor(String category) => switch (category) {
      'water' => AppColors.blue,
      'biometric' => AppColors.emerald,
      'cctv' => AppColors.violet,
      'drone' => AppColors.violet,
      'access' => AppColors.amber,
      'energy' => AppColors.cyan,
      'gateway' => AppColors.muted,
      _ => AppColors.cyan,
    };

IconData _categoryIcon(String category) => switch (category) {
      'water' => Icons.water_drop_rounded,
      'biometric' => Icons.fingerprint_rounded,
      'cctv' => Icons.videocam_rounded,
      'drone' => Icons.flight_rounded,
      'access' => Icons.sensor_door_rounded,
      'energy' => Icons.bolt_rounded,
      'gateway' => Icons.router_rounded,
      _ => Icons.memory_rounded,
    };

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.busy,
    required this.canControl,
    required this.onTest,
    required this.onCommand,
    required this.onTamper,
    required this.onDisconnect,
  });

  final Map<String, dynamic> device;
  final bool busy;
  final bool canControl;
  final VoidCallback onTest;
  final void Function(String command, String label) onCommand;
  final VoidCallback onTamper;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final category = '${device['category']}';
    final color = _categoryColor(category);
    final status = '${device['status']}';
    final simulated = '${device['mode']}' == 'simulated';
    final commands = ((device['commands'] as List?) ?? const [])
        .map((item) => item as Map<String, dynamic>)
        .toList();

    return Glass(
      accent: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Icon(_categoryIcon(category), size: 18, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${device['name']}', style: AppText.h3.copyWith(fontSize: 14)),
                    const SizedBox(height: 3),
                    Text(
                      '${device['brand']} ${device['model']}',
                      style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Pill(status, color: status == 'ONLINE' ? AppColors.emerald : (status == 'DEGRADED' ? AppColors.amber : AppColors.red), dense: true),
                  const SizedBox(height: 6),
                  if (simulated) Pill('SIMULATED', color: AppColors.violet, dense: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Pill('${device['protocol']}', color: color, dense: true),
              if (device['host'] != null) Pill('${device['host']}', color: AppColors.muted, dense: true),
              if (device['latency_ms'] != null) Pill('${device['latency_ms']} ms', color: AppColors.cyan, dense: true),
              if (device['location'] != null) Pill('${device['location']}', color: AppColors.muted, dense: true),
            ],
          ),
          if (device['last_error'] != null) ...[
            const SizedBox(height: 8),
            Text(
              '${device['last_error']}',
              style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.amber),
            ),
          ],
          const SizedBox(height: 12),
          if (canControl)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                GhostButton(
                  label: 'Test link',
                  icon: Icons.network_ping_rounded,
                  dense: true,
                  color: AppColors.cyan,
                  onPressed: busy ? null : onTest,
                ),
                ...commands.take(2).map((command) => GhostButton(
                      label: '${command['label']}',
                      dense: true,
                      color: color,
                      onPressed: busy ? null : () => onCommand('${command['key']}', '${command['label']}'),
                    )),
                if (category == 'cctv')
                  GhostButton(
                    label: 'Tamper',
                    icon: Icons.report_gmailerrorred_rounded,
                    dense: true,
                    color: AppColors.red,
                    onPressed: busy ? null : onTamper,
                  ),
                GhostButton(
                  label: 'Disconnect',
                  dense: true,
                  color: AppColors.red,
                  onPressed: busy ? null : onDisconnect,
                ),
              ],
            )
          else
            Row(
              children: [
                const Icon(Icons.lock_rounded, size: 12, color: AppColors.faint),
                const SizedBox(width: 6),
                Text(
                  'Control locked · society admin only',
                  style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ *
 * Connect sheet — the India-available catalog
 * ------------------------------------------------------------------ */

class _ConnectSheet extends StatefulWidget {
  const _ConnectSheet();

  @override
  State<_ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<_ConnectSheet> {
  String _category = 'water';
  late Future<Map<String, dynamic>> _catalog = Api.iotCatalog(category: _category);
  Map<String, dynamic>? _selected;
  final _name = TextEditingController();
  final _location = TextEditingController();
  final Map<String, TextEditingController> _fields = {};
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _reload() {
    setState(() {
      _selected = null;
      _catalog = Api.iotCatalog(category: _category);
    });
  }

  void _pick(Map<String, dynamic> entry) {
    setState(() {
      _selected = entry;
      _fields.clear();
      final fields = ((entry['fields'] as List?) ?? const []).map((f) => f as Map<String, dynamic>);
      for (final field in fields) {
        _fields['${field['key']}'] = TextEditingController();
      }
      _name.text = '${entry['brand']} ${entry['model']}';
    });
  }

  Future<void> _connect() async {
    final entry = _selected;
    if (entry == null) return;
    final fields = ((entry['fields'] as List?) ?? const []).map((f) => f as Map<String, dynamic>).toList();
    final missing = fields
        .where((f) => f['required'] == true && (_fields['${f['key']}']?.text.trim().isEmpty ?? true))
        .map((f) => '${f['label']}')
        .toList();
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Needed: ${missing.join(', ')}', style: AppText.bodyStyle.copyWith(fontSize: 12)),
          backgroundColor: AppColors.surfaceHi,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final body = <String, dynamic>{
      'catalog_id': entry['catalogId'],
      'name': _name.text.trim().isEmpty ? '${entry['brand']} ${entry['model']}' : _name.text.trim(),
      'location': _location.text.trim().isEmpty ? null : _location.text.trim(),
    };
    for (final field in fields) {
      final value = _fields['${field['key']}']?.text.trim();
      if (value != null && value.isNotEmpty) body['${field['key']}'] = value;
    }
    try {
      await Api.connectDevice(body);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not connect: $err', style: AppText.bodyStyle.copyWith(fontSize: 12)),
          backgroundColor: AppColors.surfaceHi,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.9;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: Color(0x22FFFFFF))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('CONNECT HARDWARE', style: AppText.kicker.copyWith(color: AppColors.faint)),
                          const SizedBox(height: 4),
                          Text(
                            _selected == null ? 'Pick a model sold in India' : '${_selected!['brand']} ${_selected!['model']}',
                            style: AppText.h3.copyWith(fontSize: 17),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (_selected == null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: ChipSelector(
                    options: const ['water', 'biometric', 'cctv', 'drone', 'access', 'energy', 'gateway'],
                    selected: _category,
                    onSelect: (value) {
                      _category = value;
                      _reload();
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: _catalog,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const LoadingBlock();
                      }
                      if (snapshot.hasError) return ErrorBlock(message: '${snapshot.error}');
                      final items = ((snapshot.data?['items'] as List?) ?? const [])
                          .map((item) => item as Map<String, dynamic>)
                          .toList();
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final entry = items[index];
                          return Glass(
                            onTap: () => _pick(entry),
                            accent: _categoryColor(_category),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${entry['brand']} · ${entry['model']}',
                                        style: AppText.h3.copyWith(fontSize: 13.5),
                                      ),
                                    ),
                                    Pill('${entry['priceInr']}', color: AppColors.emerald, dense: true),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${entry['whatItDoes']}',
                                  style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.muted),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    Pill('${entry['protocol']}', color: _categoryColor(_category), dense: true),
                                    Pill('${entry['transport']}'.toUpperCase(), color: AppColors.muted, dense: true),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${entry['integration']}',
                                  style: AppText.bodyStyle.copyWith(fontSize: 11, color: AppColors.faint),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ] else
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                    children: [
                      Glass(
                        accent: _categoryColor(_category),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_selected!['integration']}', style: AppText.bodyStyle.copyWith(fontSize: 12)),
                            const SizedBox(height: 8),
                            Text(
                              'Available: ${_selected!['availability']}',
                              style: AppText.bodyStyle.copyWith(fontSize: 11, color: AppColors.faint),
                            ),
                            if (_selected!['notes'] != null) ...[
                              const SizedBox(height: 6),
                              Text('${_selected!['notes']}', style: AppText.bodyStyle.copyWith(fontSize: 11, color: AppColors.faint)),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppField(label: 'Device name', controller: _name),
                      const SizedBox(height: 12),
                      AppField(label: 'Location in colony', controller: _location, hint: 'Pump room A, Gate 01 cabin'),
                      ...((( _selected!['fields'] as List?) ?? const []).map((f) => f as Map<String, dynamic>)).map((field) {
                        final controller = _fields['${field['key']}'];
                        if (controller == null) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: AppField(
                            label: '${field['label']}${field['required'] == true ? ' *' : ''}',
                            controller: controller,
                            hint: field['placeholder'] == null ? null : '${field['placeholder']}',
                            mono: '${field['key']}'.contains('host') || '${field['key']}'.contains('port'),
                          ),
                        );
                      }),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          GhostButton(
                            label: 'Back',
                            icon: Icons.arrow_back_rounded,
                            onPressed: () => setState(() => _selected = null),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: AppButton(
                              label: _saving ? 'Connecting…' : 'Connect device',
                              icon: Icons.link_rounded,
                              busy: _saving,
                              expand: true,
                              onPressed: _saving ? null : _connect,
                            ),
                          ),
                        ],
                      ),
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
