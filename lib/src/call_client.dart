import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'chat_client.dart';

/// "Call me": the user leaves their number and your Dotclone agent calls them.
///
/// Turn it on for the agent in Dotclone (agent > Global settings > Website call
/// button). The user must agree to the call ([CallConfig.consentText]), and the
/// person who answers presses 1, or first types a code sent by SMS, so nobody
/// can make the agent call someone else's number.
///
/// ```dart
/// final calls = DotcloneCall(publicKey: 'pk_live_...', agentId: '123');
/// final config = await calls.getConfig();
/// final req = await calls.requestCall(phone: '0712345678', country: 'KE', consent: true);
/// calls.watch(req.requestId).listen((status) => print(status));
/// ```
class DotcloneCall {
  DotcloneCall({
    required String publicKey,
    required Object agentId,
    String baseUrl = defaultChatBaseUrl,
    http.Client? httpClient,
  })  : _publicKey = checkPublicKey(publicKey),
        _agentId = agentId.toString().trim(),
        _base = httpBaseUrl(baseUrl),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null {
    if (_agentId.isEmpty) {
      throw DotcloneChatException('Missing agentId: use the agent id from your Dotclone dashboard.');
    }
  }

  final String _publicKey;
  final String _agentId;
  final String _base;
  final http.Client _http;
  final bool _ownsHttp;

  /// Whether calls are on for this agent, and what to show.
  Future<CallConfig> getConfig() async {
    final data = await _req('GET', '/api/v1/widget/config/', query: {'public_key': _publicKey, 'agent_id': _agentId});
    return CallConfig.fromJson((data['call'] as Map?)?.cast<String, dynamic>() ?? const {});
  }

  /// Ask for a call. Only pass `consent: true` after the user ticked a box next
  /// to [CallConfig.consentText]. [phone] can be a full number (+254712345678)
  /// or a local one with [country] ("KE").
  Future<CallRequest> requestCall({required String phone, String? country, required bool consent}) async {
    final data = await _req('POST', '/api/v1/widget/call/', body: {
      'public_key': _publicKey,
      'agent_id': _agentId,
      'phone': phone,
      'country': country ?? '',
      'consent': consent,
      'page_url': 'app',
    });
    return CallRequest(data['request_id'].toString(), callStatusFrom(data['status']));
  }

  /// With SMS codes: the code the user received. On success the phone rings.
  Future<CallRequest> verifyCode(String requestId, String code) async {
    final data = await _req('POST', '/api/v1/widget/call/${Uri.encodeComponent(requestId)}/verify/',
        body: {'public_key': _publicKey, 'code': code});
    return CallRequest(data['request_id'].toString(), callStatusFrom(data['status']));
  }

  Future<CallStatus> getStatus(String requestId) async {
    final data = await _req('GET', '/api/v1/widget/call/${Uri.encodeComponent(requestId)}/',
        query: {'public_key': _publicKey});
    return callStatusFrom(data['status']);
  }

  /// The status each time it changes, until the call is connected or over.
  /// Gives up after 5 minutes. Cancel the subscription to stop early.
  Stream<CallStatus> watch(String requestId, {Duration every = const Duration(seconds: 3)}) {
    late StreamController<CallStatus> out;
    Timer? timer;
    CallStatus? last;
    var stopped = false;
    final until = DateTime.now().add(const Duration(minutes: 5));

    Future<void> tick() async {
      if (stopped) return;
      try {
        final s = await getStatus(requestId);
        if (stopped) return;
        if (s != last) {
          last = s;
          out.add(s);
        }
        if (s.isFinal) {
          stopped = true;
          await out.close();
          return;
        }
      } catch (_) {
        // try again
      }
      if (!stopped && DateTime.now().isBefore(until)) {
        timer = Timer(every, tick);
      } else if (!stopped) {
        stopped = true;
        await out.close();
      }
    }

    out = StreamController<CallStatus>(
      onListen: () => timer = Timer(every, tick),
      onCancel: () {
        stopped = true;
        timer?.cancel();
      },
    );
    return out.stream;
  }

  /// Closes the HTTP client if this object made it.
  void close() {
    if (_ownsHttp) _http.close();
  }

  Future<Map<String, dynamic>> _req(String method, String path,
      {Map<String, String>? query, Map<String, Object?>? body}) async {
    final uri = Uri.parse(_base + path).replace(queryParameters: query);
    http.Response res;
    try {
      res = method == 'GET'
          ? await _http.get(uri)
          : await _http.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(body));
    } catch (_) {
      throw DotcloneCallException(
          'Could not reach the server. Check your connection and try again.', 'NETWORK', 0);
    }
    Map<String, dynamic> data = const {};
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) data = decoded.cast<String, dynamic>();
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = data['error'] is String && (data['error'] as String).isNotEmpty
          ? data['error'] as String
          : 'Something went wrong. Please try again.';
      throw DotcloneCallException(msg, (data['error_code'] ?? 'HTTP_${res.statusCode}').toString(), res.statusCode);
    }
    return data;
  }
}

/// `wss://api.dotclone.com` -> `https://api.dotclone.com`.
String httpBaseUrl(String baseUrl) {
  var b = baseUrl.trim();
  while (b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  if (b.startsWith('wss:')) return 'https:${b.substring(4)}';
  if (b.startsWith('ws:')) return 'http:${b.substring(3)}';
  return b;
}

/// Why a call request was refused. [code] is stable (INVALID_NUMBER,
/// COUNTRY_NOT_ALLOWED, CLOSED, TOO_MANY, WRONG_CODE, CODE_EXPIRED, NETWORK...);
/// [message] can be shown to the user.
class DotcloneCallException extends DotcloneChatException {
  DotcloneCallException(super.message, this.code, this.statusCode);

  final String code;
  final int statusCode;

  @override
  String toString() => 'DotcloneCallException($code): $message';
}

/// Where a call request is.
enum CallStatus {
  /// Waiting for the SMS code.
  codeSent,

  /// The phone is ringing (with "press 1": until they press 1).
  calling,

  /// Talking to the agent.
  connected,

  /// The call finished.
  ended,

  /// Nobody pressed 1.
  notConfirmed,

  /// No answer, busy, or the call could not be placed.
  failed,

  /// The SMS code expired or was wrong too many times.
  expired;

  bool get isFinal => this != codeSent && this != calling;
}

CallStatus callStatusFrom(Object? s) => switch (s) {
      'code_sent' => CallStatus.codeSent,
      'calling' => CallStatus.calling,
      'connected' => CallStatus.connected,
      'ended' => CallStatus.ended,
      'not_confirmed' => CallStatus.notConfirmed,
      'expired' => CallStatus.expired,
      _ => CallStatus.failed,
    };

@immutable
class CallRequest {
  const CallRequest(this.requestId, this.status);

  final String requestId;
  final CallStatus status;
}

@immutable
class CallCountry {
  const CallCountry(this.code, this.dialCode);

  /// ISO code, e.g. "KE".
  final String code;

  /// e.g. "+254".
  final String dialCode;
}

/// What the owner set for calls on this agent.
@immutable
class CallConfig {
  const CallConfig({
    required this.enabled,
    this.smsCode = false,
    this.consentText = '',
    this.countries = const [],
    this.openNow = true,
    this.hoursStart,
    this.hoursEnd,
    this.timezone,
  });

  factory CallConfig.fromJson(Map<String, dynamic> j) {
    if (j['enabled'] != true) return const CallConfig(enabled: false);
    final hours = (j['hours'] as Map?)?.cast<String, dynamic>();
    return CallConfig(
      enabled: true,
      smsCode: j['verification'] == 'sms_code',
      consentText: (j['consent_text'] ?? '').toString(),
      countries: [
        for (final c in (j['countries'] as List? ?? const []))
          if (c is Map) CallCountry(c['code'].toString(), c['dial_code'].toString()),
      ],
      openNow: j['open_now'] != false,
      hoursStart: hours?['start']?.toString(),
      hoursEnd: hours?['end']?.toString(),
      timezone: hours?['timezone']?.toString(),
    );
  }

  /// False when the owner has not turned on calls for this agent.
  final bool enabled;

  /// True: a code is sent by SMS first. False: the call starts at once and asks the person to press 1.
  final bool smsCode;

  /// Show this next to the checkbox, word for word. It's what the user agrees to.
  final String consentText;
  final List<CallCountry> countries;

  /// False outside the owner's calling hours.
  final bool openNow;
  final String? hoursStart;
  final String? hoursEnd;
  final String? timezone;
}
