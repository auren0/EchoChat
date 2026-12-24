import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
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
import 'emote_hover_preview.dart';

enum _ChatContextAction { copy, reply, selectAll }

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
    this.pauseMode = ChatPauseMode.onHover,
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
    this.smoothScrollMode,
    this.emoteHoverPreview = true,
    this.emotePreviewSize = EmotePreviewSize.medium,
    this.emotePreviewDelay = EmotePreviewDelay.short,
  });

  final MessageBuffer buffer;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final double fontSize;
  final double emoteScale;
  final bool showTimestamps;
  final TimestampFormat? timestampFormat;
  final bool alternatingRows;
  final ChatPauseMode pauseMode;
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
  final SmoothScrollMode? smoothScrollMode;
  final bool emoteHoverPreview;
  final EmotePreviewSize emotePreviewSize;
  final EmotePreviewDelay emotePreviewDelay;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final SmoothScrollController _scrollController = SmoothScrollController();
  final GlobalKey<SelectionAreaState> _selectionAreaKey =
      GlobalKey<SelectionAreaState>();
  final FocusNode _selectionFocusNode = FocusNode(
    debugLabel: 'ChatViewSelection',
  );
  final Object _selectionTapGroupId = Object();
  final EmoteHoverPreviewController _hoverPreview =
      EmoteHoverPreviewController();
  bool _hovered = false;
  bool _primaryPointerDown = false;
  bool _scrolledUp = false;
  bool _isAnimatingToBottom = false;
  bool _hasSelection = false;
  bool _contextMenuOpen = false;
  String _selectedText = '';
  bool _pillEverShown = false;
  int _highestSeenAbsIdx = -1;
  int _lastBufferCursor = 0;
  ChatMessage? _rightClickedMessage;
  Offset? _secondaryDownPosition;

  bool get _pauseOnHover => widget.pauseMode == ChatPauseMode.onHover;

  @override
  void initState() {
    super.initState();
    _highestSeenAbsIdx = widget.buffer.visibleCursor - 1;
    _lastBufferCursor = widget.buffer.visibleCursor;
    _scrollController.addListener(_onScroll);
    widget.buffer.addListener(_onBufferChanged);
  }

  @override
  void didUpdateWidget(ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.buffer, widget.buffer)) {
      oldWidget.buffer.removeListener(_onBufferChanged);
      oldWidget.buffer.setPaused(false);
      _hovered = false;
      _primaryPointerDown = false;
      _scrolledUp = false;
      _isAnimatingToBottom = false;
      _contextMenuOpen = false;
      _rightClickedMessage = null;
      _secondaryDownPosition = null;
      _hoverPreview.hide(immediate: true);
      _clearSelection();
      _highestSeenAbsIdx = widget.buffer.visibleCursor - 1;
      _lastBufferCursor = widget.buffer.visibleCursor;
      widget.buffer.addListener(_onBufferChanged);
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
    if (oldWidget.pauseMode != widget.pauseMode) {
      _syncPaused();
    }
    if (!widget.emoteHoverPreview && oldWidget.emoteHoverPreview) {
      _hoverPreview.hide(immediate: true);
    }
    if (widget.highlightedMessageId != null &&
        widget.highlightedMessageId != oldWidget.highlightedMessageId) {
      _scrollToMessageId(widget.highlightedMessageId!);
    }
  }

  void _onBufferChanged() {
    final cursor = widget.buffer.visibleCursor;
    final deltaCount = cursor - _lastBufferCursor;
    _lastBufferCursor = cursor;
    if (!_scrollController.hasClients) return;

    final burst = widget.buffer.isHighVelocityBurst;
    if (burst) {
      if (_isAnimatingToBottom && !_scrolledUp) {
        _scrollController.jumpTo(0);
        _isAnimatingToBottom = false;
      }
      return;
    }

    if (widget.buffer.isPaused || _scrolledUp) return;
    if (deltaCount <= 0 || deltaCount > 3) return;
    if (cursor <= widget.buffer.preloadWatermark) return;

    final pos = _scrollController.smoothPosition;
    if (pos == null ||
        pos.effectiveMode == SmoothScrollMode.off ||
        pos.maxScrollExtent <= 0 ||
        pos.pixels > 24.0) {
      return;
    }

    final shift = (deltaCount * (widget.fontSize * 1.95)).clamp(16.0, 96.0);
    _isAnimatingToBottom = true;
    _scrollController.prepareIncomingAutoScroll(
      shift,
      onComplete: () {
        if (!mounted) return;
        _isAnimatingToBottom = false;
        _onScroll();
      },
    );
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
        _scrollController.smoothScrollTo(approxOffset);
        return;
      }
    }
  }

  void _scrollByPage(double direction) {
    if (!_scrollController.hasClients) return;
    final step = _scrollController.position.viewportDimension * 0.85 * direction;
    _scrollController.smoothScrollBy(step);
  }

  void _scrollByLine(double direction) {
    if (!_scrollController.hasClients) return;
    _scrollController.smoothScrollBy(60.0 * direction);
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.smoothScrollTo(
      _scrollController.position.maxScrollExtent,
      isUser: true,
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _hoverPreview.hide(immediate: true);
    final offset = _scrollController.offset;
    if (_isAnimatingToBottom) {
      if (offset <= 1.0) {
        _isAnimatingToBottom = false;
      }
      return;
    }
    final up = offset > 24.0;
    if (up != _scrolledUp) {
      setState(() => _scrolledUp = up);
      _syncPaused();
    }
  }

  void _syncPaused() {
    final shouldPause =
        _scrolledUp ||
        _hasSelection ||
        _contextMenuOpen ||
        (_pauseOnHover && _hovered);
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

  Widget _emptyContextMenu(
    BuildContext context,
    SelectableRegionState selectableRegionState,
  ) => const SizedBox.shrink();

  Future<void> _showChatContextMenu(
    Offset globalPosition,
    ChatMessage? targetMsg,
  ) async {
    if (_contextMenuOpen || !mounted) return;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final hasSelection = _hasSelection;
    final selectedText = _selectedText;
    final canCopy = hasSelection || targetMsg != null;
    final canReply = targetMsg != null && widget.onReplyTap != null;
    final canSelectAll = widget.buffer.visibleLength > 0;

    final items = <PopupMenuEntry<_ChatContextAction>>[
      if (canCopy)
        PopupMenuItem<_ChatContextAction>(
          value: _ChatContextAction.copy,
          height: 36,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                FluentIcons.copy_20_regular,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                l10n.copyLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      if (canReply)
        PopupMenuItem<_ChatContextAction>(
          value: _ChatContextAction.reply,
          height: 36,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                FluentIcons.arrow_reply_20_regular,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                l10n.replyTooltip,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      if (canSelectAll)
        PopupMenuItem<_ChatContextAction>(
          value: _ChatContextAction.selectAll,
          height: 36,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                FluentIcons.select_all_on_20_regular,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                MaterialLocalizations.of(context).selectAllButtonLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
    ];
    if (items.isEmpty) return;

    _selectionAreaKey.currentState?.selectableRegion.hideToolbar();
    _hoverPreview.hide(immediate: true);

    _contextMenuOpen = true;
    _syncPaused();

    _ChatContextAction? selected;
    try {
      selected = await showMenu<_ChatContextAction>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
          Offset.zero & overlay.size,
        ),
        color: scheme.surfaceContainerHigh,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        popUpAnimationStyle: AnimationStyle(
          duration: ripple.motionFast,
          reverseDuration: ripple.motionFast,
        ),
        items: items,
      );
    } finally {
      if (mounted && selected == _ChatContextAction.selectAll) {
        _selectionFocusNode.requestFocus();
        _selectionAreaKey.currentState?.selectableRegion.selectAll(
          SelectionChangedCause.toolbar,
        );
      }
      _contextMenuOpen = false;
      if (mounted) {
        _syncPaused();
        setState(() {});
      }
    }

    if (!mounted || selected == null) return;
    switch (selected) {
      case _ChatContextAction.copy:
        if (hasSelection && selectedText.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: selectedText));
        } else if (targetMsg != null) {
          if (widget.onCopyMessage != null) {
            widget.onCopyMessage!(targetMsg);
          } else {
            await Clipboard.setData(
              ClipboardData(
                text: '${targetMsg.displayName}: ${targetMsg.rawText}',
              ),
            );
          }
        }
      case _ChatContextAction.reply:
        if (targetMsg != null) {
          widget.onReplyTap?.call(targetMsg);
        }
      case _ChatContextAction.selectAll:
        break;
    }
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
      final burst = widget.buffer.isHighVelocityBurst;
      final mode =
          _scrollController.smoothPosition?.effectiveMode ??
          SmoothScrollSettings.mode;
      if (burst || mode == SmoothScrollMode.off) {
        _isAnimatingToBottom = true;
        _scrollController.jumpTo(0);
        _isAnimatingToBottom = false;
      } else {
        _isAnimatingToBottom = true;
        // Clamp very long jumps so the smooth ease-to-bottom stays crisp.
        final clampAt = mode == SmoothScrollMode.verySmooth ? 1800.0 : 1400.0;
        if (_scrollController.offset > clampAt) {
          _scrollController.jumpTo(clampAt);
        }
        _scrollController.smoothScrollTo(
          0,
          onComplete: () {
            if (!mounted) return;
            _isAnimatingToBottom = false;
            _onScroll();
          },
        );
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _hoverPreview.dispose();
    widget.buffer.removeListener(_onBufferChanged);
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _selectionFocusNode.dispose();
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
        if (_pauseOnHover || widget.buffer.isHighVelocityBurst) {
          setState(() {});
        }
      },
      onExit: (_) {
        _hoverPreview.hide();
        if (!_hovered) return;
        _hovered = false;
        _syncPaused();
        if (_pauseOnHover || widget.buffer.isHighVelocityBurst) {
          setState(() {});
        }
      },
      child: Stack(
        children: <Widget>[
          CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              if (_hasSelection)
                const SingleActivator(LogicalKeyboardKey.escape):
                    _clearSelection,
              const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                  _scrollByPage(1.0),
              const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                  _scrollByPage(-1.0),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _scrollByLine(1.0),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _scrollByLine(-1.0),
              const SingleActivator(LogicalKeyboardKey.home): _scrollToTop,
              const SingleActivator(LogicalKeyboardKey.end): _resumeToBottom,
            },
            child: TapRegion(
              groupId: _selectionTapGroupId,
              onTapOutside: (_) {
                if (!_contextMenuOpen) _clearSelection();
              },
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerHover: (event) {
                  if (!widget.emoteHoverPreview ||
                      _primaryPointerDown ||
                      _contextMenuOpen) {
                    _hoverPreview.hide();
                    return;
                  }
                  final box = context.findRenderObject() as RenderBox?;
                  final target = box == null
                      ? null
                      : resolveEmoteHoverTarget(box, event.position);
                  _hoverPreview.handleHover(
                    context: context,
                    globalPosition: event.position,
                    target: target,
                    emoteCache: widget.emoteCache,
                    emoteClock: widget.emoteClock,
                    enabled: widget.emoteHoverPreview,
                    size: widget.emotePreviewSize,
                    delay: widget.emotePreviewDelay,
                  );
                },
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    _hoverPreview.hide(immediate: true);
                  }
                },
                onPointerDown: (event) {
                  _hoverPreview.hide(immediate: true);
                  if ((event.buttons & kPrimaryMouseButton) != 0) {
                    _primaryPointerDown = true;
                  }
                  if (event.buttons == kSecondaryMouseButton) {
                    _secondaryDownPosition = event.position;
                  } else {
                    _secondaryDownPosition = null;
                    _rightClickedMessage = null;
                  }
                },
                onPointerUp: (event) {
                  _primaryPointerDown = false;
                  final downPos = _secondaryDownPosition;
                  final targetMsg = _rightClickedMessage;
                  _secondaryDownPosition = null;
                  _rightClickedMessage = null;
                  if (downPos != null &&
                      (event.position - downPos).distance <= kTouchSlop) {
                    // ignore: unawaited_futures
                    _showChatContextMenu(event.position, targetMsg);
                  }
                },
                onPointerCancel: (_) {
                  _primaryPointerDown = false;
                  _secondaryDownPosition = null;
                  _rightClickedMessage = null;
                },
                child: SelectionArea(
                  key: _selectionAreaKey,
                  focusNode: _selectionFocusNode,
                  onSelectionChanged: _onSelectionChanged,
                  contextMenuBuilder: _emptyContextMenu,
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
                        !burst || _hovered || _hasSelection || _contextMenuOpen;
                    final animateThreshold = _highestSeenAbsIdx;
                    if (cursor - 1 > _highestSeenAbsIdx) {
                      _highestSeenAbsIdx = cursor - 1;
                    }
                    final innerList = ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      // Tight cacheExtent keeps off-screen emotes detached.
                      scrollCacheExtent: const ScrollCacheExtent.pixels(40),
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
                        final msg = widget.buffer.messageAtReverseIndex(index);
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
                          clearedChatMessageMode: widget.clearedChatMessageMode,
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
                    );
                    final listView = RepaintBoundary(
                      child: NotificationListener<UserScrollNotification>(
                        onNotification: (notification) {
                          if (_isAnimatingToBottom &&
                              notification.direction != ScrollDirection.idle) {
                            _isAnimatingToBottom = false;
                          }
                          return false;
                        },
                        child: SmoothWheelScrollWrapper(
                          controller: _scrollController,
                          reverse: true,
                          child: Scrollbar(
                            controller: _scrollController,
                            child: widget.smoothScrollMode != null
                                ? SmoothScrollScope(
                                    mode: widget.smoothScrollMode!,
                                    child: innerList,
                                  )
                                : innerList,
                          ),
                        ),
                      ),
                    );
                    return selectionEnabled
                        ? _ChatSelectionContainer(child: listView)
                        : SelectionContainer.disabled(child: listView);
                  },
                ),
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
                        (_pauseOnHover && _hovered));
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

class _ChatSelectionContainer extends StatefulWidget {
  const _ChatSelectionContainer({required this.child});

  final Widget child;

  @override
  State<_ChatSelectionContainer> createState() =>
      _ChatSelectionContainerState();
}

class _ChatSelectionContainerState extends State<_ChatSelectionContainer> {
  final ChatListSelectionDelegate _delegate = ChatListSelectionDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectionContainer(delegate: _delegate, child: widget.child);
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
