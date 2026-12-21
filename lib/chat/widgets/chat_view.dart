import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../state/message_buffer.dart';
import 'chat_message_row.dart';
import 'chat_selection.dart';

/// High-performance chat list supporting 5000+ messages, 100+ msg/s,
/// pause-on-hover, scroll-up pause, and a floating "New messages" pill.
class ChatView extends StatefulWidget {
  const ChatView({
    super.key,
    required this.buffer,
    required this.emoteCache,
    required this.emoteClock,
    this.fontSize = 13.5,
    this.emoteScale = 1.0,
    this.showTimestamps = true,
    this.timestampFormat,
    this.alternatingRows = true,
    this.pauseOnHover = true,
    this.showBadges = true,
    this.showReplyThreads = true,
    this.showModButtons = false,
    this.modButtons = const <ModActionButton>[],
    this.deletedMessageMode = DeletedMessageMode.strikeThrough,
    this.clearedChatMessageMode = DeletedMessageMode.strikeThrough,
    this.onUserTap,
    this.onLinkTap,
    this.onModAction,
    this.onReplyTap,
    this.onCopyMessage,
    this.searchQuery,
    this.highlightedMessageId,
  });

  final MessageBuffer buffer;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final double fontSize;
  final double emoteScale;
  final bool showTimestamps;
  final TimestampFormat? timestampFormat;
  final bool alternatingRows;
  final bool pauseOnHover;
  final bool showBadges;
  final bool showReplyThreads;
  final bool showModButtons;
  final List<ModActionButton> modButtons;
  final DeletedMessageMode deletedMessageMode;
  final DeletedMessageMode clearedChatMessageMode;
  final UserTapCallback? onUserTap;
  final LinkTapCallback? onLinkTap;
  final ModActionCallback? onModAction;
  final ReplyTapCallback? onReplyTap;
  final CopyMessageCallback? onCopyMessage;
  final String? searchQuery;
  final String? highlightedMessageId;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<SelectionAreaState> _selectionAreaKey =
      GlobalKey<SelectionAreaState>();
  final FocusNode _selectionFocusNode = FocusNode(
    debugLabel: 'ChatViewSelection',
  );
  final ChatListSelectionDelegate _selectionDelegate =
      ChatListSelectionDelegate();
  final Object _selectionTapGroupId = Object();
  bool _hovered = false;
  bool _scrolledUp = false;
  bool _hasSelection = false;
  String _selectedText = '';
  bool _pillEverShown = false;
  int _highestSeenAbsIdx = -1;
  ChatMessage? _rightClickedMessage;

  @override
  void initState() {
    super.initState();
    _highestSeenAbsIdx = widget.buffer.visibleCursor - 1;
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.buffer, widget.buffer)) {
      oldWidget.buffer.setPaused(false);
      _hovered = false;
      _scrolledUp = false;
      _rightClickedMessage = null;
      _clearSelection();
      _highestSeenAbsIdx = widget.buffer.visibleCursor - 1;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
    if (widget.highlightedMessageId != null &&
        widget.highlightedMessageId != oldWidget.highlightedMessageId) {
      _scrollToMessageId(widget.highlightedMessageId!);
    }
  }

  void _scrollToMessageId(String messageId) {
    if (!_scrollController.hasClients) return;
    final len = widget.buffer.visibleLength;
    for (var revIdx = 0; revIdx < len; revIdx++) {
      final msg = widget.buffer.messageAtReverseIndex(revIdx);
      if (msg != null && msg.id == messageId) {
        final approxOffset = (revIdx * 32.0).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        // ignore: unawaited_futures
        _scrollController.animateTo(
          approxOffset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
        return;
      }
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final up = _scrollController.offset > 24.0;
    if (up != _scrolledUp) {
      setState(() => _scrolledUp = up);
      _syncPaused();
    }
  }

  void _syncPaused() {
    final shouldPause =
        _scrolledUp || _hasSelection || (widget.pauseOnHover && _hovered);
    widget.buffer.setPaused(shouldPause);
  }

  void _onSelectionChanged(SelectedContent? content) {
    final text = content?.plainText ?? '';
    _selectedText = text;
    final has = text.isNotEmpty;
    if (has == _hasSelection) return;
    _hasSelection = has;
    _syncPaused();
    if (mounted) setState(() {});
  }

  void _clearSelection() {
    if (!_hasSelection) return;
    _selectionAreaKey.currentState?.selectableRegion.clearSelection();
    _hasSelection = false;
    _selectedText = '';
    _syncPaused();
    if (mounted) setState(() {});
  }

  Widget _buildSelectionContextMenu(
    BuildContext context,
    SelectableRegionState selectableRegionState,
  ) {
    final l10n = context.l10n;
    final items = <ContextMenuButtonItem>[];
    final targetMsg = _rightClickedMessage;

    if (_hasSelection) {
      items.add(
        ContextMenuButtonItem(
          label: l10n.copyLabel,
          type: ContextMenuButtonType.copy,
          onPressed: () {
            final text = _selectedText;
            if (text.isNotEmpty) {
              Clipboard.setData(ClipboardData(text: text));
            }
            selectableRegionState.hideToolbar();
          },
        ),
      );
    } else if (targetMsg != null) {
      items.add(
        ContextMenuButtonItem(
          label: l10n.copyLabel,
          type: ContextMenuButtonType.copy,
          onPressed: () {
            selectableRegionState.hideToolbar();
            if (widget.onCopyMessage != null) {
              widget.onCopyMessage!(targetMsg);
            } else {
              Clipboard.setData(
                ClipboardData(
                  text: '${targetMsg.displayName}: ${targetMsg.rawText}',
                ),
              );
            }
          },
        ),
      );
    }

    if (targetMsg != null && widget.onReplyTap != null) {
      items.add(
        ContextMenuButtonItem(
          label: l10n.replyTooltip,
          onPressed: () {
            selectableRegionState.hideToolbar();
            widget.onReplyTap!(targetMsg);
          },
        ),
      );
    }

    for (final item in selectableRegionState.contextMenuButtonItems) {
      if (item.type == ContextMenuButtonType.selectAll) {
        items.add(item);
      }
    }

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return TapRegion(
      groupId: _selectionTapGroupId,
      child: DesktopTextSelectionToolbar(
        anchor: selectableRegionState.contextMenuAnchors.primaryAnchor,
        children: <Widget>[
          for (final item in items)
            InkWell(
              onTap: item.onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      item.type == ContextMenuButtonType.copy
                          ? FluentIcons.copy_20_regular
                          : item.type == ContextMenuButtonType.selectAll
                          ? FluentIcons.select_all_on_20_regular
                          : FluentIcons.arrow_reply_20_regular,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.label ??
                          AdaptiveTextSelectionToolbar.getButtonLabel(
                            context,
                            item,
                          ),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _resumeToBottom() {
    _hovered = false;
    _scrolledUp = false;
    if (_hasSelection) {
      _selectionAreaKey.currentState?.selectableRegion.clearSelection();
      _hasSelection = false;
    }
    widget.buffer.setPaused(false);
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      // Clamp very long jumps so the smooth ease-to-bottom stays crisp.
      if (_scrollController.offset > 1400) {
        _scrollController.jumpTo(1400);
      }
      // ignore: unawaited_futures
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() {});
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _selectionFocusNode.dispose();
    _selectionDelegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final l10n = context.l10n;

    return MouseRegion(
      onEnter: (_) {
        if (_hovered) return;
        _hovered = true;
        _syncPaused();
        if (widget.pauseOnHover || widget.buffer.isHighVelocityBurst) {
          setState(() {});
        }
      },
      onExit: (_) {
        if (!_hovered) return;
        _hovered = false;
        _syncPaused();
        setState(() {});
      },
      child: Stack(
        children: <Widget>[
          CallbackShortcuts(
            bindings: _hasSelection
                ? <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.escape):
                        _clearSelection,
                  }
                : const <ShortcutActivator, VoidCallback>{},
            child: TapRegion(
              groupId: _selectionTapGroupId,
              onTapOutside: (_) => _clearSelection(),
              child: SelectionArea(
                key: _selectionAreaKey,
                focusNode: _selectionFocusNode,
                onSelectionChanged: _onSelectionChanged,
                contextMenuBuilder: _buildSelectionContextMenu,
                child: ListenableBuilder(
                  listenable: widget.buffer,
                  builder: (context, _) {
                    final count = widget.buffer.visibleLength;
                    if (count == 0) {
                      return Center(
                        child: Text(
                          l10n.waitingForMessages,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      );
                    }
                    final cursor = widget.buffer.visibleCursor;
                    final burst = widget.buffer.isHighVelocityBurst;
                    final selectionEnabled =
                        !burst || _hovered || _hasSelection;
                    final animateThreshold = _highestSeenAbsIdx;
                    if (cursor - 1 > _highestSeenAbsIdx) {
                      _highestSeenAbsIdx = cursor - 1;
                    }
                    final listView = RepaintBoundary(
                      child: SmoothWheelScrollWrapper(
                        controller: _scrollController,
                        reverse: true,
                        child: Scrollbar(
                          controller: _scrollController,
                          child: ListView.builder(
                            controller: _scrollController,
                            reverse: true,
                            // Tight cacheExtent keeps off-screen emotes detached.
                            scrollCacheExtent: const ScrollCacheExtent.pixels(
                              40,
                            ),
                            addAutomaticKeepAlives: false,
                            addRepaintBoundaries: false,
                            addSemanticIndexes: false,
                            itemCount: count,
                            findChildIndexCallback: (Key key) {
                              if (key is ValueKey<int>) {
                                final idx = cursor - 1 - key.value;
                                if (idx >= 0 && idx < count) return idx;
                              }
                              return null;
                            },
                            itemBuilder: (context, index) {
                              final absIdx = cursor - 1 - index;
                              final msg = widget.buffer.messageAtReverseIndex(
                                index,
                              );
                              if (msg == null) {
                                return const SizedBox.shrink();
                              }
                              final shouldAnimateIn =
                                  !burst &&
                                  index < 4 &&
                                  absIdx > animateThreshold &&
                                  absIdx >= widget.buffer.preloadWatermark;
                              final isSearchFocused =
                                  widget.highlightedMessageId != null &&
                                  msg.id == widget.highlightedMessageId;
                              final row = _MemoizedChatRow(
                                message: msg,
                                rowIndex: absIdx & 1,
                                emoteCache: widget.emoteCache,
                                emoteClock: widget.emoteClock,
                                fontSize: widget.fontSize,
                                emoteScale: widget.emoteScale,
                                showTimestamps: widget.showTimestamps,
                                timestampFormat: widget.timestampFormat,
                                alternatingRows: widget.alternatingRows,
                                showBadges: widget.showBadges,
                                showReplyThreads: widget.showReplyThreads,
                                showModButtons: widget.showModButtons,
                                modButtons: widget.modButtons,
                                deletedMessageMode: widget.deletedMessageMode,
                                clearedChatMessageMode:
                                    widget.clearedChatMessageMode,
                                isSearchFocused: isSearchFocused,
                                selectionEnabled: selectionEnabled,
                                onUserTap: widget.onUserTap,
                                onLinkTap: widget.onLinkTap,
                                onModAction: widget.onModAction,
                                onReplyTap: widget.onReplyTap,
                                onCopyMessage: widget.onCopyMessage,
                                onSecondaryMessagePointerDown: (m) =>
                                    _rightClickedMessage = m,
                              );
                              return KeyedSubtree(
                                key: ValueKey<int>(absIdx),
                                child: shouldAnimateIn
                                    ? _MessageEntrance(child: row)
                                    : row,
                              );
                            },
                          ),
                        ),
                      ),
                    );
                    return selectionEnabled
                        ? SelectionContainer(
                            delegate: _selectionDelegate,
                            child: listView,
                          )
                        : SelectionContainer.disabled(child: listView);
                  },
                ),
              ),
            ),
          ),
          // Pause / unread floating pill with slide + scale + fade
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: ValueListenableBuilder<int>(
              valueListenable: widget.buffer.unreadCount,
              builder: (context, unread, _) {
                final isPaused = widget.buffer.isPaused;
                final show =
                    isPaused &&
                    (unread > 0 ||
                        _scrolledUp ||
                        (widget.pauseOnHover && _hovered));
                if (show) _pillEverShown = true;
                if (!show && !_pillEverShown) {
                  return const SizedBox.shrink();
                }
                return RepaintBoundary(
                  child: IgnorePointer(
                    ignoring: !show,
                    child: AnimatedSlide(
                    offset: show ? Offset.zero : const Offset(0, 0.35),
                    duration: ripple.motionNormal,
                    curve: ripple.motionCurve,
                    child: AnimatedScale(
                      scale: show ? 1.0 : 0.92,
                      duration: ripple.motionNormal,
                      curve: ripple.motionCurve,
                      child: AnimatedOpacity(
                        opacity: show ? 1.0 : 0.0,
                        duration: ripple.motionFast,
                        curve: ripple.motionCurve,
                        child: Center(
                          child: FilledButton.tonalIcon(
                            onPressed: _resumeToBottom,
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.primaryContainer
                                  .withValues(alpha: 0.95),
                              foregroundColor: scheme.onPrimaryContainer,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              elevation: 3,
                            ),
                            icon: Icon(
                              unread > 0
                                  ? FluentIcons.arrow_down_20_regular
                                  : FluentIcons.pause_circle_20_regular,
                              size: 20,
                            ),
                            label: Text(
                              unread > 0
                                  ? l10n.newMessagesCount(unread)
                                  : _scrolledUp
                                  ? l10n.scrollToBottom
                                  : l10n.chatPausedOnHover,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Short-circuits widget/RenderParagraph rebuilds for unchanged visible rows
/// when new messages append at 100+ msg/s. Animated emotes inside still tick
/// directly at the RenderObject paint layer via [SharedEmoteClock].
class _MemoizedChatRow extends StatefulWidget {
  const _MemoizedChatRow({
    required this.message,
    required this.rowIndex,
    required this.emoteCache,
    required this.emoteClock,
    required this.fontSize,
    required this.emoteScale,
    required this.showTimestamps,
    required this.timestampFormat,
    required this.alternatingRows,
    required this.showBadges,
    required this.showReplyThreads,
    required this.showModButtons,
    required this.modButtons,
    this.deletedMessageMode = DeletedMessageMode.strikeThrough,
    this.clearedChatMessageMode = DeletedMessageMode.strikeThrough,
    this.isSearchFocused = false,
    this.selectionEnabled = true,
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
  final bool selectionEnabled;
  final UserTapCallback? onUserTap;
  final LinkTapCallback? onLinkTap;
  final ModActionCallback? onModAction;
  final ReplyTapCallback? onReplyTap;
  final CopyMessageCallback? onCopyMessage;
  final ValueChanged<ChatMessage>? onSecondaryMessagePointerDown;

  @override
  State<_MemoizedChatRow> createState() => _MemoizedChatRowState();
}

class _MemoizedChatRowState extends State<_MemoizedChatRow> {
  Widget? _cached;
  ThemeData? _lastTheme;

  @override
  void didUpdateWidget(_MemoizedChatRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.message, widget.message) ||
        oldWidget.rowIndex != widget.rowIndex ||
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.emoteScale != widget.emoteScale ||
        oldWidget.showTimestamps != widget.showTimestamps ||
        oldWidget.timestampFormat != widget.timestampFormat ||
        oldWidget.alternatingRows != widget.alternatingRows ||
        oldWidget.showBadges != widget.showBadges ||
        oldWidget.showReplyThreads != widget.showReplyThreads ||
        oldWidget.showModButtons != widget.showModButtons ||
        oldWidget.deletedMessageMode != widget.deletedMessageMode ||
        oldWidget.clearedChatMessageMode != widget.clearedChatMessageMode ||
        oldWidget.isSearchFocused != widget.isSearchFocused ||
        oldWidget.selectionEnabled != widget.selectionEnabled ||
        !identical(oldWidget.modButtons, widget.modButtons)) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!identical(theme, _lastTheme)) {
      _lastTheme = theme;
      _cached = null;
    }
    return _cached ??= ChatMessageRow(
      message: widget.message,
      rowIndex: widget.rowIndex,
      emoteCache: widget.emoteCache,
      emoteClock: widget.emoteClock,
      fontSize: widget.fontSize,
      emoteScale: widget.emoteScale,
      showTimestamps: widget.showTimestamps,
      timestampFormat: widget.timestampFormat,
      alternatingRows: widget.alternatingRows,
      showBadges: widget.showBadges,
      showReplyThreads: widget.showReplyThreads,
      showModButtons: widget.showModButtons,
      modButtons: widget.modButtons,
      deletedMessageMode: widget.deletedMessageMode,
      clearedChatMessageMode: widget.clearedChatMessageMode,
      isSearchFocused: widget.isSearchFocused,
      onUserTap: widget.onUserTap,
      onLinkTap: widget.onLinkTap,
      onModAction: widget.onModAction,
      onReplyTap: widget.onReplyTap,
      onCopyMessage: widget.onCopyMessage,
      onSecondaryMessagePointerDown: widget.onSecondaryMessagePointerDown,
    );
  }
}

/// Short, tasteful entrance animation (fade + 6px upward slide) played once for
/// newly arrived messages when chat traffic is below the burst threshold (~15 msg/s).
class _MessageEntrance extends StatefulWidget {
  const _MessageEntrance({required this.child});

  final Widget child;

  @override
  State<_MessageEntrance> createState() => _MessageEntranceState();
}

class _MessageEntranceState extends State<_MessageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _ctrl,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.14),
    end: Offset.zero,
  ).animate(_opacity);

  @override
  void initState() {
    super.initState();
    // ignore: unawaited_futures
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}
