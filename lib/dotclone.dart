/// Chat with your Dotclone AI agent from a Flutter app, or let users ask the
/// agent to call them.
///
/// Ready screens: [DotcloneChatView], [DotcloneCallView] and
/// [DotcloneSupportView] (both in tabs). To build your own: [DotcloneChat] and
/// [DotcloneCall]. All use your PUBLIC key (pk_live_...), never the secret one.
library;

export 'src/call_client.dart';
export 'src/call_view.dart';
export 'src/chat_client.dart';
export 'src/chat_view.dart';
export 'src/theme.dart';
