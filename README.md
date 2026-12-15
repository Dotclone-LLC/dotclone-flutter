# dotclone

Chat with your [Dotclone](https://dotclone.com) AI agent from a Flutter app: Android, iOS, web and desktop.

- `showDotcloneChat()` opens a ready chat screen in one line.
- `DotcloneChatView` is the same chat as a widget, to place anywhere.
- `DotcloneChat` is the client, if you want to draw your own screen.
- Uses your **public** key (`pk_live_...`). It refuses a secret `sk_` key, which must never be in an app.

You need:

- **A public key.** In Dotclone, open **API Keys**: each key has a public part starting `pk_live_`.
- **Your agent's id.** It's on the agent's page in Dotclone.

## Install

```bash
flutter pub add dotclone
```

## A chat screen in one line

```dart
import 'package:dotclone/dotclone.dart';

FloatingActionButton(
  onPressed: () => showDotcloneChat(
    context,
    publicKey: 'pk_live_your_public_key',
    agentId: 'your_agent_id',
    title: 'Chat with us',
  ),
  child: const Icon(Icons.chat),
)
```

The chat starts when the screen opens and ends when the user closes it. Ending a chat runs your agent's summary and webhooks.

## The chat as a widget

```dart
DotcloneChatView(
  publicKey: 'pk_live_your_public_key',
  agentId: 'your_agent_id',
  customer: const ChatCustomer(id: 'u1', name: 'Ann', email: 'ann@example.com'), // optional
  welcomeMessage: 'Hi! Ask us anything.',                                      // optional
  color: Colors.brown,                                                         // default: your theme
)
```

To translate the screen's own text, pass `labels: const DotcloneChatLabels(placeholder: '…', connecting: '…', …)`.

To keep the conversation while the user moves around your app, make a `DotcloneChat` yourself and pass it as `chat:`. Then you decide when it ends.

## Your own chat screen

```dart
final chat = DotcloneChat(publicKey: 'pk_live_your_public_key', agentId: 'your_agent_id');

chat.addListener(() {
  // chat.messages, chat.status, chat.isTyping, chat.lastError changed
});
chat.events.listen((m) => print('Agent: ${m.content}'));

await chat.connect();      // starts a chat
chat.send('Do you ship to Kenya?');
await chat.end();          // ends it
chat.dispose();
```

`DotcloneChat` is a `ChangeNotifier`, so it works with `ListenableBuilder`, Provider and Riverpod.

If the connection drops, it reconnects and starts a **new** chat: the agent does not remember the earlier messages. A "New conversation" note is added to `messages` when this happens.

## "Call me": the agent calls the user

Turn it on for the agent in Dotclone: **agent > Global settings > Website call button**. Then:

```dart
// Chat and "Call me" in two tabs (just the chat while calls are off)
showDotcloneChat(context, publicKey: 'pk_live_...', agentId: '123', withCalls: true);

// Only the call form
showDotcloneCall(context, publicKey: 'pk_live_...', agentId: '123');

// As widgets in your own screens
DotcloneSupportView(publicKey: 'pk_live_...', agentId: '123')
DotcloneCallView(publicKey: 'pk_live_...', agentId: '123')
```

The user picks a country, types their number and ticks a box to agree to the call (the text is the one you set in Dotclone). So that nobody can make your agent call someone else's number, the person who answers confirms, the way you choose for the agent:

- **Press 1 (default):** the call starts at once and asks them to press 1. If nobody does, it ends.
- **SMS code:** a 6-digit code is texted first, and the call starts once it's typed in.

To build your own form, use `DotcloneCall`:

```dart
final calls = DotcloneCall(publicKey: 'pk_live_...', agentId: '123');
final config = await calls.getConfig();        // enabled, smsCode, consentText, countries, openNow
final req = await calls.requestCall(phone: '0712345678', country: 'KE', consent: true);
if (req.status == CallStatus.codeSent) await calls.verifyCode(req.requestId, code);
calls.watch(req.requestId).listen((status) => print(status)); // calling, connected, failed...
```

Refusals throw `DotcloneCallException` with a `code` (`INVALID_NUMBER`, `COUNTRY_NOT_ALLOWED`, `CLOSED`, `TOO_MANY`, `WRONG_CODE`...) and a `message`.

## Styling

Every view takes a `theme`. Anything you leave out follows your app's `Theme`:

```dart
DotcloneChatView(
  publicKey: 'pk_live_...',
  agentId: '123',
  theme: const DotcloneChatTheme(
    color: Color(0xFF0E9F6E),          // buttons, your messages, tabs
    onColor: Colors.white,
    backgroundColor: Color(0xFF111418),
    assistantBubbleColor: Color(0xFF1F2328),
    assistantTextColor: Colors.white,
    bubbleRadius: 6,
    inputRadius: 8,
    buttonRadius: 8,
    textStyle: TextStyle(fontFamily: 'Inter', fontSize: 15),
  ),
)
```

Text: `labels: DotcloneChatLabels(...)` and `callLabels: DotcloneCallLabels(...)` to reword or translate.

## Good to know

- **Limits:** 4,000 characters per message, 300 messages per chat, one message a second, and 30 new chats from one internet address every 10 minutes.
- **Billing:** each chat uses your Dotclone credits. With no credits left, the user sees "Sorry, this chat isn't available right now."
- **Chat log:** chats appear in Dotclone with the channel "web" and `source: flutter_sdk` in their details.
- **Private data stays private:** the app never receives your costs or your agent's session variables.

## Other SDKs

- Websites: `npm install @dotclone/chat-widget` (the same chat and "Call me" for web pages)
- Your server: `pip install dotclone` (Python) or `npm install @dotclone/node` (Node.js), with your secret key.

## License

MIT
