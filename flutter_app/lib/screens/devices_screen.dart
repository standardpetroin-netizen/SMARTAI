import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../widgets/kit.dart';

/// Device fabric — the connection layer between the colony and real hardware
/// that is sold and serviced across India: water level controllers and pump
/// relays, biometric attendance terminals, CCTV cameras and NVRs, inspection
/// drones, gate barriers, energy meters and the IoT gateways that bridge them.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, this.autoAdd = false});

  /// Opened from the "add a device" link, so the company picker is ready.
  final bool autoAdd;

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
    if (widget.autoAdd && ColonySession.isAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCatalog();
      });
    }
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
      builder: (_) => _ConnectSheet(initialCategory: _filter == 'all' ? null : _filter),
    );
    if (connected == true) _refresh();
  }

  /// The printed guide the committee keeps at the gate cabin: every field the
  /// admin fills, and where each value comes from.
  Future<void> _openGuide() async {
    final uri = ApiConfig.uri('/SMARTAI-Device-Onboarding-Guide.pdf');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        toastWarn(context, 'Guide link could not open. PDF: ${uri.toString()}');
      }
    } catch (err) {
      if (mounted) toastErr(context, 'Could not open the guide: $err');
    }
  }

  @override
  Widget build(BuildContext context) {
    return TerminalScaffold(
      title: 'dev.title'.tr,
      kicker: 'term.devices.kicker'.tr,
      subtitle: 'dev.subtitle'.tr,
      onBack: () => Navigator.pushReplacementNamed(context, '/home'),
      actions: [
        GhostButton(
          label: 'dev.guide'.tr,
          icon: Icons.menu_book_rounded,
          onPressed: _openGuide,
        ),
        GhostButton(label: 'c.refresh'.tr, icon: Icons.refresh_rounded, onPressed: _refresh),
        if (ColonySession.isAdmin)
          AppButton(label: 'dev.connect'.tr, icon: Icons.add_link_rounded, onPressed: _openCatalog),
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
              if (fabric.devices.isEmpty && ColonySession.isAdmin) ...[
                const SizedBox(height: 14),
                Glass(
                  accent: AppColors.cyan,
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SET UP THIS COLONY', style: AppText.kicker.copyWith(fontSize: 9.5, color: AppColors.cyan)),
                      const SizedBox(height: 6),
                      Text(
                        'No hardware connected yet. Pick the company that installed your water controller, biometrics, cameras, drone or gate, then type the model number and IP. Every colony keeps its own stack.',
                        style: AppText.bodySmall.copyWith(fontSize: 11.5, height: 1.55, color: AppColors.textSoft),
                      ),
                      const SizedBox(height: 12),
                      AppButton(
                        label: 'Choose a company and add the first device',
                        icon: Icons.add_link_rounded,
                        expand: true,
                        onPressed: _openCatalog,
                      ),
                    ],
                  ),
                ),
              ],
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

/// Device statuses come from the API in English; the table has them translated.
String _statusLabel(String status) {
  final key = 'dev.status.${status.toLowerCase()}';
  final out = key.tr;
  return out == key ? status : out;
}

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

  /// Push terminals (eSSL ADMS, ZKTeco) post to this URL. The admin needs it
  /// again later, not only when the unit was first added.
  void _showPushUrl(BuildContext context) {
    final url = '${ApiConfig.base}${device['ingest_url']}';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Push URL', style: AppText.h3.copyWith(fontSize: 15)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Paste this in the terminal: ADMS / server URL field.',
              style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            SelectableText(
              url,
              style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.text, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(dialogContext);
            },
            child: Text('Copy', style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.cyan)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Close', style: AppText.bodyStyle.copyWith(fontSize: 12, color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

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
                  Pill(_statusLabel(status), color: status == 'ONLINE' ? AppColors.emerald : (status == 'DEGRADED' ? AppColors.amber : AppColors.red), dense: true),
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
                if ('${device['transport']}' == 'inbound' && device['ingest_url'] != null)
                  GhostButton(
                    label: 'Push URL',
                    icon: Icons.link_rounded,
                    dense: true,
                    color: AppColors.amber,
                    onPressed: busy ? null : () => _showPushUrl(context),
                  ),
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


/// Adding hardware is the same job in every colony: pick the category, pick
/// the company that installed it, then type only what is unique to that unit
/// (model number, serial, IP). The transport, protocol and ingest token come
/// from the category, so no two colonies need the same setup sheet.
class _ConnectSheet extends StatefulWidget {
  const _ConnectSheet({this.initialCategory});

  final String? initialCategory;

  @override
  State<_ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<_ConnectSheet> {
  /// Label is a translation key; the picker renders it in the chosen language.
  static const _categories = <String, List<Object>>{
    'water': ['cat.water', Icons.water_drop_rounded],
    'biometric': ['cat.biometric', Icons.fingerprint_rounded],
    'cctv': ['cat.cctv', Icons.videocam_rounded],
    'drone': ['cat.drone', Icons.flight_rounded],
    'access': ['cat.access', Icons.sensor_door_rounded],
    'energy': ['cat.energy', Icons.bolt_rounded],
    'gateway': ['cat.gateway', Icons.router_rounded],
  };

  static const _protocols = [
    'Modbus TCP',
    'MQTT',
    'RTSP',
    'HTTP / ISAPI',
    'ONVIF',
    'MAVLink UDP',
    'Inbound push',
  ];

  String _category = 'water';
  String _brand = '';
  Map<String, dynamic>? _entry;
  bool _custom = false;
  bool _loading = true;
  String? _loadError;
  List<Map<String, dynamic>> _catalog = const [];
  bool _saving = false;
  bool _testing = false;
  String? _testResult;
  Map<String, dynamic>? _created;

  static const _zones = ['Towers', 'Utilities', 'Gate', 'Clubhouse', 'Perimeter', 'Basement'];

  final _name = TextEditingController();
  final _model = TextEditingController();
  final _serial = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _location = TextEditingController();
  final _brandText = TextEditingController();
  final _zone = TextEditingController();
  final _linked = TextEditingController();
  final _authUser = TextEditingController();
  final _authSecret = TextEditingController();
  final _endpoint = TextEditingController();
  final _firmware = TextEditingController();
  final _extra = <String, TextEditingController>{};
  String _protocol = 'Modbus TCP';

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? 'water';
    _loadCatalog();
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _model,
      _serial,
      _host,
      _port,
      _location,
      _brandText,
      _zone,
      _linked,
      _authUser,
      _authSecret,
      _endpoint,
      _firmware,
      ..._extra.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await Api.iotCatalog();
      final items = ((data['items'] as List?) ?? const [])
          .map((item) => item as Map<String, dynamic>)
          .toList();
      if (!mounted) return;
      setState(() {
        _catalog = items;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '$err';
      });
    }
  }

  List<Map<String, dynamic>> get _inCategory =>
      _catalog.where((item) => '${item['category']}' == _category).toList();

  List<String> get _brands {
    final seen = <String>[];
    for (final item in _inCategory) {
      final brand = '${item['brand']}';
      if (!seen.contains(brand)) seen.add(brand);
    }
    return seen;
  }

  List<Map<String, dynamic>> _modelsOf(String brand) =>
      _inCategory.where((item) => '${item['brand']}' == brand).toList();

  void _pickBrand(String brand) {
    final models = _modelsOf(brand);
    setState(() {
      _brand = brand;
      _custom = false;
      if (models.length == 1) {
        _pickEntry(models.first);
      } else {
        _entry = null;
      }
    });
  }

  void _pickEntry(Map<String, dynamic> entry) {
    setState(() {
      _entry = entry;
      _custom = false;
      _model.text = '${entry['model']}';
      _name.text = '${entry['brand']} ${entry['model']}';
      _port.text = entry['defaultPort'] == null ? '' : '${entry['defaultPort']}';
      _serial.clear();
      _host.clear();
      _location.clear();
    });
  }

  void _startCustom() {
    setState(() {
      _custom = true;
      _entry = null;
      _brand = '';
      _brandText.clear();
      _model.clear();
      _name.clear();
      _serial.clear();
      _host.clear();
      _port.clear();
      _location.clear();
      _protocol = _protocols.first;
    });
  }

  bool get _onDetails => _custom || _entry != null;

  Future<void> _connect() async {
    final brand = _custom ? _brandText.text.trim() : '${_entry!['brand']}';
    final model = _model.text.trim();
    final inbound = !_custom && '${_entry!['transport']}' == 'inbound';
    if (brand.isEmpty || model.isEmpty) {
      _toast('Brand aur model number zaroori hai.');
      return;
    }
    if (!inbound && _host.text.trim().isEmpty && _endpoint.text.trim().isEmpty) {
      _toast('IP address ya endpoint daalein, warna device se baat kaise hogi?');
      return;
    }
    setState(() => _saving = true);
    final extras = <String, String>{
      for (final item in _extra.entries)
        if (item.value.text.trim().isNotEmpty) item.key: item.value.text.trim(),
    };
    final body = <String, dynamic>{
      'category': _category,
      'brand': brand,
      'model': model,
      'name': _name.text.trim().isEmpty ? '$brand $model' : _name.text.trim(),
      'serial_number': _serial.text.trim().isEmpty ? null : _serial.text.trim(),
      'host': _host.text.trim().isEmpty ? null : _host.text.trim(),
      'port': _port.text.trim().isEmpty ? null : int.tryParse(_port.text.trim()),
      'location': _location.text.trim().isEmpty ? null : _location.text.trim(),
      'zone': _zone.text.trim().isEmpty ? null : _zone.text.trim(),
      'linked_entity': _linked.text.trim().isEmpty ? null : _linked.text.trim(),
      'auth_user': _authUser.text.trim().isEmpty ? null : _authUser.text.trim(),
      'auth_secret': _authSecret.text.trim().isEmpty ? null : _authSecret.text.trim(),
      'endpoint_url': _endpoint.text.trim().isEmpty ? null : _endpoint.text.trim(),
      'firmware': _firmware.text.trim().isEmpty ? null : _firmware.text.trim(),
      'config': extras,
      if (_custom) 'protocol': _protocol,
    };
    if (!_custom) body['catalog_id'] = _entry!['catalogId'];
    try {
      final created = await Api.connectDevice(body);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _created = created;
        _testResult = null;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('Could not connect: $err');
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

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.92;
    final color = _categoryColor(_category);
    final title = _onDetails
        ? (_custom ? '${_brandText.text.trim().isEmpty ? 'New brand' : _brandText.text.trim()}' : '$_brand')
        : (_brand.isEmpty ? 'Pick the company' : _brand);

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
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ADD A DEVICE', style: AppText.kicker.copyWith(color: AppColors.faint)),
                          const SizedBox(height: 4),
                          Text(title, style: AppText.h3.copyWith(fontSize: 17)),
                          const SizedBox(height: 3),
                          Text(
                            '${(_categories[_category]!.first as String).tr} · ${_brands.length + 1} company options',
                            style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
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
              if (_created != null)
                Expanded(child: _connectedView(color))
              else if (_loading)
                const Expanded(child: LoadingBlock())
              else if (_loadError != null)
                Expanded(child: ErrorBlock(message: _loadError!))
              else if (_onDetails)
                Expanded(child: _details(color))
              else if (_brand.isEmpty)
                Expanded(child: _categoryAndBrands(color))
              else
                Expanded(child: _models(color)),
            ],
          ),
        ),
      ),
    );
  }

  /// Step 1 + 2: the category, then the four or five companies we stock for it.
  Widget _categoryAndBrands(Color color) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        Text('dev.add.category'.tr, style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _categories.entries.map((entry) {
            final active = entry.key == _category;
            final c = _categoryColor(entry.key);
            return GestureDetector(
              onTap: () => setState(() {
                _category = entry.key;
                _brand = '';
                _entry = null;
                _custom = false;
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? c.withValues(alpha: 0.16) : AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: active ? c.withValues(alpha: 0.6) : const Color(0x18FFFFFF)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(entry.value[1] as IconData, size: 13, color: active ? c : AppColors.muted),
                    const SizedBox(width: 6),
                    Text(
                      (entry.value[0] as String).tr,
                      style: AppText.bodySmall.copyWith(
                        fontSize: 11.5,
                        color: active ? AppColors.text : AppColors.muted,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        Text('dev.add.company'.tr, style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
        const SizedBox(height: 4),
        Text(
          'Every colony runs its own stack. Pick the brand you have on site; the model number and serial you type next are the only unique bits.',
          style: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.muted, height: 1.5),
        ),
        const SizedBox(height: 12),
        ..._brands.map((brand) {
          final models = _modelsOf(brand);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Glass(
              onTap: () => _pickBrand(brand),
              accent: color,
              padding: const EdgeInsets.all(13),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      brand.substring(0, 1).toUpperCase(),
                      style: AppText.h3.copyWith(fontSize: 15, color: color),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(brand, style: AppText.h3.copyWith(fontSize: 13)),
                        const SizedBox(height: 2),
                        Text(
                          models.length == 1 ? '${models.first['model']}' : '${models.length} models available',
                          style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.faint),
                ],
              ),
            ),
          );
        }),
        Glass(
          onTap: _startCustom,
          accent: AppColors.amber,
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              const Icon(Icons.add_circle_outline_rounded, size: 18, color: AppColors.amber),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Other company', style: AppText.h3.copyWith(fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(
                      'Not in the list? Type the brand, model number and IP yourself.',
                      style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Step 3: which model of that brand is on site.
  Widget _models(Color color) {
    final models = _modelsOf(_brand);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        Row(
          children: [
            GhostButton(
              label: 'Back',
              icon: Icons.arrow_back_rounded,
              dense: true,
              onPressed: () => setState(() => _brand = ''),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Which $_brand model is installed?',
                style: AppText.h3.copyWith(fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ...models.map((entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                onTap: () => _pickEntry(entry),
                accent: color,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${entry['model']}', style: AppText.h3.copyWith(fontSize: 13)),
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
                        Pill('${entry['protocol']}', color: color, dense: true),
                        Pill('${entry['transport']}'.toUpperCase(), color: AppColors.muted, dense: true),
                      ],
                    ),
                  ],
                ),
              ),
            )),
        if (_brand == 'Other')
          const SizedBox.shrink(),
      ],
    );
  }

  /// Step 4: only the unique details for this one unit.
  Widget _details(Color color) {
    final entry = _entry;
    final inbound = !_custom && entry != null && '${entry['transport']}' == 'inbound';
    final catalogFields = _custom
        ? const <Map<String, dynamic>>[]
        : ((entry?['fields'] as List?) ?? const [])
            .map((field) => field as Map<String, dynamic>)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        Row(
          children: [
            GhostButton(
              label: 'Back',
              icon: Icons.arrow_back_rounded,
              dense: true,
              onPressed: () => setState(() {
                _entry = null;
                _custom = false;
                if (_brands.length == 1) _brand = '';
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _custom ? 'New company device' : '${entry!['model']}',
                style: AppText.h3.copyWith(fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!_custom)
          Glass(
            accent: color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${entry!['integration']}', style: AppText.bodyStyle.copyWith(fontSize: 11.5)),
                const SizedBox(height: 6),
                Text(
                  inbound
                      ? 'This terminal pushes data to us. After adding, its own push URL is generated — paste that into the device admin page.'
                      : 'We poll this unit on the colony LAN, so it needs the IP it answers on.',
                  style: AppText.bodyStyle.copyWith(fontSize: 10.5, color: AppColors.faint, height: 1.5),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        if (_custom) ...[
          AppField(label: 'Company / brand *', controller: _brandText),
          const SizedBox(height: 12),
        ],
        AppField(label: 'Model number *', controller: _model, mono: true, hint: 'WLC-4 / DS-2CD2143G2-I'),
        const SizedBox(height: 12),
        AppField(label: 'Device name', controller: _name, hint: 'Pump room controller'),
        const SizedBox(height: 12),
        AppField(label: 'Serial number', controller: _serial, mono: true, hint: 'As printed on the unit'),
        const SizedBox(height: 12),
        if (inbound)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Push terminal: no IP needed. After connecting you get the push URL and token to paste into eSSL ADMS / ZKTeco push settings.',
              style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint, height: 1.5),
            ),
          )
        else ...[
          AppField(label: 'IP address / host *', controller: _host, mono: true, hint: '192.168.1.50'),
          const SizedBox(height: 12),
          AppField(label: 'Port', controller: _port, mono: true, hint: '502 / 554 / 80'),
          const SizedBox(height: 12),
        ],
        ...catalogFields.where((field) {
          const handled = ['host', 'port', 'serial_number'];
          return !handled.contains('${field['key']}');
        }).expand((field) {
          final key = '${field['key']}';
          final label = '${field['label']}${field['required'] == true ? ' *' : ''}';
          final hint = field['placeholder'] == null ? null : '${field['placeholder']}';
          if (key == 'auth_user') {
            return <Widget>[
              AppField(label: label, controller: _authUser, hint: hint ?? 'admin'),
              const SizedBox(height: 12),
            ];
          }
          if (key == 'auth_secret') {
            return <Widget>[
              AppField(label: label, controller: _authSecret, hint: hint ?? 'Device password', obscure: true),
              const SizedBox(height: 12),
            ];
          }
          if (key == 'endpoint_url') {
            return <Widget>[
              AppField(label: label, controller: _endpoint, mono: true, hint: hint ?? 'https://'),
              const SizedBox(height: 12),
            ];
          }
          final controller = _extra.putIfAbsent(key, () => TextEditingController());
          return <Widget>[
            AppField(label: label, controller: controller, mono: true, hint: hint),
            const SizedBox(height: 12),
          ];
        }),
        if (_custom && !inbound) ...[
          AppField(label: 'Username (if the device asks)', controller: _authUser),
          const SizedBox(height: 12),
          AppField(label: 'Password (if the device asks)', controller: _authSecret, obscure: true),
          const SizedBox(height: 12),
        ],
        if (_custom) ...[
          Text('PROTOCOL', style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _protocols
                .map((protocol) => GestureDetector(
                      onTap: () => setState(() => _protocol = protocol),
                      child: Pill(
                        protocol,
                        color: protocol == _protocol ? color : AppColors.muted,
                        dense: true,
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
        ],
        Text('WHERE IS IT?', style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _zones
              .map((zone) => GestureDetector(
                    onTap: () => setState(() => _zone.text = zone),
                    child: Pill(zone, color: _zone.text == zone ? color : AppColors.muted, dense: true),
                  ))
              .toList(),
        ),
        const SizedBox(height: 10),
        AppField(label: 'Zone', controller: _zone, hint: 'Towers / Utilities / Gate'),
        const SizedBox(height: 12),
        AppField(label: 'Location in colony', controller: _location, hint: 'Pump room A, Gate 01 cabin'),
        const SizedBox(height: 12),
        AppField(
          label: 'Linked flat / pump / gate',
          controller: _linked,
          hint: 'B-402 / Pump house A / Gate 01',
        ),
        const SizedBox(height: 12),
        AppField(label: 'Firmware version', controller: _firmware, mono: true, hint: 'Optional, e.g. V5.7.3'),
        const SizedBox(height: 18),
        AppButton(
          label: _saving ? 'Connecting…' : 'Connect this device',
          icon: Icons.link_rounded,
          busy: _saving,
          expand: true,
          onPressed: _saving ? null : _connect,
        ),
        const SizedBox(height: 10),
        Text(
          'Protocol, transport and the ingest token come from the category, so this colony can run any brand while another colony runs a different one.',
          style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint, height: 1.5),
        ),
      ],
    );
  }

  /// What the admin sees the moment a unit is registered: its live status, a
  /// link test, and — for push terminals — the URL to paste into the device.
  Widget _connectedView(Color color) {
    final created = _created!;
    final id = '${created['id']}';
    final inbound = '${created['transport']}' == 'inbound';
    final ingest = '${created['ingest_url'] ?? ''}';
    final pushUrl = ingest.isEmpty ? '' : '${ApiConfig.base}$ingest';
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.emerald.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.check_rounded, size: 18, color: AppColors.emerald),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Device added', style: AppText.h3.copyWith(fontSize: 16)),
                  const SizedBox(height: 3),
                  Text(
                    '${created['name']}',
                    style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            Pill('${created['status']}', color: AppColors.emerald, dense: true),
          ],
        ),
        const SizedBox(height: 14),
        Glass(
          accent: color,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('Model', '${created['brand']} ${created['model']}'),
              _row('Protocol', '${created['protocol']}'),
              if (created['host'] != null) _row('Address', '${created['host']}:${created['port'] ?? ''}'),
              if (created['zone'] != null) _row('Zone', '${created['zone']}'),
              if (created['location'] != null) _row('Location', '${created['location']}'),
              if (created['linked_entity'] != null) _row('Linked to', '${created['linked_entity']}'),
            ],
          ),
        ),
        if (inbound && pushUrl.isNotEmpty) ...[
          const SizedBox(height: 12),
          Glass(
            accent: AppColors.amber,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PASTE THIS INTO THE DEVICE', style: AppText.kicker.copyWith(fontSize: 9, color: AppColors.faint)),
                const SizedBox(height: 8),
                SelectableText(
                  pushUrl,
                  style: AppText.monoStyle.copyWith(fontSize: 11, color: AppColors.text, height: 1.5),
                ),
                const SizedBox(height: 10),
                GhostButton(
                  label: 'Copy push URL',
                  icon: Icons.copy_rounded,
                  dense: true,
                  color: AppColors.amber,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: pushUrl));
                    _toast('Push URL copied. Paste it in the device ADMS / server URL field.');
                  },
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: GhostButton(
                label: _testing ? 'Testing…' : 'Test connection',
                icon: Icons.network_ping_rounded,
                dense: true,
                color: AppColors.cyan,
                onPressed: _testing ? null : () => _testCreated(id),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                label: 'Done',
                icon: Icons.check_rounded,
                dense: true,
                onPressed: () => Navigator.pop(context, true),
              ),
            ),
          ],
        ),
        if (_testResult != null) ...[
          const SizedBox(height: 12),
          Text(
            _testResult!,
            style: AppText.bodyStyle.copyWith(fontSize: 11.5, color: AppColors.muted, height: 1.5),
          ),
        ],
      ],
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 82,
              child: Text(
                label.toUpperCase(),
                style: AppText.monoStyle.copyWith(fontSize: 9, color: AppColors.faint),
              ),
            ),
            Expanded(child: Text(value, style: AppText.bodyStyle.copyWith(fontSize: 11.5))),
          ],
        ),
      );

  Future<void> _testCreated(String id) async {
    setState(() => _testing = true);
    try {
      final result = await Api.testDevice(id);
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testResult = '${result['status']} · ${result['latency_ms'] ?? '—'} ms · ${result['detail'] ?? ''}';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testResult = 'Test failed: $err';
      });
    }
  }
}
