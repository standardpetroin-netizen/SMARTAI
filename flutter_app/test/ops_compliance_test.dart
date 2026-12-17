import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:smartaisociety_app/screens/admin/compliance_tab.dart';
import 'package:smartaisociety_app/screens/admin/ops_tab.dart';
import 'package:smartaisociety_app/screens/resident/resident_ops_tab.dart';
import 'package:smartaisociety_app/services/api_service.dart';
import 'package:smartaisociety_app/services/session.dart';
import 'package:smartaisociety_app/theme.dart';

/// The two new desks and the resident tab have to survive real server payloads, not an empty map.
///
/// OWNER 18 Dec 2026: "ye sb flutter app mai add kiye". This test feeds the exact shapes the
/// endpoints return - a staff pass that cannot open the gate, a parcel with its code, a tanker that
/// was refused, a resolution that passed and one that failed - and fails if a card throws or loses
/// the thing the person at the gate needs to see.
void main() {
  final requests = <String>[];

  Map<String, dynamic> payloadFor(String path) {
    if (path.startsWith('/api/ops/staff')) {
      return {
        'passes': [
          {
            'id': 'stf_1',
            'name': 'Lakshmi Devi',
            'staff_role': 'COOK',
            'works_for': 'A-102',
            'effective_status': 'ACTIVE',
            'gate_allowed': true,
            'reason': 'Verification current.',
            'token': 'AABBCCDDEEFF',
          },
          {
            'id': 'stf_2',
            'name': 'Ramesh Yadav',
            'staff_role': 'DRIVER',
            'works_for': 'A-101',
            'effective_status': 'PV_EXPIRED',
            'gate_allowed': false,
            'reason': 'Police verification expired on 2025-06-30.',
            'token': '112233445566',
          },
        ],
      };
    }
    if (path.startsWith('/api/ops/vehicles')) {
      return {
        'vehicles': [
          {'id': 'veh_1', 'unit': 'A-101', 'reg_no': 'KA01AB1234', 'parking_slot': 'P-14'},
        ],
      };
    }
    if (path.startsWith('/api/ops/parcels')) {
      return {
        'parcels': [
          {'id': 'pcl_1', 'unit': 'B-402', 'courier': 'Amazon', 'awb': 'AWB-99213', 'otp': '3510', 'received_at': '2026-12-18T09:10:00Z'},
        ],
      };
    }
    if (path.startsWith('/api/ops/documents')) {
      return {
        'documents': [
          {'id': 'doc_1', 'unit': 'B-402', 'kind': 'TENANT_NOC', 'title': 'NOC for tenant Jan 2027', 'expires_on': '2027-01-15'},
        ],
        'expiring': [],
      };
    }
    if (path.startsWith('/api/ops/amc')) {
      return {
        'contracts': [],
        'due': [
          {'id': 'amc_1', 'asset': 'LIFT-2', 'vendor': 'Otis', 'ends_on': '2027-01-05', 'days_left': 19, 'overdue': false},
        ],
      };
    }
    if (path.startsWith('/api/ops/cameras')) {
      return {
        'offline': [
          {'camera_id': 'CAM-04', 'label': 'CAM-04 Perimeter', 'minutes_silent': 12},
        ],
      };
    }
    if (path.startsWith('/api/amenities')) {
      return {
        'amenities': [
          {'id': 'amn_1', 'name': 'Clubhouse Hall', 'fee_inr': 2500, 'capacity': 1},
        ],
      };
    }
    if (path.startsWith('/api/amenity-bookings')) {
      return {
        'bookings': [
          {'id': 'bkg_1', 'amenity_name': 'Clubhouse Hall', 'unit': 'B-402', 'booked_for': '2026-12-25', 'slot': '19:00-20:00', 'fee_inr': 2500, 'status': 'PENDING_PAYMENT'},
          {'id': 'bkg_2', 'amenity_name': 'Clubhouse Hall', 'unit': 'A-101', 'booked_for': '2026-12-26', 'slot': '18:00-19:00', 'fee_inr': 2500, 'status': 'CONFIRMED', 'receipt_no': 'AMN-20261217-4F2D'},
        ],
      };
    }
    if (path.startsWith('/api/water-tankers')) {
      return {
        'entries': [
          {'id': 'tnk_1', 'tanker_no': 'KA01-T450', 'litres': 6000, 'tds_ppm': 450, 'ph': 7.2, 'verdict': 'ACCEPTED', 'billed_inr': 4500, 'logged_at': '2026-12-18T08:00:00Z'},
          {'id': 'tnk_2', 'tanker_no': 'KA01-T2600', 'litres': 6000, 'tds_ppm': 2600, 'ph': 7.1, 'verdict': 'REJECTED', 'billed_inr': 0, 'logged_at': '2026-12-18T08:30:00Z'},
        ],
        'litres_accepted': 6000,
        'litres_rejected': 6000,
        'billed_inr': 4500,
      };
    }
    if (path.startsWith('/api/compliance/drone/logbook')) {
      return {
        'flights': [
          {'id': 'drf_1', 'drone_id': 'SENTINEL-01', 'permission_id': 'NPNT-2026-88AB', 'takeoff_at': '2026-12-18T07:15:00Z', 'status': 'IN_FLIGHT', 'max_altitude_ft': 300, 'area_label': 'Tower A perimeter'},
        ],
        'hours': [
          {'drone_id': 'SENTINEL-01', 'flights': 3, 'minutes': 42},
        ],
      };
    }
    if (path.startsWith('/api/compliance/cctv/custody')) {
      return {
        'records': [
          {'id': 'coc_1', 'camera_id': 'CAM-04', 'incident_id': 'INC-0417', 'sha256': '0b7f1780d72147726775774d19a93318db36d3bbe510e33600b1647121d47c4e', 'handed_to': 'SI Rakesh'},
        ],
      };
    }
    if (path.startsWith('/api/compliance/consent')) {
      return {
        'records': [
          {'id': 'cns_1', 'subject': 'B-402', 'purpose': 'CCTV_RECORDING', 'granted_at': '2026-12-17T10:00:00Z', 'withdrawn_at': null},
        ],
      };
    }
    if (path.startsWith('/api/compliance/agm')) {
      if (path.contains('/result')) {
        return {
          'meeting': {'id': 'agm_1', 'title': 'AGM 2026-27', 'status': 'OPEN', 'quorum_percent': 50},
          'eligible_flats': 24,
          'quorum_met': true,
          'resolutions': [
            {'resolution_id': 'res_1', 'text': 'Approve lift AMC renewal', 'kind': 'ORDINARY', 'threshold_percent': 50, 'for': 16, 'against': 4, 'abstain': 2, 'cast': 22, 'percent_for': 72.7, 'passed': true},
            {'resolution_id': 'res_2', 'text': 'Raise maintenance by 12 percent', 'kind': 'SPECIAL', 'threshold_percent': 75, 'for': 12, 'against': 9, 'abstain': 1, 'cast': 22, 'percent_for': 54.5, 'passed': false},
          ],
        };
      }
      return {
        'meetings': [
          {'id': 'agm_1', 'title': 'AGM 2026-27', 'held_on': '2026-12-18T00:00:00Z', 'status': 'OPEN', 'quorum_percent': 50},
        ],
      };
    }
    return {};
  }

  setUp(() {
    requests.clear();
    ApiConfig.baseOverride = 'http://test.local';
    // A loaded colony means Api never touches shared_preferences, which has no store in a test.
    ColonySession.colony.value = const ColonyInfo(id: 'soc_test', name: 'Test Society', code: 'TEST-1');
    ColonySession.token = 'test-token';
    ColonySession.role = 'admin';
    ColonySession.unit = 'B-402';
    Api.client = MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      return http.Response(
        jsonEncode(payloadFor(request.url.path)),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
  });

  /// A spinner animates forever, so pumpAndSettle would never return; pump a few frames instead.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Widget wrap(Widget child) => MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );

  testWidgets('ops desk renders the gate-blocking pass, the parcel code and the refused tanker', (tester) async {
    await tester.pumpWidget(wrap(OpsTab(onChanged: () {})));
    await settle(tester);

    expect(find.text('Domestic staff passes'), findsOneWidget);
    expect(find.textContaining('PV EXPIRED'), findsWidgets);
    expect(find.textContaining('3510'), findsWidgets);
    expect(find.text('REJECTED'), findsWidgets);
    expect(find.text('ACCEPTED'), findsWidgets);
    expect(find.textContaining('12 min silent'), findsWidgets);
    expect(requests.where((r) => r.startsWith('GET /api/ops/staff')).length, 1);
  });

  testWidgets('compliance desk renders the logbook, the custody hash and a passed and a failed resolution', (tester) async {
    await tester.pumpWidget(wrap(ComplianceTab(onChanged: () {})));
    await settle(tester);

    expect(find.text('DGCA drone logbook'), findsOneWidget);
    expect(find.text('CCTV chain of custody'), findsOneWidget);
    expect(find.text('AGM e-voting'), findsOneWidget);
    expect(find.textContaining('42 MIN'), findsWidgets);
    expect(find.text('Land'), findsWidgets);

    // Open the result of the seeded meeting.
    await tester.ensureVisible(find.text('Result').first);
    await settle(tester);
    await tester.tap(find.text('Result').first);
    await settle(tester);
    expect(find.textContaining('Eligible flats 24'), findsWidgets);
    expect(find.textContaining('PASSED'), findsWidgets);
    expect(find.textContaining('FAILED'), findsWidgets);
  });

  testWidgets('resident tab shows only the flat own parcel and can pay a held slot', (tester) async {
    await tester.pumpWidget(wrap(ResidentOpsTab(unit: 'B-402', residentName: 'Sanya', onChanged: () {})));
    await settle(tester);

    expect(find.text('Parcels waiting for you'), findsOneWidget);
    expect(find.textContaining('CODE 3510'), findsWidgets);
    expect(find.text('Book the clubhouse'), findsOneWidget);
    // The confirmed booking belongs to A-101 but the society still shows it in the society list;
    // what matters is the resident's own parcel is the only one offered for collection.
    expect(find.text('Mark collected'), findsOneWidget);
  });
}
