import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:smartaisociety_app/screens/gate_delivery_screen.dart';
import 'package:smartaisociety_app/screens/resident/delivery_gate_card.dart';
import 'package:smartaisociety_app/services/api_service.dart';
import 'package:smartaisociety_app/services/session.dart';
import 'package:smartaisociety_app/theme.dart';

/// The delivery gate has to show the guard the three things the owner asked for - the delivery boy's
/// photo, the order and the flat - and it must never print the OTP on the guard's screen, because the
/// whole check is that the boy asks the resident for it.
///
/// OWNER 18 Dec 2026: "guard ko ye details mil jata hai ki delivery boy order kaha le kr jaa raha hai,
/// aur delivery boy se otp maang kr match kr ke usse jane deta hai, guard ke pass delivery boy ka
/// photo v hota hai app mai."
/// A pulsing dot animates forever, so pumpAndSettle never returns: pump a few frames instead.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  const onePixelPng =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

  Map<String, dynamic> pass({
    required String id,
    required String status,
    String order = 'ZOM-88421',
    String unit = 'B-101',
    String resident = 'Vivaan Agarwal',
    String item = '1 large pizza + garlic bread',
    String photo = onePixelPng,
  }) =>
      {
        'id': id,
        'unit': unit,
        'resident_name': resident,
        'carrier': 'Zomato',
        'order_ref': order,
        'item_desc': item,
        'permission': 'Doorstep',
        'agent_name': 'Sunil Yadav',
        'agent_phone': '+91 98765 43210',
        'photo': photo,
        'has_photo': photo.isNotEmpty,
        'status': status,
        'otp_required': status == 'AWAITING_OTP',
        'otp_expired': false,
        'attempts_left': 4,
        'otp_expires_at': '2026-12-18T09:10:00.000Z',
        'gate': 'Gate 02',
        'guard_name': 'Ravi Kumar',
        'rejection_reason': '',
        'created_at': '2026-12-18T08:40:00.000Z',
        'admitted_at': status == 'ADMITTED' ? '2026-12-18T08:45:00.000Z' : '',
        'delivered_at': '',
      };

  setUp(() {
    ApiConfig.baseOverride = 'http://gate.test';
    ColonySession.colony.value = const ColonyInfo(id: 'soc_test', name: 'Test Society', code: 'TEST-1');
    ColonySession.token = 'test-token';
    ColonySession.role = 'admin';
    ColonySession.unit = 'B-101';
    Api.client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/gate/delivery/queue') {
        return http.Response(
          jsonEncode({
            'passes': [
              pass(id: 'dlv_wait', status: 'AWAITING_OTP'),
              pass(id: 'dlv_in', status: 'ADMITTED', order: 'AMZ-90233', unit: 'M-203', resident: 'Kabir Sethi', item: 'Bluetooth speaker'),
            ],
            'summary': {
              'today': {'awaiting_otp': 1, 'admitted': 1, 'rejected': 0, 'delivered': 0, 'expired': 0, 'total': 2},
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/gate/agents') {
        return http.Response(
          jsonEncode({
            'agents': [
              {
                'id': 'agt_1',
                'agency': 'Zomato',
                'agent_name': 'Sunil Yadav',
                'phone': '+91 98765 43210',
                'badge_no': 'ZOM-4412',
                'photo': onePixelPng,
                'has_photo': true,
                'status': 'ACTIVE',
                'blocked_reason': '',
                'entries_count': 7,
              },
              {
                'id': 'agt_2',
                'agency': 'BlueDart',
                'agent_name': 'Imran Khan',
                'phone': '+91 90000 11111',
                'badge_no': 'BD-77',
                'photo': '',
                'has_photo': false,
                'status': 'BLOCKED',
                'blocked_reason': 'Misbehaved with a resident',
                'entries_count': 2,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/gate/delivery/mine') {
        return http.Response(
          jsonEncode({
            'unit': 'B-101',
            'passes': [
              {...pass(id: 'dlv_wait', status: 'AWAITING_OTP'), 'otp': '7022'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(jsonEncode({'error': 'unexpected $path'}), 404);
    });
  });

  tearDown(() {
    Api.client = http.Client();
    ApiConfig.baseOverride = null;
  });

  testWidgets('guard sees the boy, the order, the flat and an OTP box, but never the code', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: GateDeliveryScreen(guardName: 'Ravi Kumar')));
    await settle(tester);

    // Who is at the barrier and which order it is.
    expect(find.textContaining('Zomato · ZOM-88421'), findsOneWidget);
    expect(find.textContaining('1 large pizza'), findsOneWidget);
    // Which flat it is going to.
    expect(find.textContaining('Flat B-101 · Vivaan Agarwal'), findsOneWidget);
    // The OTP box the guard types into (the field label is uppercased by the kit).
    expect(find.text('DELIVERY BOY SE OTP LEIN'), findsWidgets);
    // The roster, with a blocked boy called out.
    expect(find.textContaining('Sunil Yadav · Zomato'), findsOneWidget);
    expect(find.textContaining('Blocked: Misbehaved'), findsOneWidget);
    // The code itself must not be on this screen.
    expect(find.text('7022'), findsNothing);
    expect(find.textContaining('7022'), findsNothing);
  });

  testWidgets('a refused delivery shows its reason instead of an OTP box', (tester) async {
    Api.client = MockClient((request) async {
      if (request.url.path == '/api/gate/delivery/queue') {
        return http.Response(
          jsonEncode({
            'passes': [
              {
                ...pass(id: 'dlv_no', status: 'REJECTED'),
                'rejection_reason': 'Resident ne mana kiya',
              },
            ],
            'summary': {
              'today': {'awaiting_otp': 0, 'admitted': 0, 'rejected': 1, 'delivered': 0, 'expired': 0, 'total': 1},
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(jsonEncode({'agents': []}), 200, headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(const MaterialApp(home: GateDeliveryScreen(guardName: 'Ravi Kumar')));
    await settle(tester);

    expect(find.textContaining('Refused: Resident ne mana kiya'), findsOneWidget);
    expect(find.text('DELIVERY BOY SE OTP LEIN'), findsNothing);
  });

  testWidgets('the resident sees the code big enough to read out at the door', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ResidentDeliveryGateCard(unit: 'B-101')))));
    await settle(tester);

    expect(find.text('GATE OTP'), findsOneWidget);
    expect(find.text('7022'), findsOneWidget);
    expect(find.textContaining('Zomato · ZOM-88421'), findsOneWidget);
    expect(find.textContaining('4 koshish baaki'), findsOneWidget);
  });
}
