import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// Thin JSON client over the smartaisociety Express API.
class Api {
  static Future<dynamic> _get(String path) async {
    final res = await http
        .get(Uri.parse(ApiConfig.path(path)), headers: ApiConfig.headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode >= 400) {
      throw ApiException(_message(res), res.statusCode);
    }
    return res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
  }

  static Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse(ApiConfig.path(path));
    final payload = jsonEncode(body ?? const {});
    late http.Response res;
    switch (method) {
      case 'POST':
        res = await http
            .post(uri, headers: ApiConfig.headers, body: payload)
            .timeout(const Duration(seconds: 20));
        break;
      case 'PUT':
        res = await http
            .put(uri, headers: ApiConfig.headers, body: payload)
            .timeout(const Duration(seconds: 20));
        break;
      default:
        res = await http
            .patch(uri, headers: ApiConfig.headers, body: payload)
            .timeout(const Duration(seconds: 20));
    }
    if (res.statusCode >= 400) {
      throw ApiException(_message(res), res.statusCode);
    }
    return res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
  }

  static String _message(http.Response res) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['error'] != null) return decoded['error'].toString();
    } catch (_) {}
    return 'Request failed (${res.statusCode})';
  }

  static List<Map<String, dynamic>> _list(dynamic raw) {
    if (raw is List) return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (raw is Map && raw['data'] is List) {
      return (raw['data'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  static Map<String, dynamic> _map(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  // ── Platform ──────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> health() async => _map(await _get('/api/health'));

  static Future<Map<String, dynamic>> vpsMetrics() async => _map(await _get('/api/vps/system-metrics'));

  static Future<List<Map<String, dynamic>>> sqlTables() async => _list(await _get('/api/sql/tables'));

  static Future<Map<String, dynamic>> runQuery(String sql) async =>
      _map(await _send('POST', '/api/sql/query', {'query': sql, 'sql': sql}));

  static String sqlExportUrl() => ApiConfig.path('/api/sql/export');

  static Future<List<Map<String, dynamic>>> societies() async => _list(await _get('/api/societies'));

  // ── Resident ──────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> stats() async => _map(await _get('/api/society-panel/stats'));

  static Future<List<Map<String, dynamic>>> invoices() async => _list(await _get('/api/invoices'));

  static Future<Map<String, dynamic>> payInvoice(String id, {String method = 'UPI'}) async =>
      _map(await _send('POST', '/api/invoices/pay', {'invoice_id': id, 'payment_method': method}));

  static Future<List<Map<String, dynamic>>> complaints() async => _list(await _get('/api/complaints'));

  static Future<Map<String, dynamic>> raiseComplaint({
    required String title,
    required String description,
    String category = 'General',
    String unit = 'A-101',
    String priority = 'Medium',
    String residentName = 'Resident',
  }) async =>
      _map(await _send('POST', '/api/complaints', {
        'title': title,
        'description': description,
        'category': category,
        'unit': unit,
        'priority': priority,
        'resident_name': residentName,
      }));

  static Future<List<Map<String, dynamic>>> notices() async => _list(await _get('/api/notices'));

  static Future<Map<String, dynamic>> postNotice({
    required String title,
    required String content,
    String category = 'General',
    String priority = 'Normal',
    String postedBy = 'Managing Committee',
  }) async =>
      _map(await _send('POST', '/api/notices', {
        'title': title,
        'content': content,
        'category': category,
        'priority': priority,
        'posted_by': postedBy,
      }));

  static Future<List<Map<String, dynamic>>> visitorInvites() async =>
      _list(await _get('/api/visitor-invites'));

  static Future<Map<String, dynamic>> createInvite({
    required String visitorName,
    String unit = 'A-101',
    String type = 'Guest',
    String? phone,
    String? vehicle,
    String residentName = 'Resident',
  }) async =>
      _map(await _send('POST', '/api/visitor-invites', {
        'visitor_name': visitorName,
        'unit': unit,
        'visitor_type': type,
        'visitor_phone': phone,
        'vehicle_number': vehicle,
        'resident_name': residentName,
      }));

  static Future<List<Map<String, dynamic>>> visitors() async => _list(await _get('/api/visitors'));

  // ── Guard / gate terminal ─────────────────────────────────────────────────
  static Future<Map<String, dynamic>> guardProfile() async => _map(await _get('/api/guard/profile'));

  static Future<List<Map<String, dynamic>>> checkpoints() async =>
      _list(await _get('/api/guard/checkpoints'));

  static Future<Map<String, dynamic>> scanCheckpoint(String id, {String guard = 'Guard Ram Singh'}) async =>
      _map(await _send('POST', '/api/guard/scan', {'checkpoint_id': id, 'scanned_by': guard}));

  static Future<List<Map<String, dynamic>>> alerts() async =>
      _list(await _get('/api/security/alerts'));

  static Future<Map<String, dynamic>> raiseAlert({
    required String type,
    required String location,
    String description = 'Urgent Security Incident Reported',
    String severity = 'CRITICAL',
    String guard = 'Guard Ram Singh',
  }) async =>
      _map(await _send('POST', '/api/security/alerts', {
        'alert_type': type,
        'location': location,
        'description': description,
        'severity': severity,
        'guard_name': guard,
      }));

  static Future<Map<String, dynamic>> resolveAlert(String id) async =>
      _map(await _send('POST', '/api/security/alerts/$id/resolve', {'resolved_by': 'Gate 01 Terminal'}));

  static Future<Map<String, dynamic>> verifyOtp(String code, {String guard = 'Guard Ram Singh', String gate = 'Gate 01'}) async =>
      _map(await _send('POST', '/api/visitor-invites/verify-otp', {
        'otp_code': code,
        'admitted_by_guard': guard,
        'guard_name': guard,
        'entry_gate': gate,
        'gate': gate,
      }));

  static Future<Map<String, dynamic>> admitVisitor(String id) async =>
      _map(await _send('POST', '/api/visitors/admit', {'visitor_id': id, 'id': id}));

  // ── Water IoT ─────────────────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> waterTanks() async => _list(await _get('/api/water/tanks'));

  static Future<List<Map<String, dynamic>>> waterPumps() async => _list(await _get('/api/water/pumps'));

  static Future<Map<String, dynamic>> togglePump(String id) async =>
      _map(await _send('POST', '/api/water/pumps/toggle', {'pump_id': id}));

  // ── Drone command ─────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> droneTelemetry() async => _map(await _get('/api/drone/telemetry'));

  static Future<Map<String, dynamic>> droneConnection() async => _map(await _get('/api/drone/connection'));

  static Future<List<Map<String, dynamic>>> dronePatrols() async =>
      _list(await _get('/api/drone/scheduled-patrols'));

  static Future<List<Map<String, dynamic>>> droneLogs() async =>
      _list(await _get('/api/drone/flight-logs'));

  static Future<Map<String, dynamic>> dispatchDrone({
    String trigger = 'PIR Sensor #04 (North Boundary Wall)',
    String zone = 'North Perimeter & Shrubbery Blindspots',
    String threatType = 'Human Heat Signature Detected',
  }) async =>
      _map(await _send('POST', '/api/drone/dispatch', {
        'trigger_source': trigger,
        'zone': zone,
        'threat_type': threatType,
      }));

  static Future<Map<String, dynamic>> droneDeterrent({bool strobe = true, bool siren = true, String? missionId}) async =>
      _map(await _send('POST', '/api/drone/deterrent', {
        'strobe': strobe,
        'siren': siren,
        if (missionId != null) 'mission_id': missionId,
      }));

  // ── Committee ─────────────────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> residents() async => _list(await _get('/api/residents'));

  static Future<Map<String, dynamic>> bulkGenerateInvoices() async =>
      _map(await _send('POST', '/api/society-panel/invoices/bulk-generate', {'billing_period': 'Q1 2027'}));

  static Future<Map<String, dynamic>> setComplaintStatus(String id, String status) async =>
      _map(await _send('PUT', '/api/complaints/$id/status', {'status': status}));

  static Future<List<Map<String, dynamic>>> staff() async =>
      _list(await _get('/api/society-panel/staff'));

  static Future<List<Map<String, dynamic>>> facilityBookings() async =>
      _list(await _get('/api/facility-bookings'));
}

class ApiException implements Exception {
  ApiException(this.message, this.status);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Small formatting helpers used across screens.
String inr(num? value) {
  if (value == null) return '—';
  final s = value.toStringAsFixed(0);
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return '₹$buf';
}

String text(dynamic value, [String fallback = '—']) {
  if (value == null) return fallback;
  final s = value.toString().trim();
  return s.isEmpty ? fallback : s;
}

num number(dynamic value, [num fallback = 0]) {
  if (value is num) return value;
  if (value is String) return num.tryParse(value) ?? fallback;
  return fallback;
}
