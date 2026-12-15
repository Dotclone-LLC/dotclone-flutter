import 'package:flutter/material.dart';

import 'call_client.dart';
import 'call_view.dart';
import 'chat_client.dart';
import 'theme.dart';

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
    this.theme = const DotcloneChatTheme(),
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

  /// Main color. Default: [theme]'s color, then your app theme's primary color.
  final Color? color;

  /// Colors, corners and text style.
  final DotcloneChatTheme theme;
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
    final t = (widget.color == null ? widget.theme : widget.theme.copyWith(color: widget.color)).resolve(context);
    final labels = widget.labels;

    if (_setupError != null) {
      return _Banner(text: labels.unavailable, error: true);
    }

    final items = <Widget>[
      if (widget.welcomeMessage != null && widget.welcomeMessage!.isNotEmpty)
        _Bubble(text: widget.welcomeMessage!, mine: false, theme: t),
      for (final m in _chat.messages)
        if (m.role == ChatRole.note)
          _Note(text: m.content == 'New conversation' ? labels.newConversation : m.content)
        else
          _Bubble(text: m.content, mine: m.role == ChatRole.user, theme: t),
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

    return Material(
      color: t.backgroundColor ?? Colors.transparent,
      child: Column(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: ListView(
              controller: _scroll,
              padding: t.padding,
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
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: labels.send,
                  onPressed: _chat.isWaiting || status != ChatStatus.ready ? null : _send,
                  style: IconButton.styleFrom(backgroundColor: t.color, foregroundColor: t.onColor),
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
      ),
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
  DotcloneChatTheme theme = const DotcloneChatTheme(),
  DotcloneChatLabels labels = const DotcloneChatLabels(),
  bool withCalls = false,
  DotcloneCallLabels callLabels = const DotcloneCallLabels(),
  String baseUrl = defaultChatBaseUrl,
}) {
  final th = color == null ? theme : theme.copyWith(color: color);
  return Navigator.of(context).push<void>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (context) {
      final t = th.resolve(context);
      return Scaffold(
        appBar: AppBar(
          title: Text(title ?? 'Chat with us'),
          backgroundColor: t.color,
          foregroundColor: t.onColor,
        ),
        body: withCalls
            ? DotcloneSupportView(
                publicKey: publicKey,
                agentId: agentId,
                customer: customer,
                welcomeMessage: welcomeMessage,
                theme: th,
                labels: labels,
                callLabels: callLabels,
                baseUrl: baseUrl,
              )
            : DotcloneChatView(
                publicKey: publicKey,
                agentId: agentId,
                customer: customer,
                welcomeMessage: welcomeMessage,
                theme: th,
                labels: labels,
                baseUrl: baseUrl,
              ),
      );
    },
  ));
}

/// Chat and "Call me" in two tabs. The call tab shows only when the owner has
/// turned on calls for the agent; otherwise this is just the chat. The chat
/// connects only when its tab is shown.
class DotcloneSupportView extends StatefulWidget {
  const DotcloneSupportView({
    super.key,
    required this.publicKey,
    required this.agentId,
    this.customer,
    this.welcomeMessage,
    this.theme = const DotcloneChatTheme(),
    this.labels = const DotcloneChatLabels(),
    this.callLabels = const DotcloneCallLabels(),
    this.chatTab = 'Chat',
    this.callTab = 'Call me',
    this.startWithCall = false,
    this.baseUrl = defaultChatBaseUrl,
    this.onCallStatus,
  });

  final String publicKey;
  final Object agentId;
  final ChatCustomer? customer;
  final String? welcomeMessage;
  final DotcloneChatTheme theme;
  final DotcloneChatLabels labels;
  final DotcloneCallLabels callLabels;
  final String chatTab;
  final String callTab;

  /// Open on the call tab instead of the chat.
  final bool startWithCall;
  final String baseUrl;
  final void Function(CallStatus status)? onCallStatus;

  @override
  State<DotcloneSupportView> createState() => _DotcloneSupportViewState();
}

class _DotcloneSupportViewState extends State<DotcloneSupportView> {
  DotcloneCall? _calls;
  CallConfig? _config;
  bool _loaded = false;
  late bool _onCall = widget.startWithCall;
  bool _chatShown = false;

  @override
  void initState() {
    super.initState();
    try {
      _calls = DotcloneCall(publicKey: widget.publicKey, agentId: widget.agentId, baseUrl: widget.baseUrl);
      _calls!.getConfig().then((c) => c, onError: (Object _) => const CallConfig(enabled: false)).then((c) {
        if (mounted) {
          setState(() {
            _config = c;
            _loaded = true;
          });
        }
      });
    } on DotcloneChatException {
      _loaded = true;
    }
  }

  @override
  void dispose() {
    _calls?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme.resolve(context);
    final callsOn = _config?.enabled == true && _config!.countries.isNotEmpty;
    if (!_loaded && _onCall) return const Center(child: CircularProgressIndicator());
    final showCall = callsOn && _onCall;

    final chat = DotcloneChatView(
      publicKey: widget.publicKey,
      agentId: widget.agentId,
      customer: widget.customer,
      welcomeMessage: widget.welcomeMessage,
      theme: widget.theme,
      labels: widget.labels,
      baseUrl: widget.baseUrl,
    );
    if (!showCall) _chatShown = true;

    Widget tab(String label, IconData icon, bool selected, VoidCallback onTap) => Expanded(
          child: Semantics(
            selected: selected,
            button: true,
            child: InkWell(
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: selected ? t.color : Colors.transparent, width: 2)),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 18, color: selected ? t.color : Theme.of(context).hintColor),
                  const SizedBox(width: 6),
                  Text(label, style: TextStyle(color: selected ? t.color : Theme.of(context).hintColor)),
                ]),
              ),
            ),
          ),
        );

    // The same tree with or without tabs, so the chat keeps its connection
    // when the call settings arrive.
    return Column(children: [
      if (callsOn) ...[
        Row(children: [
          tab(widget.chatTab, Icons.chat_bubble_outline, !showCall, () => setState(() => _onCall = false)),
          tab(widget.callTab, Icons.phone, showCall, () => setState(() => _onCall = true)),
        ]),
        const Divider(height: 1),
      ],
      Expanded(
        key: const ValueKey('dotclone-body'),
        child: IndexedStack(index: showCall ? 1 : 0, children: [
          // The chat is built (and connects) the first time its tab is shown.
          _chatShown ? chat : const SizedBox.shrink(),
          if (!callsOn) const SizedBox.shrink() else DotcloneCallView(
            calls: _calls,
            config: _config,
            labels: widget.callLabels,
            theme: widget.theme,
            onStatus: widget.onCallStatus,
          ),
        ]),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, required this.theme});

  final String text;
  final bool mine;
  final ResolvedDotcloneTheme theme;

  @override
  Widget build(BuildContext context) {
    final r = theme.bubbleRadius;
    final small = r < 4 ? r : 4.0;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        decoration: BoxDecoration(
          color: mine ? theme.userBubbleColor : theme.assistantBubbleColor,
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(r),
            topEnd: Radius.circular(r),
            bottomStart: Radius.circular(mine ? r : small),
            bottomEnd: Radius.circular(mine ? small : r),
          ),
        ),
        child: SelectableText(text,
            style: (theme.textStyle ?? const TextStyle())
                .copyWith(color: mine ? theme.userTextColor : theme.assistantTextColor)),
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
