import 'package:flutter/material.dart';

/// Colors, shapes and text for [DotcloneChatView] and [DotcloneCallView].
/// Anything left null follows your app's [Theme].
///
/// ```dart
/// DotcloneChatView(
///   publicKey: 'pk_live_...',
///   agentId: '123',
///   theme: const DotcloneChatTheme(color: Colors.teal, bubbleRadius: 6),
/// )
/// ```
@immutable
class DotcloneChatTheme {
  const DotcloneChatTheme({
    this.color,
    this.onColor,
    this.backgroundColor,
    this.assistantBubbleColor,
    this.assistantTextColor,
    this.userBubbleColor,
    this.userTextColor,
    this.bubbleRadius = 16,
    this.inputRadius = 24,
    this.buttonRadius = 24,
    this.textStyle,
    this.padding = const EdgeInsets.all(16),
  });

  /// Main color: buttons, the user's messages, the selected tab.
  /// Default: your theme's primary color.
  final Color? color;

  /// Text and icons on [color]. Default: black or white, whichever reads better.
  final Color? onColor;
  final Color? backgroundColor;
  final Color? assistantBubbleColor;
  final Color? assistantTextColor;
  final Color? userBubbleColor;
  final Color? userTextColor;
  final double bubbleRadius;
  final double inputRadius;
  final double buttonRadius;

  /// Base text style for messages and the call form.
  final TextStyle? textStyle;
  final EdgeInsetsGeometry padding;

  DotcloneChatTheme copyWith({Color? color}) => DotcloneChatTheme(
        color: color ?? this.color,
        onColor: onColor,
        backgroundColor: backgroundColor,
        assistantBubbleColor: assistantBubbleColor,
        assistantTextColor: assistantTextColor,
        userBubbleColor: userBubbleColor,
        userTextColor: userTextColor,
        bubbleRadius: bubbleRadius,
        inputRadius: inputRadius,
        buttonRadius: buttonRadius,
        textStyle: textStyle,
        padding: padding,
      );

  /// The values to draw with, filled in from [context]'s theme.
  ResolvedDotcloneTheme resolve(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    final on = onColor ?? (ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : Colors.black);
    return ResolvedDotcloneTheme(
      color: c,
      onColor: on,
      backgroundColor: backgroundColor,
      assistantBubbleColor: assistantBubbleColor ?? scheme.surfaceContainerHighest,
      assistantTextColor: assistantTextColor ?? scheme.onSurface,
      userBubbleColor: userBubbleColor ?? c,
      userTextColor: userTextColor ?? on,
      bubbleRadius: bubbleRadius,
      inputRadius: inputRadius,
      buttonRadius: buttonRadius,
      textStyle: textStyle,
      padding: padding,
    );
  }
}

/// [DotcloneChatTheme] with every color decided.
@immutable
class ResolvedDotcloneTheme {
  const ResolvedDotcloneTheme({
    required this.color,
    required this.onColor,
    required this.backgroundColor,
    required this.assistantBubbleColor,
    required this.assistantTextColor,
    required this.userBubbleColor,
    required this.userTextColor,
    required this.bubbleRadius,
    required this.inputRadius,
    required this.buttonRadius,
    required this.textStyle,
    required this.padding,
  });

  final Color color;
  final Color onColor;
  final Color? backgroundColor;
  final Color assistantBubbleColor;
  final Color assistantTextColor;
  final Color userBubbleColor;
  final Color userTextColor;
  final double bubbleRadius;
  final double inputRadius;
  final double buttonRadius;
  final TextStyle? textStyle;
  final EdgeInsetsGeometry padding;
}
