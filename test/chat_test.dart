import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dotclone/dotclone.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const key = 'pk_live_testtesttest';

/// A local WebSocket server that speaks like the Dotclone chat server. No AI.
class FakeServer {
  late HttpServer _http;
  final received = <Map<String, dynamic>>[];
  final sockets = <WebSocket>[];
  int connections = 0;
  bool refuse = false; // refuse the handshake, like the real server for a bad key
  String? startError;

  String get baseUrl => 'ws://127.0.0.1:${_http.port}';

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _http.listen((req) async {
      connections++;
      final agent = req.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (refuse || req.uri.queryParameters['public_key'] != key || agent != '7') {
        req.response.statusCode = 403;
        await req.response.close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      sockets.add(ws);
      ws.add(jsonEncode({'type': 'connected', 'workflow_id': '7', 'workflow_name': 'Shop bot'}));
      ws.listen((raw) async {
        final m = jsonDecode(raw as String) as Map<String, dynamic>;
        received.add(m);
        switch (m['type']) {
          case 'start':
            if (startError != null) {
              ws.add(jsonEncode({'type': 'error', 'message': startError}));
              return;
            }
            ws.add(jsonEncode({'type': 'session_started', 'session_id': 'chat_$connections'}));
            ws.add(jsonEncode({'type': 'message', 'role': 'assistant', 'content': 'Hi! How can I help?'}));
          case 'message':
            ws.add(jsonEncode({'type': 'typing_start'}));
            await Future<void>.delayed(const Duration(milliseconds: 20));
            ws.add(jsonEncode({'type': 'typing_end'}));
            ws.add(jsonEncode({'type': 'message', 'role': 'assistant', 'content': 'echo: ${m['content']}'}));
          case 'end':
            ws.add(jsonEncode({'type': 'session_ended', 'reason': m['reason']}));
        }
      });
    });
  }

  Future<void> stop() => _http.close(force: true);
}

Future<void> waitFor(bool Function() ok, {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeServer server;

  setUp(() async {
    server = FakeServer();
    await server.start();
  });
  tearDown(() => server.stop());

  test('refuses secret keys and bad options', () {
    expect(() => checkPublicKey('sk_live_abc'), throwsA(isA<DotcloneChatException>()));
    expect(() => DotcloneChat(publicKey: 'sk_live_abc', agentId: 1), throwsA(isA<DotcloneChatException>()));
    expect(() => DotcloneChat(publicKey: '', agentId: 1), throwsA(isA<DotcloneChatException>()));
    expect(() => DotcloneChat(publicKey: 'abc', agentId: 1), throwsA(isA<DotcloneChatException>()));
    expect(() => DotcloneChat(publicKey: key, agentId: ''), throwsA(isA<DotcloneChatException>()));
    expect(() => DotcloneChat(publicKey: key, agentId: 1, baseUrl: 'https://x'), throwsA(isA<DotcloneChatException>()));
  });

  test('builds the right URL', () {
    final c = DotcloneChat(publicKey: key, agentId: 'a b', baseUrl: 'ws://h:1/');
    expect(c.url.toString(), 'ws://h:1/ws/chat/a%20b/?public_key=pk_live_testtesttest');
    expect(DotcloneChat(publicKey: key, agentId: 5).url.toString(), startsWith('wss://api.dotclone.com/ws/chat/5/'));
  });

  test('connects, starts with the customer, chats, ends', () async {
    final chat = DotcloneChat(
      publicKey: key,
      agentId: 7,
      baseUrl: server.baseUrl,
      customer: const ChatCustomer(id: 'u1', name: 'Ann', email: 'ann@example.test'),
      metadata: {'plan': 'pro'},
    );
    final events = <String>[];
    chat.events.listen((m) => events.add(m.content));
    final id = await chat.connect();
    expect(id, 'chat_1');
    expect(chat.agentName, 'Shop bot');
    expect(server.received.first, {
      'type': 'start',
      'customer_id': 'u1',
      'customer_name': 'Ann',
      'customer_email': 'ann@example.test',
      'metadata': {'source': 'flutter_sdk', 'plan': 'pro'},
      'session_vars': <String, dynamic>{},
    });
    await waitFor(() => events.isNotEmpty);
    chat.send('  Do you ship to Kenya?  ');
    expect(chat.isWaiting, isTrue);
    await waitFor(() => events.length == 2);
    expect(events, ['Hi! How can I help?', 'echo: Do you ship to Kenya?']);
    expect(chat.messages.map((m) => '${m.role.name}:${m.content}'), [
      'assistant:Hi! How can I help?',
      'user:Do you ship to Kenya?',
      'assistant:echo: Do you ship to Kenya?',
    ]);
    expect(chat.isWaiting, isFalse);
    expect(chat.isTyping, isFalse);
    await chat.end();
    expect(server.received.last, {'type': 'end', 'reason': 'user_ended'});
    expect(chat.status, ChatStatus.ended);
    chat.dispose();
  });

  test('a refused connection fails at once with a clear message', () async {
    final chat = DotcloneChat(publicKey: key, agentId: 999, baseUrl: server.baseUrl);
    await expectLater(chat.connect(), throwsA(isA<DotcloneChatException>()
        .having((e) => e.message, 'message', contains('Check the public key and agent id'))));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(server.connections, 1);
    expect(chat.status, ChatStatus.failed);
    chat.dispose();
  });

  test('server refusal at start rejects with its message', () async {
    server.startError = "Sorry, this chat isn't available right now.";
    final chat = DotcloneChat(publicKey: key, agentId: 7, baseUrl: server.baseUrl);
    await expectLater(chat.connect(), throwsA(isA<DotcloneChatException>()));
    expect(chat.lastError, contains("isn't available"));
    chat.dispose();
  });

  test('send before connect throws', () {
    final chat = DotcloneChat(publicKey: key, agentId: 7, baseUrl: server.baseUrl);
    expect(() => chat.send('hi'), throwsA(isA<DotcloneChatException>()));
    chat.dispose();
  });

  test('reconnects with a new chat and adds a note', () async {
    final chat = DotcloneChat(publicKey: key, agentId: 7, baseUrl: server.baseUrl);
    await chat.connect();
    await server.sockets.first.close(1011);
    await waitFor(() => chat.status == ChatStatus.reconnecting);
    await waitFor(() => chat.status == ChatStatus.ready && chat.sessionId == 'chat_2');
    expect(chat.messages.where((m) => m.role == ChatRole.note).map((m) => m.content), ['New conversation']);
    chat.dispose();
  });

  testWidgets('DotcloneChatView shows the chat and sends', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DotcloneChatView(
            publicKey: key,
            agentId: 7,
            baseUrl: server.baseUrl,
            welcomeMessage: 'Welcome!',
          ),
        ),
      ));
      await waitFor(() => server.received.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.text('Welcome!'), findsOneWidget);
      expect(find.text('Hi! How can I help?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      expect(find.text('hello'), findsOneWidget);
      await waitFor(() => server.received.any((m) => m['type'] == 'message'));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('echo: hello'), findsOneWidget);
      // Removing the view ends its chat.
      await tester.pumpWidget(const SizedBox());
      await waitFor(() => server.received.any((m) => m['type'] == 'end'));
    });
  });

  testWidgets('DotcloneChatView with a secret key shows "unavailable" and never connects', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DotcloneChatView(publicKey: 'sk_live_oops', agentId: 7, baseUrl: server.baseUrl)),
    ));
    expect(find.textContaining("isn't available"), findsOneWidget);
    expect(server.connections, 0);
  });
}
