## 0.2.0

- **"Call me":** `DotcloneCallView` and `showDotcloneCall()`. The user leaves their number, agrees to the call, and the agent calls them. The person who answers presses 1, or types a code sent by SMS, as the owner chose for the agent.
- `DotcloneSupportView`: chat and "Call me" in two tabs; `showDotcloneChat(withCalls: true)`.
- `DotcloneCall`: a client to build your own call form.
- `DotcloneChatTheme`: colors, bubble and button corners, background and text style for every view.
- `DotcloneCallLabels` to reword or translate the call form.

## 0.1.0

First release.

- `DotcloneChatView`: a ready chat screen, and `showDotcloneChat()` to open it full screen.
- `DotcloneChat`: a chat client to build your own screen.
- Uses your public key; refuses secret `sk_` keys.
