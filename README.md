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

## Good to know

- **Limits:** 4,000 characters per message, 300 messages per chat, one message a second, and 30 new chats from one internet address every 10 minutes.
- **Billing:** each chat uses your Dotclone credits. With no credits left, the user sees "Sorry, this chat isn't available right now."
- **Chat log:** chats appear in Dotclone with the channel "web" and `source: flutter_sdk` in their details.
- **Private data stays private:** the app never receives your costs or your agent's session variables.

## Other SDKs

- Websites: `npm install @dotclone/chat-widget`
- Your server: `pip install dotclone` (Python) or `npm install @dotclone/node` (Node.js), with your secret key.

## License

MIT
