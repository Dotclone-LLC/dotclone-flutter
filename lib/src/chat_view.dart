import 'package:flutter/material.dart';

import 'chat_client.dart';

/// Text shown by [DotcloneChatView]. Pass your own to translate it.
@immutable
class DotcloneChatLabels {
  const DotcloneChatLabels({
    this.placeholder = 'Type a message…',
    this.send = 'Send',
    this.connecting = 'Connecting…',
    this.reconnecting = 'Connection lost. Reconnecting…',
    this.unavailable = "Sorry, the chat isn't available right now.",
    this.retry = 'Try again',
    this.typing = 'Typing',
    this.newConversation = 'New conversation',
  });

  final String placeholder;
  final String send;
  final String connecting;
  final String reconnecting;
  final String unavailable;
  final String retry;
  final String typing;
  final String newConversation;
}

/// A ready chat screen for a Dotclone agent. It connects when it is shown.
///
/// ```dart
/// DotcloneChatView(publicKey: 'pk_live_...', agentId: '123')
/// ```
///
/// Or pass your own [chat] to keep the conversation when the view is closed.
class DotcloneChatView extends StatefulWidget {
  const DotcloneChatView({
    super.key,
    this.chat,
    this.publicKey,
    this.agentId,
    this.customer,
    this.welcomeMessage,
    this.color,
    this.labels = const DotcloneChatLabels(),
    this.baseUrl = defaultChatBaseUrl,
  }) : assert(chat != null || (publicKey != null && agentId != null),
            'Pass either chat, or publicKey and agentId.');

  /// Your own chat. If null, the view makes one from [publicKey] and [agentId]
  /// and ends it when the view is removed.
  final DotcloneChat? chat;
  final String? publicKey;
  final Object? agentId;
  final ChatCustomer? customer;

  /// Shown first, before the agent's own greeting.
  final String? welcomeMessage;

  /// Main color. Default: your app theme's primary color.
  final Color? color;
  final DotcloneChatLabels labels;
  final String baseUrl;

  @override
  State<DotcloneChatView> createState() => _DotcloneChatViewState();
}

class _DotcloneChatViewState extends State<DotcloneChatView> {
  late DotcloneChat _chat;
  bool _ownsChat = false;
  String? _setupError;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _init();
  }

  void _init() {
    final given = widget.chat;
    if (given != null) {
      _chat = given;
    } else {
      try {
        _chat = DotcloneChat(
          publicKey: widget.publicKey!,
          agentId: widget.agentId!,
          customer: widget.customer,
          baseUrl: widget.baseUrl,
        );
        _ownsChat = true;
      } on DotcloneChatException catch (e) {
        _setupError = e.message;
        debugPrint('[Dotclone] ${e.message}');
        return;
      }
    }
    _chat.addListener(_changed);
    _connect();
  }

  void _connect() {
    _chat.connect().catchError((Object _) => ''); // shown through status
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    if (_setupError == null) {
      _chat.removeListener(_changed);
      if (_ownsChat) {
        _chat.end().whenComplete(_chat.dispose);
      }
    }
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty || _chat.isWaiting) return;
    if (_chat.status != ChatStatus.ready) {
      if (_chat.status == ChatStatus.failed || _chat.status == ChatStatus.ended || _chat.status == ChatStatus.idle) {
        _connect();
      }
      return;
    }
    _chat.send(text);
    _input.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.color ?? theme.colorScheme.primary;
    final onColor = ThemeData.estimateBrightnessForColor(color) == Brightness.dark ? Colors.white : Colors.black;
    final labels = widget.labels;

    if (_setupError != null) {
      return _Banner(text: labels.unavailable, error: true);
    }

    final items = <Widget>[
      if (widget.welcomeMessage != null && widget.welcomeMessage!.isNotEmpty)
        _Bubble(text: widget.welcomeMessage!, mine: false, color: color, onColor: onColor),
      for (final m in _chat.messages)
        if (m.role == ChatRole.note)
          _Note(text: m.content == 'New conversation' ? labels.newConversation : m.content)
        else
          _Bubble(text: m.content, mine: m.role == ChatRole.user, color: color, onColor: onColor),
      if (_chat.isTyping) _TypingDots(label: labels.typing),
    ];

    final status = _chat.status;
    String? banner;
    var bannerIsError = false;
    if (status == ChatStatus.connecting) {
      banner = labels.connecting;
    } else if (status == ChatStatus.reconnecting) {
      banner = labels.reconnecting;
    } else if (status == ChatStatus.failed) {
      banner = _chat.lastError ?? labels.unavailable;
      bannerIsError = true;
    } else if (_chat.lastError != null) {
      banner = _chat.lastError;
      bannerIsError = true;
    }

    return Column(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: items,
            ),
          ),
        ),
        if (banner != null)
          _Banner(
            text: banner,
            error: bannerIsError,
            action: status == ChatStatus.failed ? labels.retry : null,
            onAction: _connect,
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 4000,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: labels.placeholder,
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: labels.send,
                  onPressed: _chat.isWaiting || status != ChatStatus.ready ? null : _send,
                  style: IconButton.styleFrom(backgroundColor: color, foregroundColor: onColor),
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens a full-screen chat. Returns when the user closes it.
Future<void> showDotcloneChat(
  BuildContext context, {
  required String publicKey,
  required Object agentId,
  String? title,
  ChatCustomer? customer,
  String? welcomeMessage,
  Color? color,
  DotcloneChatLabels labels = const DotcloneChatLabels(),
  String baseUrl = defaultChatBaseUrl,
}) {
  return Navigator.of(context).push<void>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (context) {
      final c = color ?? Theme.of(context).colorScheme.primary;
      final onColor = ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : Colors.black;
      return Scaffold(
        appBar: AppBar(
          title: Text(title ?? 'Chat with us'),
          backgroundColor: c,
          foregroundColor: onColor,
        ),
        body: DotcloneChatView(
          publicKey: publicKey,
          agentId: agentId,
          customer: customer,
          welcomeMessage: welcomeMessage,
          color: color,
          labels: labels,
          baseUrl: baseUrl,
        ),
      );
    },
  ));
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, required this.color, required this.onColor});

  final String text;
  final bool mine;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        decoration: BoxDecoration(
          color: mine ? color : scheme.surfaceContainerHighest,
          borderRadius: BorderRadiusDirectional.only(
            topStart: const Radius.circular(16),
            topEnd: const Radius.circular(16),
            bottomStart: Radius.circular(mine ? 16 : 4),
            bottomEnd: Radius.circular(mine ? 4 : 16),
          ),
        ),
        child: SelectableText(text, style: TextStyle(color: mine ? onColor : scheme.onSurface)),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(text.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
        ),
      );
}

class _TypingDots extends StatelessWidget {
  const _TypingDots({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          label: label,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text('•••', style: TextStyle(letterSpacing: 2)),
          ),
        ),
      );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.error, this.action, this.onAction});

  final String text;
  final bool error;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: error ? scheme.errorContainer : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(text,
                  style: TextStyle(color: error ? scheme.onErrorContainer : scheme.onSecondaryContainer, fontSize: 13)),
            ),
            if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ),
      ),
    );
  }
}
