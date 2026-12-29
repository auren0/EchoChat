import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/decoded_emote.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../models/badge.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';

extension EmotePreviewSizeConfig on EmotePreviewSize {
  double get imageHeight => switch (this) {
    EmotePreviewSize.small => 64.0,
    EmotePreviewSize.medium => 96.0,
    EmotePreviewSize.large => 128.0,
  };

  double get maxCardWidth => switch (this) {
    EmotePreviewSize.small => 204.0,
    EmotePreviewSize.medium => 252.0,
    EmotePreviewSize.large => 300.0,
  };
}

extension EmotePreviewDelayConfig on EmotePreviewDelay {
  Duration get duration => switch (this) {
    EmotePreviewDelay.instant => Duration.zero,
    EmotePreviewDelay.short => const Duration(milliseconds: 250),
    EmotePreviewDelay.normal => const Duration(milliseconds: 500),
  };
}

/// Target resolved by hit-testing the chat list or emote picker under the cursor.
@immutable
sealed class EmoteHoverTarget {
  const EmoteHoverTarget();
}

@immutable
final class EmoteHoverItem extends EmoteHoverTarget {
  const EmoteHoverItem(this.emote);

  final ChatEmote emote;

  @override
  bool operator ==(Object other) =>
      other is EmoteHoverItem &&
      other.emote.cacheKey == emote.cacheKey &&
      other.emote.code == emote.code;

  @override
  int get hashCode => Object.hash(emote.cacheKey, emote.code);
}

@immutable
final class BadgeHoverItem extends EmoteHoverTarget {
  const BadgeHoverItem(this.badge);

  final ChatBadge badge;

  @override
  bool operator ==(Object other) =>
      other is BadgeHoverItem && other.badge.cacheKey == badge.cacheKey;

  @override
  int get hashCode => badge.cacheKey.hashCode;
}

/// Formats the localized type line for an emote (e.g. "Channel 7TV Emote",
/// "Global BTTV Emote", "Personal FFZ Emote", "Twitch Emote").
String formatEmoteTypeLine(AppLocalizations l10n, ChatEmote emote) {
  final provider = emote.providerLabel;
  if (!emote.hasExplicitScope) {
    return l10n.emoteTypeGeneric(provider);
  }
  return switch (emote.scope) {
    EmoteScope.channel => l10n.emoteTypeChannel(provider),
    EmoteScope.global => l10n.emoteTypeGlobal(provider),
    EmoteScope.personal => l10n.emoteTypePersonal(provider),
  };
}

/// Performs a single lightweight render-tree hit test at [globalPosition]
/// within [rootBox] to resolve the hovered [ChatEmote] (including zero-width
/// stacked overlays) or [ChatBadge] without per-emote [MouseRegion] widgets.
EmoteHoverTarget? resolveEmoteHoverTarget(
  RenderBox rootBox,
  Offset globalPosition,
) {
  if (!rootBox.attached || !rootBox.hasSize) return null;
  final localPos = rootBox.globalToLocal(globalPosition);
  if (!rootBox.paintBounds.contains(localPos)) return null;

  final result = BoxHitTestResult();
  rootBox.hitTest(result, position: localPos);

  for (final entry in result.path) {
    final target = entry.target;
    if (target is RenderAnimatedEmote) {
      final data = target.hoverData;
      if (data is EmoteSegment) {
        if (data.overlays.isNotEmpty && entry is BoxHitTestEntry) {
          final overlayIdx = target.resolveOverlayIndexAt(entry.localPosition);
          if (overlayIdx >= 0 && overlayIdx < data.overlays.length) {
            return EmoteHoverItem(data.overlays[overlayIdx]);
          }
        }
        return EmoteHoverItem(data.emote);
      }
      if (data is ChatEmote) {
        return EmoteHoverItem(data);
      }
      if (data is ChatBadge) {
        return BadgeHoverItem(data);
      }
    } else if (target is RenderMetaData) {
      final data = target.metaData;
      if (data is EmoteSegment) {
        return EmoteHoverItem(data.emote);
      }
      if (data is ChatEmote) {
        return EmoteHoverItem(data);
      }
      if (data is ChatBadge) {
        return BadgeHoverItem(data);
      }
    }
  }
  return null;
}

@immutable
class _EmotePreviewState {
  const _EmotePreviewState({
    required this.visible,
    required this.target,
    required this.cursorPosition,
    required this.size,
  });

  static const _EmotePreviewState hidden = _EmotePreviewState(
    visible: false,
    target: null,
    cursorPosition: Offset.zero,
    size: EmotePreviewSize.medium,
  );

  final bool visible;
  final EmoteHoverTarget? target;
  final Offset cursorPosition;
  final EmotePreviewSize size;

  _EmotePreviewState copyWith({
    bool? visible,
    EmoteHoverTarget? target,
    Offset? cursorPosition,
    EmotePreviewSize? size,
  }) {
    return _EmotePreviewState(
      visible: visible ?? this.visible,
      target: target ?? this.target,
      cursorPosition: cursorPosition ?? this.cursorPosition,
      size: size ?? this.size,
    );
  }
}

/// Manages a single [OverlayEntry] and hover delay timer for emote & badge
/// hover previews without triggering widget rebuilds on the underlying list.
class EmoteHoverPreviewController {
  OverlayEntry? _entry;
  Timer? _delayTimer;
  Timer? _removeTimer;
  EmoteHoverTarget? _pendingTarget;
  Offset _pendingGlobalPos = Offset.zero;
  bool _disposed = false;

  EmoteCache? _emoteCache;
  SharedEmoteClock? _emoteClock;

  final ValueNotifier<_EmotePreviewState> _state =
      ValueNotifier<_EmotePreviewState>(_EmotePreviewState.hidden);

  bool get isShowing => _entry != null && _state.value.visible;
  bool get hasOverlayEntry => _entry != null;

  void handleHover({
    required BuildContext context,
    required Offset globalPosition,
    required EmoteHoverTarget? target,
    required EmoteCache emoteCache,
    required SharedEmoteClock emoteClock,
    required bool enabled,
    required EmotePreviewSize size,
    required EmotePreviewDelay delay,
  }) {
    if (_disposed) return;
    if (!enabled || target == null) {
      hide();
      return;
    }

    _emoteCache = emoteCache;
    _emoteClock = emoteClock;
    _pendingGlobalPos = globalPosition;

    if (target == _pendingTarget) {
      if (_state.value.visible) {
        final overlayPos = _toOverlayOffset(context, globalPosition);
        if (overlayPos != null) {
          _state.value = _state.value.copyWith(
            cursorPosition: overlayPos,
            size: size,
          );
        }
      }
      return;
    }

    _pendingTarget = target;
    _delayTimer?.cancel();
    _removeTimer?.cancel();

    // If a preview is already visible, switch smoothly without re-waiting.
    if (_state.value.visible && _entry != null) {
      _showNow(context, target, globalPosition, size);
      return;
    }

    final d = delay.duration;
    if (d == Duration.zero) {
      _showNow(context, target, globalPosition, size);
    } else {
      _delayTimer = Timer(d, () {
        if (_disposed || !context.mounted) return;
        if (_pendingTarget != target) return;
        _showNow(context, target, _pendingGlobalPos, size);
      });
    }
  }

  Offset? _toOverlayOffset(BuildContext context, Offset globalPosition) {
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) return null;
    return overlayBox.globalToLocal(globalPosition);
  }

  void _showNow(
    BuildContext context,
    EmoteHoverTarget target,
    Offset globalPosition,
    EmotePreviewSize size,
  ) {
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null || overlayBox == null || !overlayBox.hasSize) return;

    final overlayPos = overlayBox.globalToLocal(globalPosition);
    _removeTimer?.cancel();

    _state.value = _EmotePreviewState(
      visible: true,
      target: target,
      cursorPosition: overlayPos,
      size: size,
    );

    if (_entry == null) {
      _entry = OverlayEntry(
        builder: (overlayContext) {
          return RepaintBoundary(
            child: IgnorePointer(
              child: ValueListenableBuilder<_EmotePreviewState>(
                valueListenable: _state,
                builder: (ctx, st, _) {
                  final t = st.target;
                  final cache = _emoteCache;
                  final clock = _emoteClock;
                  if (t == null || cache == null || clock == null) {
                    return const SizedBox.shrink();
                  }
                  return CustomSingleChildLayout(
                    delegate: _FloatingPreviewLayoutDelegate(
                      cursorPosition: st.cursorPosition,
                    ),
                    child: _AnimatedPreviewCard(
                      visible: st.visible,
                      target: t,
                      size: st.size,
                      emoteCache: cache,
                      emoteClock: clock,
                    ),
                  );
                },
              ),
            ),
          );
        },
      );
      overlay.insert(_entry!);
    }
  }

  void hide({bool immediate = false}) {
    _delayTimer?.cancel();
    _delayTimer = null;
    _pendingTarget = null;

    if (_entry == null) return;

    if (immediate) {
      _removeTimer?.cancel();
      _removeTimer = null;
      _state.value = _EmotePreviewState.hidden;
      _entry?.remove();
      _entry = null;
      return;
    }

    if (_state.value.visible) {
      _state.value = _state.value.copyWith(visible: false);
    }
    _removeTimer?.cancel();
    _removeTimer = Timer(const Duration(milliseconds: 140), () {
      if (_disposed) return;
      if (!_state.value.visible) {
        _entry?.remove();
        _entry = null;
        _state.value = _EmotePreviewState.hidden;
      }
    });
  }

  void dispose() {
    _disposed = true;
    _delayTimer?.cancel();
    _delayTimer = null;
    _removeTimer?.cancel();
    _removeTimer = null;
    _entry?.remove();
    _entry = null;
    _state.dispose();
  }
}

class _FloatingPreviewLayoutDelegate extends SingleChildLayoutDelegate {
  const _FloatingPreviewLayoutDelegate({required this.cursorPosition});

  static const double _screenPadding = 10.0;
  static const double _cursorGap = 14.0;

  final Offset cursorPosition;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return constraints.loosen();
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max(
      _screenPadding,
      size.width - childSize.width - _screenPadding,
    );
    final maxY = math.max(
      _screenPadding,
      size.height - childSize.height - _screenPadding,
    );

    // Center horizontally on cursor and clamp inside window bounds.
    final preferredX = cursorPosition.dx - childSize.width / 2;
    final x = preferredX.clamp(_screenPadding, maxX);

    // Prefer placing above the cursor; flip below if near the top edge.
    var y = cursorPosition.dy - childSize.height - _cursorGap;
    if (y < _screenPadding) {
      y = cursorPosition.dy + _cursorGap + 6.0;
    }
    y = y.clamp(_screenPadding, maxY);

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_FloatingPreviewLayoutDelegate oldDelegate) {
    return oldDelegate.cursorPosition != cursorPosition;
  }
}

class _AnimatedPreviewCard extends StatefulWidget {
  const _AnimatedPreviewCard({
    required this.visible,
    required this.target,
    required this.size,
    required this.emoteCache,
    required this.emoteClock,
  });

  final bool visible;
  final EmoteHoverTarget target;
  final EmotePreviewSize size;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;

  @override
  State<_AnimatedPreviewCard> createState() => _AnimatedPreviewCardState();
}

class _AnimatedPreviewCardState extends State<_AnimatedPreviewCard>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double>? _opacity;
  Animation<double>? _scale;
  bool _initialized = false;

  void _ensureController(EchoChatMotionData motion) {
    if (_ctrl != null) return;
    final ctrl = AnimationController(
      vsync: this,
      duration: motion.fast,
      reverseDuration: motion.fast,
    );
    final opacity = CurvedAnimation(
      parent: ctrl,
      curve: motion.curve,
      reverseCurve: motion.reverseCurve,
    );
    _ctrl = ctrl;
    _opacity = opacity;
    _scale = motion.isFull
        ? Tween<double>(begin: 0.92, end: 1.0).animate(opacity)
        : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = EchoChatMotion.of(context);
    if (!_initialized) {
      _initialized = true;
      if (motion.enabled) {
        _ensureController(motion);
        if (widget.visible) {
          // ignore: unawaited_futures
          _ctrl!.forward();
        }
      }
    } else if (motion.isOff) {
      _ctrl?.dispose();
      _ctrl = null;
      _opacity = null;
      _scale = null;
    }
  }

  @override
  void didUpdateWidget(_AnimatedPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ctrl = _ctrl;
    if (ctrl == null) return;
    if (widget.visible && !oldWidget.visible) {
      // ignore: unawaited_futures
      ctrl.forward();
    } else if (!widget.visible && oldWidget.visible) {
      // ignore: unawaited_futures
      ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = switch (widget.target) {
      EmoteHoverItem(:final emote) => _EmotePreviewCard(
        emote: emote,
        size: widget.size,
        emoteCache: widget.emoteCache,
        emoteClock: widget.emoteClock,
      ),
      BadgeHoverItem(:final badge) => _BadgeTooltipCard(
        badge: badge,
        emoteCache: widget.emoteCache,
        emoteClock: widget.emoteClock,
      ),
    };
    final opacity = _opacity;
    if (opacity == null) {
      return widget.visible ? card : const SizedBox.shrink();
    }
    final scale = _scale;
    if (scale == null) {
      return FadeTransition(opacity: opacity, child: card);
    }
    return FadeTransition(
      opacity: opacity,
      child: ScaleTransition(scale: scale, child: card),
    );
  }
}

class _EmotePreviewCard extends StatelessWidget {
  const _EmotePreviewCard({
    required this.emote,
    required this.size,
    required this.emoteCache,
    required this.emoteClock,
  });

  final ChatEmote emote;
  final EmotePreviewSize size;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final maxWidth = size.maxCardWidth;
    final imageHeight = size.imageHeight;
    final typeLine = formatEmoteTypeLine(l10n, emote);
    final author = emote.author?.trim();

    return Material(
      key: const ValueKey<String>('emote-hover-preview-card'),
      elevation: 10,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: 120, maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _HighResEmotePreview(
                emote: emote,
                cache: emoteCache,
                clock: emoteClock,
                height: imageHeight,
                maxWidth: maxWidth - 28,
              ),
              const SizedBox(height: 8),
              Text(
                emote.code,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                typeLine,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (author != null && author.isNotEmpty) ...<Widget>[
                const SizedBox(height: 1),
                Text(
                  l10n.emotePreviewBy(author),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HighResEmotePreview extends StatefulWidget {
  const _HighResEmotePreview({
    required this.emote,
    required this.cache,
    required this.clock,
    required this.height,
    required this.maxWidth,
  });

  final ChatEmote emote;
  final EmoteCache cache;
  final SharedEmoteClock clock;
  final double height;
  final double maxWidth;

  @override
  State<_HighResEmotePreview> createState() => _HighResEmotePreviewState();
}

class _HighResEmotePreviewState extends State<_HighResEmotePreview> {
  DecodedEmote? _decoded;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(_HighResEmotePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emote.cacheKey != widget.emote.cacheKey ||
        oldWidget.emote.effectivePreviewUrl !=
            widget.emote.effectivePreviewUrl ||
        oldWidget.height != widget.height) {
      _resolve();
    }
  }

  void _resolve() {
    final e = widget.emote;
    final previewKey = e.previewCacheKey;
    final hiHit = widget.cache.getSync(previewKey);
    if (hiHit != null) {
      _decoded = hiHit;
      return;
    }

    // Show already-cached inline emote immediately while lazily loading hi-res.
    final baseHit = widget.cache.getSync(e.cacheKey);
    _decoded = baseHit;

    final previewUrl = e.effectivePreviewUrl;
    if (!previewUrl.startsWith('http://') &&
        !previewUrl.startsWith('https://')) {
      return;
    }

    // ignore: unawaited_futures
    _loadHighRes(previewUrl, previewKey);
  }

  Future<void> _loadHighRes(String url, String key) async {
    final dpr =
        ui.PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ??
        1.0;
    final targetH = (widget.height * dpr).round().clamp(64, 256);
    final loaded = await widget.cache.load(
      url,
      cacheKey: key,
      targetHeight: targetH,
    );
    if (!mounted || widget.emote.previewCacheKey != key) return;
    if (loaded != null) {
      setState(() => _decoded = loaded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final decoded = _decoded;
    if (decoded == null) {
      final aspect = (widget.emote.aspectRatio ?? 1.0).clamp(0.5, 3.0);
      final w = (widget.height * aspect).clamp(32.0, widget.maxWidth);
      return SizedBox(
        width: w,
        height: widget.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    // Constrain tall/wide emotes so aspect ratio stays faithful inside the card.
    final aspect = decoded.aspectRatio.clamp(0.4, 4.5);
    var displayHeight = widget.height;
    if (displayHeight * aspect > widget.maxWidth) {
      displayHeight = widget.maxWidth / aspect;
    }

    return AnimatedEmoteWidget(
      emote: decoded,
      clock: widget.clock,
      height: displayHeight,
      maxWidth: widget.maxWidth,
    );
  }
}

class _BadgeTooltipCard extends StatelessWidget {
  const _BadgeTooltipCard({
    required this.badge,
    required this.emoteCache,
    required this.emoteClock,
  });

  final ChatBadge badge;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desc = badge.description?.trim();
    final cached = emoteCache.getSync(badge.cacheKey);

    return Material(
      key: const ValueKey<String>('badge-hover-tooltip-card'),
      elevation: 8,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (cached != null) ...<Widget>[
                AnimatedEmoteWidget(
                  emote: cached,
                  clock: emoteClock,
                  height: 22,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      badge.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (desc != null &&
                        desc.isNotEmpty &&
                        desc != badge.title) ...<Widget>[
                      const SizedBox(height: 1),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
