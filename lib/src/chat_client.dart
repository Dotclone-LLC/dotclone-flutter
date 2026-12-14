import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// The package version.
const String dotcloneVersion = '0.1.0';

/// The default chat server.
const String defaultChatBaseUrl = 'wss://api.dotclone.com';

/// Who wrote a message.
enum ChatRole {
  /// The AI agent.
  assistant,

  /// The person using your app.
  user,

  /// A note from this package, e.g. "New conversation" after a reconnect.
  note,
}

/// One message in the chat.
@immutable
class ChatMessage {
  const ChatMessage({required this.role, required this.content, required this.timestamp});

  final ChatRole role;
  final String content;
  final DateTime timestamp;

  @override
  String toString() => 'ChatMessage(${role.name}: $content)';
}

/// Where the chat connection is.
enum ChatStatus { idle, connecting, ready, reconnecting, ended, failed }

/// Who is chatting, if you know. Shown in your Dotclone chat log.
@immutable
class ChatCustomer {
  const ChatCustomer({this.id, this.name, this.email});

  final String? id;
  final String? name;
  final String? email;
}

/// Thrown for setup mistakes and when a chat can't start.
class DotcloneChatException implements Exception {
  DotcloneChatException(this.message);

  final String message;

  @override
  String toString() => 'DotcloneChatException: $message';
}

/// Opens a WebSocket. Replace it in tests or to add headers.
typedef WebSocketConnector = WebSocketChannel Function(Uri uri);

/// Checks that [key] is a public key (pk_live_...). Returns it trimmed.
String checkPublicKey(String key) {
  final k = key.trim();
  if (k.isEmpty) throw DotcloneChatException('A public key (pk_live_...) is required.');
  if (k.startsWith('sk_')) {
    throw DotcloneChatException(
      'That is a SECRET key (sk_...). Never put it in an app: anyone could read it. '
      'Use the public key (pk_live_...) from Dotclone > API Keys instead.',
    );
  }
  if (!k.startsWith('pk_')) throw DotcloneChatException('The public key should start with pk_live_.');
  return k;
}

/// A chat with a Dotclone AI agent, using the agent's PUBLIC key.
///
/// ```dart
/// final chat = DotcloneChat(publicKey: 'pk_live_...', agentId: '123');
/// await chat.connect();
/// chat.send('Hello!');
/// ```
///
/// It is a [ChangeNotifier]: [messages], [status], [isTyping] and [lastError]
/// change as the chat goes on. [events] gives each agent message as it arrives.
/// Call [dispose] when you are done.
class DotcloneChat extends ChangeNotifier {
  DotcloneChat({
    required String publicKey,
    required Object agentId,
    String baseUrl = defaultChatBaseUrl,
    this.customer,
    Map<String, Object?>? metadata,
    Map<String, Object?>? sessionVars,
    this.reconnect = true,
    WebSocketConnector? connector,
  })  : publicKey = checkPublicKey(publicKey),
        agentId = agentId.toString().trim(),
        baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        metadata = {'source': 'flutter_sdk', ...?metadata},
        sessionVars = {...?sessionVars},
        _connector = connector ?? ((uri) => WebSocketChannel.connect(uri)) {
    if (this.agentId.isEmpty) throw DotcloneChatException('agentId is required.');
    if (!RegExp(r'^wss?://').hasMatch(this.baseUrl)) {
      throw DotcloneChatException('baseUrl must start with wss:// or ws://');
    }
  }

  static const int _maxRetries = 5;

  final String publicKey;
  final String agentId;
  final String baseUrl;
  final ChatCustomer? customer;
  final Map<String, Object?> metadata;
  final Map<String, Object?> sessionVars;

  /// Start a new chat by itself if the connection drops.
  final bool reconnect;

  final WebSocketConnector _connector;

  final List<ChatMessage> _messages = [];
  final StreamController<ChatMessage> _events = StreamController<ChatMessage>.broadcast();

  ChatStatus _status = ChatStatus.idle;
  bool _typing = false;
  String? _lastError;
  String? _sessionId;
  String? _agentName;
  int _sessions = 0;

  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _retryTimer;
  int _retries = 0;
  bool _wantOpen = false;
  bool _disposed = false;
  Completer<String>? _pending;

  /// Every message so far, oldest first (yours, the agent's and notes).
  List<ChatMessage> get messages => List.unmodifiable(_messages);

  /// The agent's messages as they arrive.
  Stream<ChatMessage> get events => _events.stream;

  ChatStatus get status => _status;

  /// True while the agent is writing a reply.
  bool get isTyping => _typing;

  /// The last error to show the user, e.g. "Please wait a moment before sending again."
  String? get lastError => _lastError;

  /// The current chat's id, once it has started.
  String? get sessionId => _sessionId;

  /// The agent's name, once connected.
  String? get agentName => _agentName;

  /// True while waiting for the agent's reply.
  bool get isWaiting => _waiting;
  bool _waiting = false;

  Uri get url => Uri.parse(
        '$baseUrl/ws/chat/${Uri.encodeComponent(agentId)}/?public_key=${Uri.encodeQueryComponent(publicKey)}',
      );

  /// Connects and starts a chat. Completes with the chat's id.
  Future<String> connect() {
    if (_disposed) return Future.error(DotcloneChatException('This chat was disposed.'));
    if (_status == ChatStatus.ready && _sessionId != null) return Future.value(_sessionId);
    final pending = _pending ??= Completer<String>();
    if (_ws == null && _retryTimer == null) {
      _wantOpen = true;
      _retries = 0;
      _open(ChatStatus.connecting);
    }
    return pending.future;
  }

  void _setStatus(ChatStatus s) {
    if (_status == s) return;
    _status = s;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _open(ChatStatus status) {
    _retryTimer = null;
    _setStatus(status);
    var started = false;
    final WebSocketChannel ws;
    try {
      ws = _connector(url);
    } catch (e) {
      _fail('Could not connect: $e');
      return;
    }
    _ws = ws;
    // A refused handshake is also reported through the stream's onDone below;
    // catch it here too, or apps would see an unhandled error.
    ws.ready.then<void>((_) {}, onError: (Object _) {});
    _sub = ws.stream.listen(
      (raw) {
        Object? data;
        try {
          data = jsonDecode(raw is String ? raw : utf8.decode(raw as List<int>));
        } catch (_) {
          return;
        }
        if (data is! Map) return;
        if (data['type'] == 'session_started') started = true;
        _handle(data, ws);
      },
      onError: (Object _) {},
      onDone: () {
        if (!identical(_ws, ws)) return;
        _ws = null;
        _sub = null;
        _sessionId = null;
        _setTyping(false);
        _waiting = false;
        if (!_wantOpen) return;
        if (!started && status == ChatStatus.connecting) {
          // Closed before a chat could start: wrong key, wrong agent id, or the
          // agent belongs to another account. Retrying won't help.
          _fail('The chat could not connect. Check the public key and agent id.');
          return;
        }
        if (reconnect && _retries < _maxRetries) {
          _retries += 1;
          _setStatus(ChatStatus.reconnecting);
          final wait = Duration(milliseconds: math.min(1000 * math.pow(2, _retries - 1).toInt(), 15000));
          _retryTimer = Timer(wait, () => _open(ChatStatus.reconnecting));
        } else {
          _fail('The connection was lost.');
        }
      },
      cancelOnError: false,
    );
  }

  void _handle(Map<dynamic, dynamic> data, WebSocketChannel ws) {
    switch (data['type']) {
      case 'connected':
        final name = data['workflow_name'];
        _agentName = name is String ? name : null;
        ws.sink.add(jsonEncode({
          'type': 'start',
          if (customer?.id != null) 'customer_id': customer!.id,
          if (customer?.name != null) 'customer_name': customer!.name,
          if (customer?.email != null) 'customer_email': customer!.email,
          'metadata': metadata,
          'session_vars': sessionVars,
        }));
        _notify();
      case 'session_started':
        _sessionId = '${data['session_id']}';
        _retries = 0;
        _lastError = null;
        if (_sessions++ > 0) {
          // A new chat after a dropped connection: the agent does not
          // remember the earlier messages.
          _messages.add(ChatMessage(role: ChatRole.note, content: 'New conversation', timestamp: DateTime.now()));
        }
        _setStatus(ChatStatus.ready);
        _notify();
        final p = _pending;
        _pending = null;
        if (p != null && !p.isCompleted) p.complete(_sessionId);
      case 'message':
        final content = data['content'];
        if (content is! String) return;
        final msg = ChatMessage(
          role: data['role'] == 'user' ? ChatRole.user : ChatRole.assistant,
          content: content,
          timestamp: DateTime.tryParse('${data['timestamp']}') ?? DateTime.now(),
        );
        _messages.add(msg);
        _typing = false;
        _waiting = false;
        if (!_events.isClosed) _events.add(msg);
        _notify();
      case 'typing_start':
        _setTyping(true);
      case 'typing_end':
        _setTyping(false);
      case 'error':
        final m = data['message'];
        _lastError = m is String ? m : 'Something went wrong.';
        _waiting = false;
        _typing = false;
        if (_sessionId == null && _pending != null) {
          // Refused before the chat started (no credits, too many chats).
          _fail(_lastError!);
          ws.sink.close();
        }
        _notify();
    }
  }

  void _setTyping(bool on) {
    if (_typing == on) return;
    _typing = on;
    _notify();
  }

  void _fail(String message) {
    _wantOpen = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _lastError = message;
    _setStatus(ChatStatus.failed);
    final p = _pending;
    _pending = null;
    if (p != null && !p.isCompleted) p.completeError(DotcloneChatException(message));
    _notify();
  }

  /// Sends the user's message. Call [connect] first (and wait for it).
  void send(String text) {
    final content = text.trim();
    if (content.isEmpty) return;
    final ws = _ws;
    if (ws == null || _status != ChatStatus.ready) {
      throw DotcloneChatException('The chat is not connected yet. Wait for connect() first.');
    }
    ws.sink.add(jsonEncode({'type': 'message', 'content': content}));
    _messages.add(ChatMessage(role: ChatRole.user, content: content, timestamp: DateTime.now()));
    _lastError = null;
    _waiting = true;
    _notify();
  }

  /// Ends the chat (the agent's summary and your webhooks run), then disconnects.
  Future<void> end({String reason = 'user_ended'}) async {
    final ws = _ws;
    _wantOpen = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (ws != null && _sessionId != null) {
      ws.sink.add(jsonEncode({'type': 'end', 'reason': reason}));
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    await _closeSocket();
    _setStatus(ChatStatus.ended);
  }

  Future<void> _closeSocket() async {
    final ws = _ws;
    _ws = null;
    _sessionId = null;
    await _sub?.cancel();
    _sub = null;
    await ws?.sink.close(1000);
  }

  /// Disconnects without sending "end" (the server still ends the chat).
  Future<void> close() async {
    _wantOpen = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _closeSocket();
    _typing = false;
    _waiting = false;
    _setStatus(ChatStatus.idle);
    final p = _pending;
    _pending = null;
    if (p != null && !p.isCompleted) p.completeError(DotcloneChatException('The chat was closed.'));
  }

  @override
  void dispose() {
    if (_disposed) return;
    close();
    _disposed = true;
    _events.close();
    super.dispose();
  }
}
