import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'session.dart';

/// Where the API lives.
///
/// * Web build: same origin as the page (`/app` is served by the Express app).
/// * Android / iOS: the live Hostinger deployment.
/// * Override at build time with `--dart-define=API_BASE=https://host`.
class ApiConfig {
  static const _override = String.fromEnvironment('API_BASE', defaultValue: '');

  /// Set by tests (and by a self-hosted build that wants a different origin) before any call.
  static String? baseOverride;

  static String get base {
    if (baseOverride != null && baseOverride!.isNotEmpty) return baseOverride!;
    if (_override.isNotEmpty) return _override;
    if (kIsWeb) return '';
    return 'https://smartaisociety.com';
  }

  static Uri uri(String path) => Uri.parse('$base$path');
}

/// A downloadable link that carries the session, so a browser tab or the
/// system downloader can fetch the invoice without custom headers.
String scopedDownloadUrl(String path) {
  final colony = ColonySession.colony.value;
  final token = ColonySession.token;
  final query = <String, String>{
    if (colony != null && colony.id.isNotEmpty) 'society_id': colony.id,
    if (token.isNotEmpty) 'colony_token': token,
  };
  final separator = path.contains('?') ? '&' : '?';
  final suffix = query.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  return '${ApiConfig.base}$path$separator$suffix';
}

class ApiException implements Exception {
  ApiException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Thin, typed-ish client for the smartaisociety colony API.
class Api {
  /// The HTTP client every call goes through. Tests replace it with a mock so the screens can be
  /// rendered against real server payload shapes without a network.
  static http.Client client = http.Client();

  static const _timeout = Duration(seconds: 20);
  static final _jitter = Random();

  static Future<void>? _sessionLoad;

  /// A screen can render before the splash finishes restoring the saved colony.
  /// Every request waits for that restore once, so no call can ever fall back to
  /// another colony's ledger.
  static Future<void> _ensureSession() {
    if (ColonySession.colony.value != null) return Future<void>.value();
    return _sessionLoad ??= ColonySession.restore().whenComplete(() => _sessionLoad = null);
  }

  static Future<dynamic> _send(String method, String path, {Object? body}) async {
    await _ensureSession();
    final colonyId = ColonySession.colony.value?.id;
    final scoped = colonyId != null && colonyId.isNotEmpty;

    // The colony travels in the query/body as well as the header: some proxies
    // drop custom headers, and the ledger must never fall back to another colony.
    var scopedPath = path;
    if (scoped) {
      scopedPath = path.contains('?') ? '$path&society_id=$colonyId' : '$path?society_id=$colonyId';
    }
    final uri = ApiConfig.uri(scopedPath);
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (scoped) 'x-colony-id': colonyId,
      if (ColonySession.token.isNotEmpty) 'x-colony-token': ColonySession.token,
    };
    Object? payload = body;
    if (scoped && (method == 'POST' || method == 'PUT' || method == 'DELETE')) {
      if (body is Map<String, dynamic>) {
        payload = {...body, 'society_id': body['society_id'] ?? colonyId};
      }
    }
    late http.Response res;
    try {
      // Reads are safe to repeat: a busy colony (many phones behind one office
      // IP) can meet the CDN's burst limit, so a 429 is retried with backoff
      // instead of showing a broken screen. Writes are never repeated.
      final attempts = method == 'GET' ? 5 : 1;
      var attempt = 1;
      while (true) {
        switch (method) {
          case 'GET':
            res = await client.get(uri, headers: headers).timeout(_timeout);
            break;
          case 'POST':
            res = await client.post(uri, headers: headers, body: jsonEncode(payload ?? {})).timeout(_timeout);
            break;
          case 'PUT':
            res = await client.put(uri, headers: headers, body: jsonEncode(payload ?? {})).timeout(_timeout);
            break;
          default:
            res = await client.delete(uri, headers: headers).timeout(_timeout);
        }
        final throttled = res.statusCode == 429 || res.statusCode == 502 || res.statusCode == 503;
        if (!throttled || attempt >= attempts) break;
        final wait = 300 * (1 << (attempt - 1));
        await Future<void>.delayed(
          Duration(milliseconds: (wait > 2500 ? 2500 : wait) + _jitter.nextInt(180)),
        );
        attempt++;
      }
    } on TimeoutException {
      throw ApiException('The society ledger took too long to answer. Check the connection and retry.');
    } catch (err) {
      throw ApiException('Could not reach the society server. $err');
    }

    if (res.statusCode >= 400) {
      String detail = res.body;
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['error'] != null) detail = '${decoded['error']}';
      } catch (_) {}
      if (res.statusCode == 429) {
        throw ApiException('The colony server is busy right now. Retry in a moment.', status: 429);
      }
      throw ApiException(detail.isEmpty ? 'Request failed (${res.statusCode})' : detail, status: res.statusCode);
    }
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(res.body);
    } catch (_) {
      return res.body;
    }
  }

  static Future<dynamic> get(String path) => _send('GET', path);
  static Future<dynamic> post(String path, [Map<String, dynamic> body = const {}]) =>
      _send('POST', path, body: body);
  static Future<dynamic> put(String path, [Map<String, dynamic> body = const {}]) =>
      _send('PUT', path, body: body);
  static Future<dynamic> delete(String path) => _send('DELETE', path);

  // ---------------------------------------------------------------- core reads
  static Future<Map<String, dynamic>> health() async => asMap(await get('/api/health'));

  static Future<Map<String, dynamic>> stats() async => asMap(await get('/api/society-panel/stats'));

  static Future<Map<String, dynamic>> society() async {
    final list = asList(await get('/api/societies'));
    return list.isEmpty ? <String, dynamic>{} : asMap(list.first);
  }

  /// The active colony's own society record (scoped by the unlocked colony).
  static Future<List<dynamic>> societies() async => asList(await get('/api/societies'));

  /// The full tenant registry, only for the master console.
  static Future<List<dynamic>> allSocieties() async => asList(await get('/api/societies?all=1'));

  static Future<List<dynamic>> residents() async => asList(await get('/api/residents'));
  static Future<List<dynamic>> invoices() async => asList(await get('/api/invoices'));
  static Future<List<dynamic>> complaints() async => asList(await get('/api/complaints'));
  static Future<List<dynamic>> notices() async => asList(await get('/api/notices'));
  static Future<List<dynamic>> bookings() async => asList(await get('/api/facility-bookings'));
  static Future<List<dynamic>> deliveries() async => asList(await get('/api/deliveries'));
  static Future<List<dynamic>> visitors() async => asList(await get('/api/visitors'));
  static Future<List<dynamic>> invites() async => asList(await get('/api/visitor-invites'));
  static Future<List<dynamic>> alerts() async => asList(await get('/api/security/alerts'));
  static Future<List<dynamic>> staff() async => asList(await get('/api/society-panel/staff'));

  // ------------------------------------------------------------------ guard ops
  static Future<Map<String, dynamic>> guardProfile() async => asMap(await get('/api/guard/profile'));
  static Future<List<dynamic>> guardRoster() async => asList(await get('/api/guard/roster'));
  static Future<List<dynamic>> guardVerifications() async => asList(await get('/api/guard/verification-logs'));
  static Future<List<dynamic>> guardShifts() async => asList(await get('/api/guard/shifts'));
  static Future<List<dynamic>> checkpoints() async => asList(await get('/api/guard/checkpoints'));

  static Future<Map<String, dynamic>> scanCheckpoint(String checkpointId, String guardName) async =>
      asMap(await post('/api/guard/scan', {'checkpoint_id': checkpointId, 'scanned_by': guardName}));

  static Future<Map<String, dynamic>> setDutyStatus({String guardId = 'guard_01', required bool online}) async =>
      asMap(await post('/api/guard/duty-status', {'guard_id': guardId, 'is_online': online}));

  static Future<Map<String, dynamic>> simulateDrift({String guardId = 'guard_01', required double lat, required double lng}) async =>
      asMap(await post('/api/guard/location', {
        'guard_id': guardId,
        'lat': lat,
        'lng': lng,
        'is_within_geofence': 0,
        'distance_from_post_meters': 42,
      }));

  /// The vigilance round: a live photo, compared on the server with the enrolment photo.
  static Future<Map<String, dynamic>> verifyFace({
    required String photo,
    String guardId = 'guard_01',
  }) async =>
      asMap(await post('/api/guard/verify-face', {
        'guard_id': guardId,
        'photo': photo,
      }));

  /// Sends a real GPS ping. The server measures the distance to the post and raises the alarm.
  static Future<Map<String, dynamic>> pingLocation({
    required double lat,
    required double lng,
    String guardId = 'guard_01',
  }) async =>
      asMap(await post('/api/guard/location', {
        'guard_id': guardId,
        'lat': lat,
        'lng': lng,
      }));

  static Future<Map<String, dynamic>> geofence() async => asMap(await get('/api/colony/geofence'));

  static Future<Map<String, dynamic>> setGeofence({required double lat, required double lng, int radiusM = 150}) async =>
      asMap(await put('/api/colony/geofence', {'lat': lat, 'lng': lng, 'radius_m': radiusM}));

  static Future<Map<String, dynamic>> rotateShifts() async => asMap(await post('/api/guard/shifts/rotate'));

  static Future<Map<String, dynamic>> assignShift(Map<String, dynamic> body) async =>
      asMap(await post('/api/guard/shifts/assign', body));

  // ------------------------------------------------------------------ security
  static Future<Map<String, dynamic>> raiseAlert({
    required String type,
    required String severity,
    required String location,
    required String description,
    String guardName = 'Ram Singh',
    String guardId = 'guard_01',
    String intruder = '',
  }) async =>
      asMap(await post('/api/security/alerts', {
        'guard_id': guardId,
        'guard_name': guardName,
        'alert_type': type,
        'severity': severity,
        'location': location,
        'description': description,
        'intruder_details': intruder,
      }));

  static Future<Map<String, dynamic>> resolveAlert(String id) async =>
      asMap(await post('/api/security/alerts/$id/resolve', {'resolved_by': 'Chief Security Officer'}));

  // ------------------------------------------------------------------- visitors
  static Future<Map<String, dynamic>> verifyOtp(String otp, {String guardName = 'Ram Singh', String gate = 'Gate 01'}) async =>
      asMap(await post('/api/visitor-invites/verify-otp', {
        'otp_code': otp,
        'admitted_by_guard': guardName,
        'entry_gate': gate,
      }));

  static Future<Map<String, dynamic>> createInvite(Map<String, dynamic> body) async =>
      asMap(await post('/api/visitor-invites', body));

  static Future<Map<String, dynamic>> admitVisitor(Map<String, dynamic> body) async =>
      asMap(await post('/api/visitors/admit', body));

  static Future<Map<String, dynamic>> markVisitorExit(String visitorId) async =>
      asMap(await post('/api/visitors/$visitorId/exit', {}));

  // ----------------------------------------------------------------- deliveries
  static Future<Map<String, dynamic>> preApproveCourier(Map<String, dynamic> body) async =>
      asMap(await post('/api/deliveries', body));

  static Future<Map<String, dynamic>> admitDelivery(String id) async =>
      asMap(await put('/api/deliveries/$id/admit'));

  // -------------------------------------------------------------- delivery gate
  /// The guard's search: order number, delivery boy's phone, badge, flat or name.
  static Future<Map<String, dynamic>> gateLookup(String q) async =>
      asMap(await get('/api/gate/delivery/lookup?q=${Uri.encodeComponent(q)}'));

  static Future<Map<String, dynamic>> gateQueue() async => asMap(await get('/api/gate/delivery/queue'));

  /// The resident pre-approves a delivery; the response carries the OTP for their own app.
  static Future<Map<String, dynamic>> gatePreApprove(Map<String, dynamic> body) async =>
      asMap(await post('/api/gate/delivery/pre-approve', body));

  /// A walk-in delivery: the guard photographs the boy and the flat receives the OTP.
  static Future<Map<String, dynamic>> gateWalkIn(Map<String, dynamic> body) async =>
      asMap(await post('/api/gate/delivery/walk-in', body));

  /// The check itself: the boy reads the code out, the guard types it, a match admits him.
  static Future<Map<String, dynamic>> gateVerifyOtp(String passId, String otp,
          {String? guardName, String? gate, String? photoPng}) async =>
      asMap(await post('/api/gate/delivery/$passId/verify', {
        'otp': otp,
        if (guardName != null) 'guard_name': guardName,
        if (gate != null) 'gate': gate,
        if (photoPng != null) 'photo_png': photoPng,
      }));

  static Future<Map<String, dynamic>> gateReject(String passId, String reason, {String? guardName}) async =>
      asMap(await post('/api/gate/delivery/$passId/reject', {
        'reason': reason,
        if (guardName != null) 'guard_name': guardName,
      }));

  static Future<Map<String, dynamic>> gateMarkDelivered(String passId) async =>
      asMap(await post('/api/gate/delivery/$passId/delivered', {}));

  static Future<Map<String, dynamic>> gateResendOtp(String passId) async =>
      asMap(await post('/api/gate/delivery/$passId/resend-otp', {}));

  /// The resident's own passes, with the code they read out to the delivery boy.
  static Future<Map<String, dynamic>> gateMyPasses() async => asMap(await get('/api/gate/delivery/mine'));

  /// Free phone alerts (ntfy): no vendor, no key, no per-message cost.
  static Future<Map<String, dynamic>> phoneAlertStatus() async =>
      asMap(await get('/api/notify/topic'));
  static Future<Map<String, dynamic>> phoneAlertEnable() async =>
      asMap(await post('/api/notify/topic', const {}));
  static Future<Map<String, dynamic>> phoneAlertDisable() async =>
      asMap(await delete('/api/notify/topic'));
  static Future<Map<String, dynamic>> phoneAlertTest() async =>
      asMap(await post('/api/notify/topic/test', const {}));
  static Future<Map<String, dynamic>> phoneAlertTopics() async =>
      asMap(await get('/api/notify/topics'));

  static Future<Map<String, dynamic>> gateAgents({String? q}) async =>
      asMap(await get('/api/gate/agents${q == null || q.isEmpty ? '' : '?q=${Uri.encodeComponent(q)}'}'));

  static Future<Map<String, dynamic>> gateEnrollAgent(Map<String, dynamic> body) async =>
      asMap(await post('/api/gate/agents', body));

  static Future<Map<String, dynamic>> gateAgentStatus(String agentId, String status, {String? reason}) async =>
      asMap(await post('/api/gate/agents/$agentId/status', {
        'status': status,
        if (reason != null) 'reason': reason,
      }));

  static Future<Map<String, dynamic>> gateEvents({String? passId}) async =>
      asMap(await get('/api/gate/delivery/events${passId == null ? '' : '?pass_id=$passId'}'));

  // ---------------------------------------------------------------------- water
  static Future<List<dynamic>> tanks() async => asList(await get('/api/water/tanks'));
  static Future<List<dynamic>> pumps() async => asList(await get('/api/water/pumps'));

  static Future<Map<String, dynamic>> togglePump(String pumpId) async =>
      asMap(await post('/api/water/pumps/toggle', {'pump_id': pumpId}));

  static Future<List<dynamic>> waterAudit() async => asList(await get('/api/water/audit'));

  // ------------------------------------------------------------------ residents
  static Future<Map<String, dynamic>> addResident(Map<String, dynamic> body) async =>
      asMap(await post('/api/society-panel/residents', body));

  static Future<void> deleteResident(String id) async => delete('/api/society-panel/residents/$id');

  static Future<Map<String, dynamic>> bulkInvoices(String period) async =>
      asMap(await post('/api/society-panel/invoices/bulk-generate', {'billing_period': period}));

  static Future<Map<String, dynamic>> payInvoice(String invoiceId, String method) async =>
      asMap(await post('/api/invoices/pay', {'invoice_id': invoiceId, 'payment_method': method}));

  // ------------------------------------------------------------------ helpdesk
  static Future<Map<String, dynamic>> createComplaint(Map<String, dynamic> body) async =>
      asMap(await post('/api/complaints', body));

  static Future<Map<String, dynamic>> updateComplaint(String id, String status,
          {String? assignedTo, String? notes}) async =>
      asMap(await put('/api/complaints/$id/status', {
        'status': status,
        if (assignedTo != null) 'assigned_to': assignedTo,
        if (notes != null) 'resolution_notes': notes,
      }));

  // ------------------------------------------------------------------- notices
  static Future<Map<String, dynamic>> createNotice(Map<String, dynamic> body) async =>
      asMap(await post('/api/notices', body));

  static Future<void> deleteNotice(String id) async => delete('/api/notices/$id');

  // ----------------------------------------------------------------- amenities
  static Future<Map<String, dynamic>> bookAmenity(Map<String, dynamic> body) async =>
      asMap(await post('/api/facility-bookings', body));

  // --------------------------------------------------------------------- drone
  static Future<Map<String, dynamic>> droneTelemetry() async => asMap(await get('/api/drone/telemetry'));
  static Future<List<dynamic>> dronePatrols() async => asList(await get('/api/drone/scheduled-patrols'));
  static Future<List<dynamic>> droneLogs() async => asList(await get('/api/drone/flight-logs'));
  static Future<Map<String, dynamic>> droneConnection() async => asMap(await get('/api/drone/connection'));

  static Future<Map<String, dynamic>> droneDispatch(String zone, String trigger) async =>
      asMap(await post('/api/drone/dispatch', {'zone': zone, 'trigger_source': trigger}));

  static Future<Map<String, dynamic>> droneDeterrent({required bool strobe, required bool siren}) async =>
      asMap(await post('/api/drone/deterrent', {'strobe': strobe, 'siren': siren}));

  static Future<Map<String, dynamic>> droneFlightControl(String action, {String? zone}) async =>
      asMap(await post('/api/drone/telemetry/flight-control', {
        'action': action,
        if (zone != null) 'zone': zone,
      }));

  static Future<Map<String, dynamic>> dronePatrolStatus(String id, String status) async =>
      asMap(await put('/api/drone/scheduled-patrols/$id', {'status': status}));

  static Future<Map<String, dynamic>> reviewFlightLog(String id, String remarks) async =>
      asMap(await put('/api/drone/flight-logs/$id/review', {'rwa_remarks': remarks}));

  static Future<Map<String, dynamic>> droneConnectTest() async => asMap(await post('/api/drone/connect-test'));

  // -------------------------------------------------------------- master console
  static Future<Map<String, dynamic>> vpsMetrics() async => asMap(await get('/api/vps/system-metrics'));
  /* ------------------------- colony onboarding ------------------------- */

  static Future<List<dynamic>> colonies() async => asList(await get('/api/colonies'));

  static Future<Map<String, dynamic>> lookupColony(String code) async =>
      asMap(await get('/api/colonies/lookup?code=${Uri.encodeComponent(code)}'));

  static Future<Map<String, dynamic>> unlockColony(
    String code,
    String accessCode, {
    String role = 'admin',
  }) async =>
      asMap(await post('/api/colonies/unlock', {
        'colony_code': code,
        'access_code': accessCode,
        'role': role,
      }));

  /// OWNER 17 Dec, the flow: after the society code the app asks "are you admin?". A guard and a
  /// resident sign in with the ID the admin issued at enrolment plus its PIN; the server decides
  /// the role from that ID, so the app cannot pick a wider door than the person was given.
  static Future<Map<String, dynamic>> colonyLogin(String colonyCode, String loginId, String pin) async =>
      asMap(await post('/api/colony/login', {'colony_code': colonyCode, 'login_id': loginId, 'pin': pin}));

  /// Admin only: enrol a resident or a guard with room number, photo and ID proof, and get back
  /// the unique ID and PIN to hand over.
  static Future<Map<String, dynamic>> enrollPerson({
    required String role,
    required String name,
    String phone = '',
    String unit = '',
    String block = '',
    String gate = '',
    String photo = '',
    String photoPng = '',
    String idProof = '',
  }) async =>
      asMap(await post('/api/society-panel/enroll', {
        'role': role,
        'name': name,
        'phone': phone,
        'unit': unit,
        'block': block,
        'gate': gate,
        'photo': photo,
        'photo_png': photoPng,
        'id_proof': idProof,
      }));

  static Future<List<dynamic>> credentials({String role = ''}) async =>
      asList(await get('/api/society-panel/credentials${role.isEmpty ? '' : '?role=$role'}'));

  static Future<Map<String, dynamic>> reissuePin(String credentialId) async =>
      asMap(await post('/api/society-panel/credentials/$credentialId/reissue', {}));

  /// Every bill of this flat: maintenance, electricity, water, gas, housing tax, FASTag, challan.
  static Future<Map<String, dynamic>> bills({String unit = ''}) async =>
      asMap(await get('/api/bills${unit.isEmpty ? '' : '?unit=${Uri.encodeComponent(unit)}'}'));

  /* The alarm chain: board, siren and the acknowledgement that stops escalation. */

  static Future<Map<String, dynamic>> alarmBoard() async => asMap(await get('/api/alarms/board'));

  static Future<Map<String, dynamic>> alarmSiren() async => asMap(await get('/api/alarms/siren'));

  static Future<Map<String, dynamic>> alarmAck(String id, String by) async =>
      asMap(await post('/api/alarms/$id/ack', {'by': by}));

  static Future<Map<String, dynamic>> alarmSettings() async => asMap(await get('/api/alarms/settings'));

  static Future<Map<String, dynamic>> alarmSaveSettings(Map<String, dynamic> body) async =>
      asMap(await put('/api/alarms/settings', body));

  /* ---------------------------------------------------------------------
     The society's books: billing run, late fee, ledger, desk money, matching.
     OWNER 17 Dec: "thik hai ye sb features add kro".
     --------------------------------------------------------------------- */

  static Future<Map<String, dynamic>> booksSettings() async => asMap(await get('/api/books/settings'));

  static Future<Map<String, dynamic>> booksSaveSettings(Map<String, dynamic> body) async =>
      asMap(await put('/api/books/settings', body));

  static Future<Map<String, dynamic>> booksPreview(String period) async =>
      asMap(await get('/api/books/preview?period=${Uri.encodeComponent(period)}'));

  static Future<Map<String, dynamic>> booksRun(String period) async =>
      asMap(await post('/api/books/run', {'period': period}));

  static Future<Map<String, dynamic>> booksLateFees(String asOf) async =>
      asMap(await post('/api/books/late-fees', {'as_of': asOf}));

  static Future<Map<String, dynamic>> booksReport(String period) async =>
      asMap(await get('/api/books/report${period.isEmpty ? '' : '?period=${Uri.encodeComponent(period)}'}'));

  static Future<Map<String, dynamic>> booksLedger(String unit) async =>
      asMap(await get('/api/books/ledger?unit=${Uri.encodeComponent(unit)}'));

  static Future<List<dynamic>> booksUnmatched() async => asList(await get('/api/books/unmatched'));

  static Future<Map<String, dynamic>> booksMatch(String id, String unit) async =>
      asMap(await post('/api/books/unmatched/$id/match', {'unit': unit}));

  static Future<Map<String, dynamic>> booksOfflinePayment({
    required String unit,
    required double amount,
    String method = 'Cash',
    String reference = '',
    String note = '',
  }) async =>
      asMap(await post('/api/books/offline-payment', {
        'unit': unit,
        'amount': amount,
        'method': method,
        'reference': reference,
        'note': note,
      }));

  static Future<Map<String, dynamic>> booksStatement(String text) async =>
      asMap(await post('/api/books/statement', {'text': text}));

  static Future<Map<String, dynamic>> booksImportResidents(String csv) async =>
      asMap(await post('/api/books/import-residents', {'csv': csv}));

  static Future<List<dynamic>> booksAudit() async => asList(await get('/api/books/audit?limit=20'));

  static Future<Map<String, dynamic>> booksBackup() async => asMap(await post('/api/books/backup'));

  static Future<Map<String, dynamic>> booksBackupVerify() async => asMap(await get('/api/books/backup/verify'));

  /// Marks the bill paid and mints the numbered receipt in the same call.
  static Future<Map<String, dynamic>> payBill(String id, {String method = 'UPI', String paymentRef = ''}) async =>
      asMap(await post('/api/bills/pay', {'id': id, 'method': method, 'payment_ref': paymentRef}));

  // ---- Razorpay ---------------------------------------------------------------------------
  // The server prices every payment from what is actually owed, opens a Razorpay order, and only
  // marks a bill paid after it has confirmed the money with Razorpay. The app never sends an amount.

  /// Whether the gateway is configured, plus the colony's own-account state and the plan.
  static Future<Map<String, dynamic>> razorpayStatus() async => asMap(await get('/api/payments/razorpay/status'));

  /// Opens a Razorpay order for a bill, a clubhouse booking or the plan. Returns `checkout_url`
  /// (the page to open) and `order_ref` (what to poll).
  static Future<Map<String, dynamic>> razorpayOrder({
    required String purpose,
    String refId = '',
    String unit = '',
    int? flats,
    String name = '',
    String email = '',
    String phone = '',
  }) async =>
      asMap(await post('/api/payments/razorpay/order', {
        'purpose': purpose,
        if (refId.isNotEmpty) 'ref_id': refId,
        if (unit.isNotEmpty) 'unit': unit,
        if (flats != null) 'flats': flats,
        if (name.isNotEmpty) 'name': name,
        if (email.isNotEmpty) 'email': email,
        if (phone.isNotEmpty) 'phone': phone,
        'source': 'flutter_app',
      }));

  /// Tenant paperwork for the signed-in flat: agreement, police verification and NOC requests.
  static Future<Map<String, dynamic>> myTenancy() async => asMap(await get('/api/my/tenancy'));

  /// A resident asks the committee for an NOC (rent, sale, move). The flat comes from the token.
  static Future<Map<String, dynamic>> requestNoc({String kind = 'rent', String reason = '', int fee = 0}) async =>
      asMap(await post('/api/tenancy/nocs', {'kind': kind, 'reason': reason, 'fee': fee}));

  /// The committee's paperwork board: every flat with a flag, plus the counts.
  static Future<Map<String, dynamic>> tenancySummary() async => asMap(await get('/api/tenancy/summary'));
  static Future<List<dynamic>> tenancyUnits() async => asList(await get('/api/tenancy/units'));
  static Future<List<dynamic>> tenancyAgreements() async => asList(await get('/api/tenancy/agreements'));
  static Future<List<dynamic>> tenancyNocs() async => asList(await get('/api/tenancy/nocs'));

  static Future<Map<String, dynamic>> addTenancyAgreement(Map<String, dynamic> body) async =>
      asMap(await post('/api/tenancy/agreements', body));

  static Future<Map<String, dynamic>> addTenantVerification(Map<String, dynamic> body) async =>
      asMap(await post('/api/tenancy/verifications', body));

  static Future<Map<String, dynamic>> decideNoc(String id, {bool approve = true, String note = ''}) async =>
      asMap(await post('/api/tenancy/nocs/${Uri.encodeComponent(id)}/decide', {
        'decision': approve ? 'approved' : 'rejected',
        'decided_by': 'committee',
        'note': note,
      }));

  /// The gate asks about one flat before letting a tenant's guest in.
  static Future<Map<String, dynamic>> tenantCheck(String unit) async =>
      asMap(await get('/api/guard/tenant-check/${Uri.encodeComponent(unit)}'));

  /// The Hinglish committee copilot. Every number comes from the society's own data.
  static Future<Map<String, dynamic>> askCopilot(String question) async =>
      asMap(await post('/api/copilot/ask', {'question': question}));

  /// Water forecast, pump dry run and asset health in one call.
  static Future<Map<String, dynamic>> predictBoard() async => asMap(await get('/api/predict/board'));

  /// Alarm delivery: which channels are live, how many devices, how many attempts.
  static Future<Map<String, dynamic>> notifyStatus() async => asMap(await get('/api/notify/status'));

  /// Registers this phone for push, so an alarm reaches it even when the app is closed.
  static Future<Map<String, dynamic>> registerNotifyDevice(String token, {String platform = 'android'}) async =>
      asMap(await post('/api/notify/devices', {'token': token, 'platform': platform}));

  /// GST settings and the monthly stamp, so a registered society bills with tax.
  static Future<Map<String, dynamic>> gstSettings() async => asMap(await get('/api/gst/settings'));
  static Future<Map<String, dynamic>> stampGst(String period) async =>
      asMap(await post('/api/gst/stamp', {'period': period}));
  static Future<Map<String, dynamic>> gstr1(String period) async =>
      asMap(await get('/api/gst/gstr1?period=${Uri.encodeComponent(period)}'));

  /// How this society compares with the rest of the platform.
  static Future<Map<String, dynamic>> benchmark() async => asMap(await get('/api/benchmark'));

  /// The status of one order. This is also what settles a payment when the resident closed the
  /// browser after paying, because the server asks Razorpay directly.
  static Future<Map<String, dynamic>> razorpayOrderStatus(String orderRef) async =>
      asMap(await get('/api/payments/razorpay/order/${Uri.encodeComponent(orderRef)}'));

  /// Confirms a payment the app itself collected (signature checked, then fetched from Razorpay).
  static Future<Map<String, dynamic>> razorpayVerify({
    required String orderRef,
    required String paymentId,
    String signature = '',
  }) async =>
      asMap(await post('/api/payments/razorpay/verify', {
        'order_ref': orderRef,
        'razorpay_payment_id': paymentId,
        if (signature.isNotEmpty) 'razorpay_signature': signature,
      }));

  /// Every payment this colony has taken through the gateway.
  static Future<List<dynamic>> razorpayOrders() async => asList(await get('/api/payments/razorpay/orders'));

  /// The society's own Razorpay keys, so resident money can land in the colony's account.
  static Future<Map<String, dynamic>> saveRazorpaySocietyKeys({
    String keyId = '',
    String keySecret = '',
    bool? enabled,
  }) async =>
      asMap(await post('/api/payments/razorpay/society-keys', {
        if (keyId.isNotEmpty) 'key_id': keyId,
        if (keySecret.isNotEmpty) 'key_secret': keySecret,
        if (enabled != null) 'enabled': enabled,
      }));

  /// The full checkout page on the server, for a given order.
  static String razorpayCheckoutUrl(String orderRef) => '${ApiConfig.base}/pay/${Uri.encodeComponent(orderRef)}';

  /// The society's own collection account: UPI id (turned into a QR for the bill) and bank details.
  static Future<Map<String, dynamic>> paymentAccount() async => asMap(await get('/api/colony/payment'));

  static Future<Map<String, dynamic>> savePaymentAccount(Map<String, dynamic> body) async =>
      asMap(await put('/api/colony/payment', body));

  /// The exact `upi://pay?...` string for one bill, with the amount already filled in.
  static Future<Map<String, dynamic>> billUpi(String id) async =>
      asMap(await get('/api/bills/${Uri.encodeComponent(id)}/upi'));

  static Future<List<dynamic>> receipts() async => asList(await get('/api/receipts'));

  static Future<Map<String, dynamic>> receiptFor(String id) async =>
      asMap(await get('/api/bills/${Uri.encodeComponent(id)}/receipt'));

  /// The invoice PDF link for a receipt number (or a bill id when the receipt is not known).
  static String invoiceUrl({String receiptNo = '', String billId = ''}) => receiptNo.isNotEmpty
      ? scopedDownloadUrl('/api/receipts/${Uri.encodeComponent(receiptNo)}/invoice.pdf')
      : scopedDownloadUrl('/api/bills/${Uri.encodeComponent(billId)}/invoice.pdf');

  static Future<Map<String, dynamic>> createBill({
    required String unit,
    required String billType,
    required num amount,
    String dueDate = '',
    String provider = '',
    String reference = '',
    String residentName = '',
  }) async =>
      asMap(await post('/api/society-panel/bills', {
        'unit': unit,
        'bill_type': billType,
        'amount': amount,
        'due_date': dueDate,
        'provider': provider,
        'reference': reference,
        'resident_name': residentName,
      }));

  /// OWNER 17 Dec: links this device to the resident's own flat. The society's own
  /// record must match the flat and the phone, and the token that comes back is scoped
  /// to that flat, so the portal cannot read the whole colony's dues.
  static Future<Map<String, dynamic>> bindResidentFlat(String unit, String phone) async =>
      asMap(await post('/api/residents/bind', {'unit': unit, 'phone': phone}));

  /* ---------------------- alarms, notifications, policy ---------------------- */

  static Future<Map<String, dynamic>> notifications({int limit = 30}) async =>
      asMap(await get('/api/notifications?limit=$limit'));

  static Future<Map<String, dynamic>> colonyPolicy() async => asMap(await get('/api/colony/policy'));

  static Future<Map<String, dynamic>> setColonyPolicy(Map<String, dynamic> body) async =>
      asMap(await put('/api/colony/policy', body));

  static Future<Map<String, dynamic>> reportTamper(String deviceId, {String kind = 'VIEW_OBSTRUCTED', String note = ''}) async =>
      asMap(await post('/api/iot/devices/$deviceId/tamper', {'kind': kind, 'note': note}));

  static Future<Map<String, dynamic>> reportIncident(Map<String, dynamic> body) async =>
      asMap(await post('/api/security/incidents', body));

  static Future<Map<String, dynamic>> colonyProfile() async => asMap(await get('/api/colony/profile'));

  static Future<Map<String, dynamic>> colonyLive() async => asMap(await get('/api/colony/live'));

  static Future<void> resetDemoColony() async => post('/api/colony/demo/reset', {});

  /// Colony branding: the society's own logo, emblem, tagline and colours.
  static Future<Map<String, dynamic>> saveColonyBranding({
    String? logo,
    String? emblem,
    String? tagline,
    String? primaryColor,
    String? secondaryColor,
  }) async {
    final body = <String, dynamic>{};
    if (logo != null) body['logo'] = logo;
    if (emblem != null) body['emblem'] = emblem;
    if (tagline != null) body['tagline'] = tagline;
    if (primaryColor != null) body['primary_color'] = primaryColor;
    if (secondaryColor != null) body['secondary_color'] = secondaryColor;
    return asMap(await put('/api/colony/branding', body));
  }

  static Future<Map<String, dynamic>> clearColonyLogo() async =>
      asMap(await delete('/api/colony/logo'));

  /* --------------------------- device fabric --------------------------- */

  static Future<List<dynamic>> iotDevices() async => asList(await get('/api/iot/devices'));

  static Future<Map<String, dynamic>> iotSummary() async => asMap(await get('/api/iot/summary'));

  static Future<Map<String, dynamic>> iotCatalog({String? category, String? query}) async {
    final params = <String>[];
    if (category != null && category.isNotEmpty && category != 'all') {
      params.add('category=${Uri.encodeComponent(category)}');
    }
    if (query != null && query.isNotEmpty) params.add('q=${Uri.encodeComponent(query)}');
    final suffix = params.isEmpty ? '' : '?${params.join('&')}';
    return asMap(await get('/api/iot/catalog$suffix'));
  }

  static Future<List<dynamic>> iotEvents({String? deviceId, int limit = 30}) async {
    final params = <String>['limit=$limit'];
    if (deviceId != null) params.add('device_id=${Uri.encodeComponent(deviceId)}');
    return asList(await get('/api/iot/events?${params.join('&')}'));
  }

  static Future<Map<String, dynamic>> connectDevice(Map<String, dynamic> body) async =>
      asMap(await post('/api/iot/devices', body));

  static Future<Map<String, dynamic>> testDevice(String id) async =>
      asMap(await post('/api/iot/devices/$id/test'));

  static Future<Map<String, dynamic>> deviceCommand(String id, String command) async =>
      asMap(await post('/api/iot/devices/$id/command', {'command': command}));

  static Future<Map<String, dynamic>> updateDevice(String id, Map<String, dynamic> body) async =>
      asMap(await put('/api/iot/devices/$id', body));

  static Future<void> disconnectDevice(String id) async => delete('/api/iot/devices/$id');


  /* ------------------------------ cctv ------------------------------ */

  static Future<List<dynamic>> cameras() async => asList(await get('/api/cctv/cameras'));

  static Future<Map<String, dynamic>> addCamera(Map<String, dynamic> camera) async =>
      asMap(await post('/api/cctv/cameras', camera));

  static Future<Map<String, dynamic>> updateCamera(String id, Map<String, dynamic> patch) async =>
      asMap(await put('/api/cctv/cameras/$id', patch));

  static Future<void> deleteCamera(String id) async => delete('/api/cctv/cameras/$id');

  /* --------------------------- drone config --------------------------- */

  static Future<Map<String, dynamic>> droneConfig() async => asMap(await get('/api/drone/config'));

  static Future<Map<String, dynamic>> saveDroneConfig(Map<String, dynamic> config) async =>
      asMap(await put('/api/drone/config', config));
}

Map<String, dynamic> asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((k, v) => MapEntry('$k', v));
  return <String, dynamic>{};
}

List<dynamic> asList(dynamic value) {
  if (value is List) return value;
  if (value is Map && value['rows'] is List) return value['rows'] as List;
  return const [];
}
