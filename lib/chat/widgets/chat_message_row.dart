import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/decoded_emote.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/badge.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';
import '../models/moderation.dart';
import 'chat_selection.dart';

/// Quick moderation action button configuration shown on message rows when enabled.
@immutable
class ModActionButton {
  const ModActionButton({
    required this.label,
    required this.icon,
    required this.type,
    this.durationSeconds,
  });

  final String label;
  final IconData icon;
  final ModActionType type;
  final int? durationSeconds;
}

enum ModActionType { delete, timeout, ban, unban }

typedef UserTapCallback = void Function(ChatMessage message);
typedef LinkTapCallback = void Function(String url);
typedef ModActionCallback =
    void Function(ChatMessage message, ModActionButton action);
typedef ReplyTapCallback = void Function(ChatMessage message);
typedef CopyMessageCallback = void Function(ChatMessage message);

/// High-performance single chat message row.
///
/// Wrapped in a [RepaintBoundary] in [ChatView] so animated emotes inside one
/// row repaint only that row (never the whole viewport).
class ChatMessageRow extends StatelessWidget {
  const ChatMessageRow({
    super.key,
    required this.message,
    required this.rowIndex,
    required this.emoteCache,
    required this.emoteClock,
    this.fontSize = 13.5,
    this.emoteScale = 1.0,
    this.showTimestamps = true,
    this.timestampFormat,
    this.alternatingRows = true,
    this.showBadges = true,
    this.showReplyThreads = true,
    this.showModButtons = false,
    this.modButtons = const <ModActionButton>[],
    this.deletedMessageMode = DeletedMessageMode.strikeThrough,
    this.clearedChatMessageMode = DeletedMessageMode.strikeThrough,
    this.isSearchFocused = false,
    this.onUserTap,
    this.onLinkTap,
    this.onModAction,
    this.onReplyTap,
    this.onCopyMessage,
    this.onSecondaryMessagePointerDown,
  });

  final ChatMessage message;
  final int rowIndex;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final double fontSize;
  final double emoteScale;
  final bool showTimestamps;
  final TimestampFormat? timestampFormat;
  final bool alternatingRows;
  final bool showBadges;
  final bool showReplyThreads;
  final bool showModButtons;
  final List<ModActionButton> modButtons;
  final DeletedMessageMode deletedMessageMode;
  final DeletedMessageMode clearedChatMessageMode;
  final bool isSearchFocused;
  final UserTapCallback? onUserTap;
  final LinkTapCallback? onLinkTap;
  final ModActionCallback? onModAction;
  final ReplyTapCallback? onReplyTap;
  final CopyMessageCallback? onCopyMessage;
  final ValueChanged<ChatMessage>? onSecondaryMessagePointerDown;

  @override
  Widget build(BuildContext context) {
    final removal = message.effectiveRemovalKind;
    final activeRemovalMode = switch (removal) {
      MessageRemovalKind.none => null,
      MessageRemovalKind.deleted => deletedMessageMode,
      MessageRemovalKind.timedOut ||
      MessageRemovalKind.banned => clearedChatMessageMode,
    };
    if (activeRemovalMode == DeletedMessageMode.hide) {
      return const SizedBox.shrink();
    }
    final isDimmedStrike =
        activeRemovalMode == DeletedMessageMode.strikeThrough;
    final theme = Theme.of(context);
    final ripple = context.echoChatTheme;
    final scheme = theme.colorScheme;

    Color bg = Colors.transparent;
    if (isSearchFocused) {
      bg = scheme.tertiaryContainer.withValues(alpha: 0.48);
    } else if (isDimmedStrike) {
      bg = ripple.chatDeletedTint;
    } else if (message.highlightColor != null) {
      bg = message.highlightColor!.withValues(
        alpha: theme.brightness == Brightness.dark ? 0.22 : 0.16,
      );
    } else if (message.isMention || message.isHighlight) {
      bg = ripple.chatMentionTint;
    } else if (alternatingRows && rowIndex.isOdd) {
      bg = ripple.chatRowAlt;
    }

    if (message.isSystem) {
      return Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: ChatMessageSelectionRow(
          child: Text(
            message.rawText,
            style: TextStyle(
              fontSize: fontSize - 1,
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final emoteHeight = (fontSize * 1.92 * emoteScale).clamp(18.0, 48.0);
    final badgeHeight = (fontSize * 1.22).clamp(15.0, 22.0);
    final baseTextColor = isDimmedStrike
        ? scheme.onSurface.withValues(alpha: 0.42)
        : scheme.onSurface.withValues(alpha: 0.94);
    final baseStyle = TextStyle(
      fontFamily: EchoChatTheme.fontFamily,
      fontSize: fontSize,
      fontWeight: FontWeight.w400,
      height: 1.44,
      letterSpacing: -0.05,
      color: baseTextColor,
      decoration: isDimmedStrike ? TextDecoration.lineThrough : null,
      fontStyle: message.isAction ? FontStyle.italic : FontStyle.normal,
    );

    final spans = <InlineSpan>[];

    // 1. Optional timestamp
    final effectiveTsFormat =
        timestampFormat ??
        (showTimestamps ? TimestampFormat.hhmm : TimestampFormat.off);
    if (effectiveTsFormat != TimestampFormat.off) {
      final ts = message.timestamp;
      final formattedTs = _formatTimestamp(ts, effectiveTsFormat);
      spans.add(
        TextSpan(
          text: '$formattedTs ',
          style: TextStyle(
            fontFamily: EchoChatTheme.fontFamily,
            fontSize: (fontSize - 2.0).clamp(10.0, 16.0),
            fontWeight: FontWeight.w500,
            color: ripple.chatTimestampColor,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      );
    }

    // 2. Inline mod quick-action buttons
    if (showModButtons && modButtons.isNotEmpty) {
      for (final btn in modButtons) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(right: 3),
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => onModAction?.call(message, btn),
                  child: Tooltip(
                    message: btn.label,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.7,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Icon(
                        btn.icon,
                        size: fontSize - 1,
                        color: btn.type == ModActionType.ban
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      spans.add(const TextSpan(text: ' '));
    }

    // 3. Badges
    if (showBadges) {
      for (final badge in message.badges) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _buildBadgeWidget(badge, badgeHeight),
              ),
            ),
          ),
        );
      }
    }

    // 4. Username (with optional 7TV paint gradient)
    final nameColor = _ensureReadableColor(
      message.userColor ?? _deterministicUserColor(message.username),
      theme.brightness,
    );
    final paint = message.paint;
    if (paint != null && paint.colors.isNotEmpty) {
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: GestureDetector(
            onTap: onUserTap == null ? null : () => onUserTap!(message),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: _PaintedUsername(
                name: message.displayName,
                paint: paint,
                fontSize: fontSize,
              ),
            ),
          ),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: message.displayName,
          style: TextStyle(
            fontFamily: EchoChatTheme.fontFamily,
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: nameColor,
          ),
          recognizer: onUserTap == null
              ? null
              : (TapGestureRecognizer()..onTap = () => onUserTap!(message)),
        ),
      );
    }

    spans.add(
      TextSpan(
        text: message.isAction ? ' ' : ': ',
        style: TextStyle(
          fontSize: fontSize,
          color: baseTextColor.withValues(alpha: 0.78),
        ),
      ),
    );

    // 5. Message segments (words + inline emotes + mentions + links)
    final actionTextColor = message.isAction ? nameColor : baseTextColor;
    final segmentTextStyle = message.isAction
        ? baseStyle.copyWith(color: actionTextColor)
        : baseStyle;
    final mentionSelfStyle = baseStyle.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.primary,
    );
    final mentionOtherStyle = baseStyle.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.secondary,
    );
    final linkStyle = baseStyle.copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
    );

    StringBuffer? pendingText;
    void flushPendingText() {
      if (pendingText == null || pendingText!.isEmpty) return;
      spans.add(TextSpan(text: pendingText.toString(), style: segmentTextStyle));
      pendingText = null;
    }

    for (final seg in message.segments) {
      switch (seg) {
        case TextSegment(:final text):
          (pendingText ??= StringBuffer()).write(text);
        case MentionSegment(:final text, :final isSelf):
          flushPendingText();
          spans.add(
            TextSpan(
              text: text,
              style: isSelf ? mentionSelfStyle : mentionOtherStyle,
            ),
          );
        case LinkSegment(:final url):
          flushPendingText();
          spans.add(
            TextSpan(
              text: url,
              style: linkStyle,
              recognizer: onLinkTap == null
                  ? null
                  : (TapGestureRecognizer()..onTap = () => onLinkTap!(url)),
            ),
          );
        case EmoteSegment(:final emote, :final overlays, :final effects):
          flushPendingText();
          final copyName = overlays.isEmpty
              ? emote.code
              : '${emote.code} ${overlays.map((o) => o.code).join(' ')}';
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SelectableEmote(
                copyText: copyName,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: _buildInlineEmote(
                    segment: seg,
                    emote: emote,
                    overlays: overlays,
                    effects: effects,
                    height: emoteHeight,
                  ),
                ),
              ),
            ),
          );
      }
    }
    flushPendingText();

    // 6. Compact moderation status label ("deleted", "banned", "timed out 10m")
    if (removal != MessageRemovalKind.none) {
      final l10n = context.l10n;
      final labelText = switch (removal) {
        MessageRemovalKind.deleted => l10n.msgLabelDeleted,
        MessageRemovalKind.banned => l10n.msgLabelBanned,
        MessageRemovalKind.timedOut => l10n.msgLabelTimedOut(
          _formatCompactDuration(message.timeoutDurationSeconds ?? 0),
        ),
        MessageRemovalKind.none => '',
      };
      if (labelText.isNotEmpty) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    labelText,
                    style: TextStyle(
                      fontFamily: EchoChatTheme.fontFamily,
                      fontSize: (fontSize - 3.0).clamp(9.5, 12.0),
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    Widget content = ChatMessageSelectionRow(
      child: Text.rich(TextSpan(children: spans)),
    );

    // Optional reply header or first-message / sub notice banner
    final showReply = showReplyThreads && message.reply != null;
    if (showReply ||
        message.systemNotice != null ||
        message.isFirstMessage) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (message.systemNotice != null)
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  message.systemNotice!,
                  style: TextStyle(
                    fontSize: fontSize - 2,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
          if (message.isFirstMessage)
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      FluentIcons.sparkle_20_filled,
                      size: fontSize - 1,
                      color: scheme.tertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      context.l10n.firstTimeChatter,
                      style: TextStyle(
                        fontSize: fontSize - 2,
                        fontWeight: FontWeight.w600,
                        color: scheme.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (showReply)
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FluentIcons.arrow_reply_20_regular,
                      size: fontSize - 1,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        context.l10n.replyingTo(
                          message.reply!.parentDisplayName,
                          message.reply!.parentMsgBody,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: fontSize - 2,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          content,
        ],
      );
    }

    final Color? leftAccent = message.isFirstMessage
        ? scheme.tertiary
        : message.highlightColor ?? (message.isHighlight ? scheme.primary : null);

    Widget rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: content,
    );
    if (leftAccent != null) {
      rowBody = DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          border: Border(left: BorderSide(color: leftAccent, width: 3)),
        ),
        child: rowBody,
      );
    } else if (bg != Colors.transparent) {
      rowBody = ColoredBox(color: bg, child: rowBody);
    }
    if (onSecondaryMessagePointerDown != null) {
      rowBody = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.buttons == kSecondaryMouseButton) {
            onSecondaryMessagePointerDown!(message);
          }
        },
        child: rowBody,
      );
    }

    final hasHoverActions =
        !message.isSystem &&
        (onCopyMessage != null ||
            onReplyTap != null ||
            (onModAction != null && message.platform == ChatPlatform.twitch));
    if (!hasHoverActions) return rowBody;

    return _HoverableMessageRow(
      message: message,
      modButtons: modButtons,
      showModActions:
          onModAction != null && message.platform == ChatPlatform.twitch,
      onModAction: onModAction,
      onReplyTap: onReplyTap,
      onCopyMessage: onCopyMessage,
      child: rowBody,
    );
  }

  Widget _buildBadgeWidget(ChatBadge badge, double badgeHeight) {
    if (badge.isSvgUrl) {
      final bg = Color(badge.backgroundColor ?? 0xFFD50014);
      final icon = _svgBadgeFallbackIcon(badge);
      return MetaData(
        metaData: badge,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: badgeHeight,
          height: badgeHeight,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(4),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: (badgeHeight * 0.72).clamp(11.0, 16.0),
            color: Colors.white,
          ),
        ),
      );
    }

    final cachedBadge = emoteCache.getSync(badge.cacheKey);
    Widget inner = cachedBadge != null
        ? AnimatedEmoteWidget(
            emote: cachedBadge,
            clock: emoteClock,
            height: badgeHeight,
            hoverData: badge,
          )
        : CachedEmoteWidget(
            url: badge.url,
            cacheKey: badge.cacheKey,
            fallbackCode: '',
            cache: emoteCache,
            clock: emoteClock,
            height: badgeHeight,
            hoverData: badge,
          );

    if (badge.backgroundColor != null) {
      inner = DecoratedBox(
        decoration: BoxDecoration(
          color: Color(badge.backgroundColor!),
          borderRadius: BorderRadius.circular(4),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: inner,
        ),
      );
    }
    return inner;
  }

  static IconData _svgBadgeFallbackIcon(ChatBadge badge) {
    final lower = '${badge.key} ${badge.title}'.toLowerCase();
    if (lower.contains('dev')) return FluentIcons.code_20_filled;
    if (lower.contains('translat')) return FluentIcons.translate_20_filled;
    if (lower.contains('approv')) {
      return FluentIcons.checkmark_starburst_20_filled;
    }
    if (lower.contains('support') || lower.contains('pro')) {
      return FluentIcons.heart_20_filled;
    }
    return FluentIcons.ribbon_20_filled;
  }

  static String _formatCompactDuration(int seconds) {
    if (seconds <= 0) return '0s';
    if (seconds % 86400 == 0) return '${seconds ~/ 86400}d';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600}h';
    if (seconds % 60 == 0) return '${seconds ~/ 60}m';
    if (seconds >= 3600) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      return m > 0 ? '${h}h${m}m' : '${h}h';
    }
    if (seconds >= 60) {
      final m = seconds ~/ 60;
      final s = seconds % 60;
      return s > 0 ? '${m}m${s}s' : '${m}m';
    }
    return '${seconds}s';
  }

  Widget _buildInlineEmote({
    required EmoteSegment segment,
    required ChatEmote emote,
    required List<ChatEmote> overlays,
    required EmoteEffects effects,
    required double height,
  }) {
    final cachedPrimary = emoteCache.getSync(emote.cacheKey);
    if (cachedPrimary != null) {
      if (overlays.isEmpty) {
        return AnimatedEmoteWidget(
          emote: cachedPrimary,
          clock: emoteClock,
          height: height,
          effects: effects,
          hoverData: segment,
        );
      }
      final cachedOverlays = <DecodedEmote>[];
      var allCached = true;
      for (final o in overlays) {
        final hit = emoteCache.getSync(o.cacheKey);
        if (hit == null) {
          allCached = false;
          break;
        }
        cachedOverlays.add(hit);
      }
      if (allCached) {
        return AnimatedEmoteWidget(
          emote: cachedPrimary,
          clock: emoteClock,
          height: height,
          overlays: cachedOverlays,
          effects: effects,
          hoverData: segment,
        );
      }
    }

    final overlaySpecs = overlays.isEmpty
        ? const <({String key, String url})>[]
        : overlays
              .map((o) => (key: o.cacheKey, url: o.url))
              .toList(growable: false);
    return CachedEmoteWidget(
      url: emote.url,
      cacheKey: emote.cacheKey,
      fallbackCode: emote.code,
      cache: emoteCache,
      clock: emoteClock,
      height: height,
      aspectRatio: emote.aspectRatio,
      overlaySpecs: overlaySpecs,
      effects: effects,
      hoverData: segment,
    );
  }

  static String _formatTimestamp(DateTime ts, TimestampFormat format) {
    final mm = ts.minute.toString().padLeft(2, '0');
    switch (format) {
      case TimestampFormat.off:
        return '';
      case TimestampFormat.hhmm:
        return '${ts.hour.toString().padLeft(2, '0')}:$mm';
      case TimestampFormat.hhmmss:
        final ss = ts.second.toString().padLeft(2, '0');
        return '${ts.hour.toString().padLeft(2, '0')}:$mm:$ss';
      case TimestampFormat.h12mm:
        final h12 = ts.hour % 12 == 0 ? 12 : ts.hour % 12;
        final suffix = ts.hour < 12 ? 'AM' : 'PM';
        return '$h12:$mm $suffix';
    }
  }

  static Color _deterministicUserColor(String username) {
    const palette = <Color>[
      Color(0xFFFF5E7E),
      Color(0xFF4CC9F0),
      Color(0xFF80ED99),
      Color(0xFFFFB703),
      Color(0xFFC77DFF),
      Color(0xFFFF7F50),
      Color(0xFF2EC4B6),
      Color(0xFF90BE6D),
    ];
    var hash = 0;
    for (var i = 0; i < username.length; i++) {
      hash = (hash * 31 + username.codeUnitAt(i)) & 0x7FFFFFFF;
    }
    return palette[hash % palette.length];
  }

  static Color _ensureReadableColor(Color color, Brightness brightness) {
    final hsl = HSLColor.fromColor(color);
    if (brightness == Brightness.dark && hsl.lightness < 0.56) {
      return hsl.withLightness(0.66).toColor();
    }
    if (brightness == Brightness.light && hsl.lightness > 0.45) {
      return hsl.withLightness(0.38).toColor();
    }
    return color;
  }
}

class _HoverableMessageRow extends StatefulWidget {
  const _HoverableMessageRow({
    required this.message,
    required this.modButtons,
    required this.showModActions,
    required this.child,
    this.onModAction,
    this.onReplyTap,
    this.onCopyMessage,
  });

  final ChatMessage message;
  final List<ModActionButton> modButtons;
  final bool showModActions;
  final Widget child;
  final ModActionCallback? onModAction;
  final ReplyTapCallback? onReplyTap;
  final CopyMessageCallback? onCopyMessage;

  @override
  State<_HoverableMessageRow> createState() => _HoverableMessageRowState();
}

class _HoverableMessageRowState extends State<_HoverableMessageRow> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  bool _rowHovered = false;
  bool _toolbarHovered = false;
  Rect _rowOverlayRect = Rect.zero;
  Size _overlaySize = Size.zero;
  bool _placeAbove = true;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _updateRowRect() {
    final rowBox = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (rowBox == null ||
        !rowBox.hasSize ||
        overlayBox == null ||
        !overlayBox.hasSize) {
      return;
    }
    final topLeft = rowBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    _rowOverlayRect = topLeft & rowBox.size;
    _overlaySize = overlayBox.size;
    _placeAbove = _rowOverlayRect.top >= 34.0;
  }

  void _onRowEnter() {
    _hideTimer?.cancel();
    _rowHovered = true;
    _updateRowRect();
    if (!_overlayController.isShowing) {
      _overlayController.show();
    }
  }

  void _onRowExit() {
    _rowHovered = false;
    _scheduleHide();
  }

  void _onToolbarEnter() {
    _hideTimer?.cancel();
    _toolbarHovered = true;
  }

  void _onToolbarExit() {
    _toolbarHovered = false;
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 60), () {
      if (!mounted) return;
      if (!_rowHovered && !_toolbarHovered && _overlayController.isShowing) {
        _overlayController.hide();
      }
    });
  }

  void _triggerMod(ModActionButton btn) {
    if (widget.onModAction == null) return;
    var effective = btn;
    if (btn.type == ModActionType.timeout &&
        HardwareKeyboard.instance.isShiftPressed) {
      final base = btn.durationSeconds ?? 600;
      final escalated = shiftEscalatedTimeout(base);
      effective = ModActionButton(
        label: '${escalated}s',
        icon: btn.icon,
        type: btn.type,
        durationSeconds: escalated,
      );
    }
    widget.onModAction!(widget.message, effective);
  }

  Widget _buildFloatingToolbar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    const btnSize = 24.0;
    const btnRadius = 6.0;
    final rightInset = (_overlaySize.width - _rowOverlayRect.right + 8.0).clamp(
      4.0,
      double.infinity,
    );

    return Positioned(
      right: rightInset,
      top: _placeAbove ? null : _rowOverlayRect.bottom - 2.0,
      bottom: _placeAbove
          ? (_overlaySize.height - _rowOverlayRect.top - 2.0).clamp(
              4.0,
              double.infinity,
            )
          : null,
      child: SelectionContainer.disabled(
        child: MouseRegion(
          onEnter: (_) => _onToolbarEnter(),
          onExit: (_) => _onToolbarExit(),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) {
              return Opacity(
                opacity: t,
                child: Transform.scale(
                  scale: 0.94 + 0.06 * t,
                  alignment: _placeAbove
                      ? Alignment.bottomRight
                      : Alignment.topRight,
                  child: child,
                ),
              );
            },
            child: Material(
              key: const ValueKey<String>('hover-mod-toolbar'),
              elevation: 3,
              shadowColor: Colors.black.withValues(alpha: 0.35),
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.98),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (widget.showModActions) ...<Widget>[
                      for (final btn in widget.modButtons)
                        IconButton(
                          onPressed: () => _triggerMod(btn),
                          tooltip: btn.type == ModActionType.timeout
                              ? '${btn.label} (${l10n.shiftLongerTimeoutHint})'
                              : btn.label,
                          style: EchoChatSizing.rowIconButtonStyle(
                            size: btnSize,
                            radius: btnRadius,
                            foregroundColor: btn.type == ModActionType.ban
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                          icon: Icon(btn.icon, size: 14),
                        ),
                      IconButton(
                        onPressed: () => _triggerMod(
                          const ModActionButton(
                            label: 'Unban',
                            icon: FluentIcons.arrow_undo_20_regular,
                            type: ModActionType.unban,
                          ),
                        ),
                        tooltip: l10n.unbanTooltip,
                        style: EchoChatSizing.rowIconButtonStyle(
                          size: btnSize,
                          radius: btnRadius,
                          foregroundColor: scheme.onSurfaceVariant,
                        ),
                        icon: const Icon(
                          FluentIcons.arrow_undo_20_regular,
                          size: 15,
                        ),
                      ),
                    ],
                    if (widget.onReplyTap != null)
                      IconButton(
                        onPressed: () => widget.onReplyTap!(widget.message),
                        tooltip: l10n.replyTooltip,
                        style: EchoChatSizing.rowIconButtonStyle(
                          size: btnSize,
                          radius: btnRadius,
                          foregroundColor: scheme.onSurfaceVariant,
                        ),
                        icon: const Icon(
                          FluentIcons.arrow_reply_20_regular,
                          size: 15,
                        ),
                      ),
                    if (widget.onCopyMessage != null)
                      IconButton(
                        onPressed: () => widget.onCopyMessage!(widget.message),
                        tooltip: l10n.copyMessageTooltip,
                        style: EchoChatSizing.rowIconButtonStyle(
                          size: btnSize,
                          radius: btnRadius,
                          foregroundColor: scheme.onSurfaceVariant,
                        ),
                        icon: const Icon(FluentIcons.copy_20_regular, size: 15),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Overlay.maybeOf(context) == null) {
      return widget.child;
    }
    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: _buildFloatingToolbar,
      child: MouseRegion(
        onEnter: (_) => _onRowEnter(),
        onExit: (_) => _onRowExit(),
        child: widget.child,
      ),
    );
  }
}

class _PaintedUsername extends StatelessWidget {
  const _PaintedUsername({
    required this.name,
    required this.paint,
    required this.fontSize,
  });

  final String name;
  final SevenTvPaint paint;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: paint.createShader,
      child: Text(
        name,
        style: TextStyle(
          fontFamily: EchoChatTheme.fontFamily,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: Colors.white,
          shadows: paint.shadows,
        ),
      ),
    );
  }
}
