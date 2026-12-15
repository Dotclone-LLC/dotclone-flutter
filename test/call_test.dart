import 'dart:convert';

import 'package:dotclone/dotclone.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const key = 'pk_live_testtesttest';

/// Answers like Dotclone's call endpoints, inside the test. No network, no real calls.
/// (Widget tests block real HTTP, so this uses http's MockClient.)
class FakeCallServer {
  final requests = <Map<String, dynamic>>[];
  String verification = 'press_1';
  bool enabled = true;
  bool open = true;
  int polls = 0;

  final String baseUrl = 'wss://api.example.test';

  late final http.Client client = MockClient((req) async {
    final path = req.url.path;
    final body = req.method == 'POST' ? jsonDecode(req.body) as Map<String, dynamic> : <String, dynamic>{};
    http.Response send(int code, Map<String, Object?> data) =>
        http.Response(jsonEncode(data), code, headers: {'content-type': 'application/json'});

    expect(req.url.origin, 'https://api.example.test');
    final pk = req.url.queryParameters['public_key'] ?? body['public_key'];
    if (pk != key) return send(401, {'error': 'Invalid public key.', 'error_code': 'INVALID_KEY'});
    if (path == '/api/v1/widget/config/') {
      return send(200, {
        'call': enabled
            ? {
                'enabled': true,
                'verification': verification,
                'consent_text': 'I agree to a call from Acme.',
                'countries': [
                  {'code': 'KE', 'dial_code': '+254'},
                  {'code': 'US', 'dial_code': '+1'},
                ],
                'open_now': open,
                'hours': {'start': '09:00', 'end': '17:00', 'timezone': 'Africa/Nairobi'},
              }
            : {'enabled': false},
      });
    }
    if (path == '/api/v1/widget/call/' && req.method == 'POST') {
      requests.add(body);
      if (body['consent'] != true) {
        return send(400, {'error': 'Please agree first.', 'error_code': 'CONSENT_REQUIRED'});
      }
      if ((body['phone'] as String).startsWith('999')) {
        return send(429, {'error': 'Too many requests.', 'error_code': 'TOO_MANY'});
      }
      return send(201, {'request_id': 'r1', 'status': verification == 'sms_code' ? 'code_sent' : 'calling'});
    }
    if (path == '/api/v1/widget/call/r1/verify/') {
      if (body['code'] != '123456') {
        return send(400, {'error': 'That code is not right.', 'error_code': 'WRONG_CODE'});
      }
      return send(200, {'request_id': 'r1', 'status': 'calling'});
    }
    if (path == '/api/v1/widget/call/r1/') {
      polls++;
      return send(200, {'request_id': 'r1', 'status': polls >= 2 ? 'connected' : 'calling'});
    }
    return send(404, {'error': 'Not found'});
  });
}

void main() {
  late FakeCallServer server;

  setUp(() => server = FakeCallServer());

  test('turns a ws base URL into http', () {
    expect(httpBaseUrl('wss://api.dotclone.com/'), 'https://api.dotclone.com');
    expect(httpBaseUrl('ws://127.0.0.1:8000'), 'http://127.0.0.1:8000');
  });

  test('refuses secret keys', () {
    expect(() => DotcloneCall(publicKey: 'sk_live_x', agentId: '7'), throwsA(isA<DotcloneChatException>()));
  });

  test('reads the config', () async {
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    final c = await calls.getConfig();
    expect(c.enabled, isTrue);
    expect(c.smsCode, isFalse);
    expect(c.countries.map((x) => x.code), ['KE', 'US']);
    expect(c.consentText, 'I agree to a call from Acme.');
    server.enabled = false;
    expect((await calls.getConfig()).enabled, isFalse);
    calls.close();
  });

  test('requests a call and watches it connect', () async {
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    final r = await calls.requestCall(phone: '0712345678', country: 'KE', consent: true);
    expect(r.status, CallStatus.calling);
    expect(server.requests.single['consent'], isTrue);
    expect(server.requests.single['agent_id'], '7');
    final seen = await calls.watch(r.requestId, every: const Duration(milliseconds: 10)).toList();
    expect(seen, [CallStatus.calling, CallStatus.connected]);
    calls.close();
  });

  test('errors carry a code', () async {
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    await expectLater(
      calls.requestCall(phone: '999123', country: 'US', consent: true),
      throwsA(isA<DotcloneCallException>().having((e) => e.code, 'code', 'TOO_MANY')),
    );
    server.verification = 'sms_code';
    final r = await calls.requestCall(phone: '0712345678', country: 'KE', consent: true);
    expect(r.status, CallStatus.codeSent);
    await expectLater(
      calls.verifyCode('r1', '000000'),
      throwsA(isA<DotcloneCallException>().having((e) => e.code, 'code', 'WRONG_CODE')),
    );
    expect((await calls.verifyCode('r1', '123456')).status, CallStatus.calling);
    calls.close();
  });

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('call form: consent first, then calling', (tester) async {
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    final config = await tester.runAsync(calls.getConfig);
    await tester.pumpWidget(app(DotcloneCallView(calls: calls, config: config)));
    expect(find.text('I agree to a call from Acme.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '0712345678');
    await tester.tap(find.text('Call me'));
    await tester.pump();
    expect(find.text('Please tick the box first.'), findsOneWidget);
    expect(server.requests, isEmpty);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Call me'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.textContaining('press 1'), findsOneWidget);
    expect(server.requests.single['country'], 'KE');
    await tester.pumpWidget(const SizedBox());
    calls.close();
  });

  testWidgets('closed hours and calls turned off', (tester) async {
    server.open = false;
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    var config = await tester.runAsync(calls.getConfig);
    await tester.pumpWidget(app(DotcloneCallView(calls: calls, config: config)));
    expect(find.textContaining("We're closed right now. Call hours: 09:00–17:00"), findsOneWidget);

    server.enabled = false;
    config = await tester.runAsync(calls.getConfig);
    await tester.pumpWidget(app(DotcloneCallView(key: UniqueKey(), calls: calls, config: config)));
    expect(find.text("Calls aren't available right now."), findsOneWidget);
    calls.close();
  });

  testWidgets('theme colors the call button', (tester) async {
    final calls = DotcloneCall(publicKey: key, agentId: '7', baseUrl: server.baseUrl, httpClient: server.client);
    final config = await tester.runAsync(calls.getConfig);
    await tester.pumpWidget(app(DotcloneCallView(
      calls: calls,
      config: config,
      theme: const DotcloneChatTheme(color: Color(0xFF0E9F6E), buttonRadius: 4),
      labels: const DotcloneCallLabels(callButton: 'Appelez-moi'),
    )));
    final button = tester.widget<FilledButton>(find.ancestor(of: find.text('Appelez-moi'), matching: find.byWidgetPredicate((w) => w is FilledButton)));
    expect(button.style!.backgroundColor!.resolve({}), const Color(0xFF0E9F6E));
    calls.close();
  });
}
