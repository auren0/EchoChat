import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';

/// Chatterino+-style collapsible pinned message bar displayed under the
/// channel header. Supports inline animated emotes, collapse/expand toggle,
/// and dismiss button with smooth transitions.
class PinnedMessageBar extends StatefulWidget {
  const PinnedMessageBar({
    super.key,
    required this.pinned,
    required this.emoteCache,
    required this.emoteClock,
    required this.onDismiss,
    this.onLinkTap,
    this.fontSize = 13.0,
  });

  final PinnedMessage? pinned;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final VoidCallback onDismiss;
  final ValueChanged<String>? onLinkTap;
  final double fontSize;

  @override
  State<PinnedMessageBar> createState() => _PinnedMessageBarState();
}

class _PinnedMessageBarState extends State<PinnedMessageBar> {
  bool _expanded = false;

  @override
  void didUpdateWidget(PinnedMessageBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pinned?.id != widget.pinned?.id) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;
    final pin = widget.pinned;

    return AnimatedSize(
      duration: ext.motionNormal,
      curve: ext.motionCurve,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: ext.motionNormal,
        switchInCurve: ext.motionCurve,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.15),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: pin == null
            ? const SizedBox.shrink(key: ValueKey<String>('pinned-none'))
            : Container(
                key: ValueKey<String>('pinned-${pin.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.24),
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.primary.withValues(alpha: 0.28),
                    ),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: _expanded
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.only(top: _expanded ? 3 : 0),
                      child: Icon(
                        FluentIcons.pin_20_filled,
                        size: 20,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text.rich(
                                _buildMessageSpan(context, pin),
                                maxLines: _expanded ? 6 : 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (_expanded &&
                                  pin.pinnedBy != null &&
                                  pin.pinnedBy!.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 3),
                                Text(
                                  l10n.pinnedByLabel(pin.pinnedBy!),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      tooltip: _expanded
                          ? l10n.collapsePinnedTooltip
                          : l10n.expandPinnedTooltip,
                      style: EchoChatSizing.rowIconButtonStyle(
                        size: 28,
                        radius: 8,
                      ),
                      icon: AnimatedRotation(
                        turns: _expanded ? 0.5 : 0.0,
                        duration: ext.motionFast,
                        curve: ext.motionCurve,
                        child: const Icon(
                          FluentIcons.chevron_down_20_regular,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: widget.onDismiss,
                      tooltip: l10n.dismissPinnedTooltip,
                      style: EchoChatSizing.rowIconButtonStyle(
                        size: 28,
                        radius: 8,
                      ),
                      icon: const Icon(
                        FluentIcons.dismiss_20_regular,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  TextSpan _buildMessageSpan(BuildContext context, PinnedMessage pin) {
    final scheme = Theme.of(context).colorScheme;
    final fontSize = widget.fontSize.clamp(12.0, 15.0);
    final emoteHeight = (fontSize * 1.65).clamp(18.0, 26.0);
    final baseStyle = TextStyle(
      fontFamily: EchoChatTheme.fontFamily,
      fontSize: fontSize,
      height: 1.35,
      color: scheme.onSurface,
    );

    final spans = <InlineSpan>[
      TextSpan(
        text: '${pin.senderDisplayName}: ',
        style: baseStyle.copyWith(
          fontWeight: FontWeight.w700,
          color: pin.senderColor ?? scheme.primary,
        ),
      ),
    ];

    for (final seg in pin.segments) {
      switch (seg) {
        case TextSegment(:final text):
          spans.add(TextSpan(text: text, style: baseStyle));
        case MentionSegment(:final text, :final isSelf):
          spans.add(
            TextSpan(
              text: text,
              style: baseStyle.copyWith(
                fontWeight: FontWeight.w600,
                color: isSelf ? scheme.primary : scheme.secondary,
              ),
            ),
          );
        case LinkSegment(:final url):
          spans.add(
            TextSpan(
              text: url,
              style: baseStyle.copyWith(
                color: scheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          );
        case EmoteSegment(:final emote):
          final cached = widget.emoteCache.getSync(emote.cacheKey);
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: cached != null
                    ? AnimatedEmoteWidget(
                        emote: cached,
                        clock: widget.emoteClock,
                        height: emoteHeight,
                      )
                    : CachedEmoteWidget(
                        url: emote.url,
                        cacheKey: emote.cacheKey,
                        fallbackCode: emote.code,
                        cache: widget.emoteCache,
                        clock: widget.emoteClock,
                        height: emoteHeight,
                        aspectRatio: emote.aspectRatio,
                      ),
              ),
            ),
          );
      }
    }

    return TextSpan(children: spans);
  }
}
