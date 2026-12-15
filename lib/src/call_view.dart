import 'dart:async';

import 'package:flutter/material.dart';

import 'call_client.dart';
import 'chat_client.dart';
import 'theme.dart';

/// Text shown by [DotcloneCallView]. Pass your own to translate it. The consent
/// text comes from your Dotclone settings, so write that one there.
@immutable
class DotcloneCallLabels {
  const DotcloneCallLabels({
    this.intro = "Leave your number and we'll call you right away.",
    this.country = 'Country',
    this.phone = 'Your phone number',
    this.callButton = 'Call me',
    this.consentRequired = 'Please tick the box first.',
    this.codeIntro = 'We sent a 6-digit code to {phone}. Type it here to get the call.',
    this.code = 'Code',
    this.codeButton = 'Confirm',
    this.calling = 'Calling you now… Answer and press 1 to talk with us.',
    this.callingAfterCode = 'Calling you now…',
    this.connected = "You're connected. Enjoy the call!",
    this.ended = 'The call has ended. Thank you!',
    this.notConfirmed = 'The call ended because no key was pressed.',
    this.failed = "We couldn't reach you. Check the number and try again.",
    this.expired = 'The code has expired. Please start over.',
    this.closed = "We're closed right now.",
    this.hours = 'Call hours: {start}–{end} ({timezone})',
    this.startOver = 'Start over',
    this.unavailable = "Calls aren't available right now.",
    this.errInvalidNumber = 'Please enter a full phone number.',
    this.errCountry = "We can't call numbers in this country.",
    this.errTooMany = 'Too many requests. Please try again later.',
    this.errWrongCode = 'That code is not right. Please check it and try again.',
    this.errNetwork = 'Could not reach the server. Check your connection and try again.',
  });

  final String intro;
  final String country;
  final String phone;
  final String callButton;
  final String consentRequired;
  final String codeIntro;
  final String code;
  final String codeButton;
  final String calling;
  final String callingAfterCode;
  final String connected;
  final String ended;
  final String notConfirmed;
  final String failed;
  final String expired;
  final String closed;
  final String hours;
  final String startOver;
  final String unavailable;
  final String errInvalidNumber;
  final String errCountry;
  final String errTooMany;
  final String errWrongCode;
  final String errNetwork;
}

String _fill(String text, Map<String, String> values) =>
    text.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => values[m[1]] ?? m[0]!);

String _flag(String code) => RegExp(r'^[A-Z]{2}$').hasMatch(code)
    ? String.fromCharCodes(code.codeUnits.map((c) => 0x1F1A5 + c))
    : '';

/// A ready "Call me" form: country, phone number, the consent checkbox, then
/// the call's progress. Shows nothing callable until the owner turns calls on.
///
/// ```dart
/// DotcloneCallView(publicKey: 'pk_live_...', agentId: '123')
/// ```
class DotcloneCallView extends StatefulWidget {
  const DotcloneCallView({
    super.key,
    this.calls,
    this.publicKey,
    this.agentId,
    this.config,
    this.labels = const DotcloneCallLabels(),
    this.theme = const DotcloneChatTheme(),
    this.baseUrl = defaultChatBaseUrl,
    this.onStatus,
  }) : assert(calls != null || (publicKey != null && agentId != null),
            'Pass either calls, or publicKey and agentId.');

  /// Your own client. If null, one is made from [publicKey] and [agentId].
  final DotcloneCall? calls;
  final String? publicKey;
  final Object? agentId;

  /// Already loaded settings (skips loading them again).
  final CallConfig? config;
  final DotcloneCallLabels labels;
  final DotcloneChatTheme theme;
  final String baseUrl;

  /// Each status change of the call.
  final void Function(CallStatus status)? onStatus;

  @override
  State<DotcloneCallView> createState() => _DotcloneCallViewState();
}

enum _Step { loading, unavailable, closed, form, code, result }

class _DotcloneCallViewState extends State<DotcloneCallView> {
  DotcloneCall? _calls;
  bool _ownsCalls = false;
  CallConfig? _config;
  _Step _step = _Step.loading;
  String? _country;
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _consent = false;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;
  String _resultText = '';
  bool _ringing = false;
  String? _requestId;
  StreamSubscription<CallStatus>? _watch;

  DotcloneCallLabels get _l => widget.labels;

  @override
  void initState() {
    super.initState();
    try {
      _calls = widget.calls ??
          DotcloneCall(publicKey: widget.publicKey!, agentId: widget.agentId!, baseUrl: widget.baseUrl);
      _ownsCalls = widget.calls == null;
    } on DotcloneChatException catch (e) {
      debugPrint('[Dotclone] ${e.message}');
      _step = _Step.unavailable;
      return;
    }
    if (widget.config != null) {
      _apply(widget.config!);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final c = await _calls!.getConfig();
      if (mounted) setState(() => _apply(c));
    } catch (_) {
      if (mounted) setState(() => _step = _Step.unavailable);
    }
  }

  void _apply(CallConfig c) {
    _config = c;
    _country = c.countries.isEmpty ? null : c.countries.first.code;
    _step = !c.enabled || c.countries.isEmpty
        ? _Step.unavailable
        : !c.openNow
            ? _Step.closed
            : _Step.form;
  }

  @override
  void dispose() {
    _watch?.cancel();
    if (_ownsCalls) _calls?.close();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _say(String? text, {bool error = false}) => setState(() {
        _message = text;
        _messageIsError = error;
      });

  String _errorText(Object e) {
    if (e is DotcloneCallException) {
      return switch (e.code) {
        'INVALID_NUMBER' => _l.errInvalidNumber,
        'COUNTRY_NOT_ALLOWED' => _l.errCountry,
        'TOO_MANY' => _l.errTooMany,
        'WRONG_CODE' => _l.errWrongCode,
        'NETWORK' => _l.errNetwork,
        'CONSENT_REQUIRED' => _l.consentRequired,
        'CODE_EXPIRED' => _l.expired,
        'CLOSED' => _l.closed,
        _ => e.message,
      };
    }
    return e.toString();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final phone = _phone.text.trim();
    if (phone.replaceAll(RegExp(r'\D'), '').length < 4) {
      _say(_l.errInvalidNumber, error: true);
      return;
    }
    if (!_consent) {
      _say(_l.consentRequired, error: true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final r = await _calls!.requestCall(phone: phone, country: _country, consent: true);
      _requestId = r.requestId;
      widget.onStatus?.call(r.status);
      if (!mounted) return;
      if (r.status == CallStatus.codeSent) {
        setState(() => _step = _Step.code);
      } else {
        _startWatching(_l.calling);
      }
    } catch (e) {
      if (mounted) _say(_errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitCode() async {
    if (_busy) return;
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length < 4) {
      _say(_l.errWrongCode, error: true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final r = await _calls!.verifyCode(_requestId!, code);
      widget.onStatus?.call(r.status);
      if (mounted) _startWatching(_l.callingAfterCode);
    } catch (e) {
      if (!mounted) return;
      if (e is DotcloneCallException && (e.code == 'CODE_EXPIRED' || e.code == 'NOT_WAITING')) {
        setState(() {
          _step = _Step.result;
          _resultText = _l.expired;
          _ringing = false;
          _message = null;
        });
      } else {
        _say(_errorText(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startWatching(String text) {
    setState(() {
      _step = _Step.result;
      _resultText = text;
      _ringing = true;
    });
    _watch?.cancel();
    _watch = _calls!.watch(_requestId!).listen((s) {
      widget.onStatus?.call(s);
      final t = switch (s) {
        CallStatus.connected => _l.connected,
        CallStatus.ended => _l.ended,
        CallStatus.notConfirmed => _l.notConfirmed,
        CallStatus.failed => _l.failed,
        CallStatus.expired => _l.expired,
        _ => null,
      };
      if (t != null && mounted) {
        setState(() {
          _resultText = t;
          _ringing = false;
        });
      }
    });
  }

  void _reset() {
    _watch?.cancel();
    setState(() {
      _requestId = null;
      _step = _Step.form;
      _consent = false;
      _code.clear();
      _message = null;
      _ringing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme.resolve(context);
    final text = Theme.of(context).textTheme;
    final base = t.textStyle ?? text.bodyMedium;
    final muted = Theme.of(context).hintColor;
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: t.color,
      foregroundColor: t.onColor,
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)),
    );
    InputDecoration dec(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );

    Widget body;
    switch (_step) {
      case _Step.loading:
        body = const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
      case _Step.unavailable:
        body = _Centered(text: _l.unavailable, style: base);
      case _Step.closed:
        final c = _config!;
        final hours = c.hoursStart == null
            ? ''
            : ' ${_fill(_l.hours, {'start': c.hoursStart!, 'end': c.hoursEnd ?? '', 'timezone': c.timezone ?? ''})}';
        body = _Centered(text: '${_l.closed}$hours', style: base);
      case _Step.form:
        final countries = _config!.countries;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_l.intro, style: base),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 124,
                child: DropdownButtonFormField<String>(
                  initialValue: _country,
                  isExpanded: true,
                  decoration: dec(_l.country),
                  items: [
                    for (final c in countries)
                      DropdownMenuItem(value: c.code, child: Text('${_flag(c.code)} ${c.dialCode}')),
                  ],
                  onChanged: countries.length < 2 ? null : (v) => setState(() => _country = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  maxLength: 30,
                  decoration: dec(_l.phone).copyWith(counterText: ''),
                  onSubmitted: (_) => _submit(),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _consent = !_consent),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Checkbox(
                  value: _consent,
                  activeColor: t.color,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_config!.consentText, style: base?.copyWith(fontSize: 12.5)),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: buttonStyle,
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onColor))
                  : const Icon(Icons.phone),
              label: Text(_l.callButton),
            ),
          ],
        );
      case _Step.code:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_fill(_l.codeIntro, {'phone': _phone.text.trim()}), style: base),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, letterSpacing: 8),
              decoration: dec(_l.code).copyWith(counterText: ''),
              onSubmitted: (_) => _submitCode(),
            ),
            const SizedBox(height: 12),
            FilledButton(style: buttonStyle, onPressed: _busy ? null : _submitCode, child: Text(_l.codeButton)),
          ],
        );
      case _Step.result:
        body = Column(children: [
          const SizedBox(height: 16),
          CircleAvatar(
            radius: 28,
            backgroundColor: t.color.withValues(alpha: .14),
            child: Icon(_ringing ? Icons.ring_volume : Icons.phone, color: t.color),
          ),
          const SizedBox(height: 14),
          Semantics(liveRegion: true, child: Text(_resultText, style: base, textAlign: TextAlign.center)),
          const SizedBox(height: 14),
          if (!_ringing) OutlinedButton(onPressed: _reset, child: Text(_l.startOver)),
        ]);
    }

    return Material(
      color: t.backgroundColor ?? Colors.transparent,
      child: SingleChildScrollView(
        padding: t.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (_message != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(_message!,
                    style: base?.copyWith(
                        fontSize: 13, color: _messageIsError ? Theme.of(context).colorScheme.error : muted)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.text, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(text, style: style, textAlign: TextAlign.center),
      );
}

/// Opens a full-screen "Call me" form. Returns when the user closes it.
Future<void> showDotcloneCall(
  BuildContext context, {
  required String publicKey,
  required Object agentId,
  String? title,
  DotcloneCallLabels labels = const DotcloneCallLabels(),
  DotcloneChatTheme theme = const DotcloneChatTheme(),
  String baseUrl = defaultChatBaseUrl,
}) {
  return Navigator.of(context).push<void>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (context) {
      final t = theme.resolve(context);
      return Scaffold(
        appBar: AppBar(title: Text(title ?? 'Call me'), backgroundColor: t.color, foregroundColor: t.onColor),
        body: DotcloneCallView(publicKey: publicKey, agentId: agentId, labels: labels, theme: theme, baseUrl: baseUrl),
      );
    },
  ));
}
