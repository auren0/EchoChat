import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'decoded_emote.dart';
import 'emote_cache.dart';
import 'shared_emote_clock.dart';

/// Visual modifiers applied by BTTV / FFZ / 7TV zero-width effect emotes.
@immutable
class EmoteEffects {
  const EmoteEffects({
    this.flipX = false,
    this.flipY = false,
    this.wide = false,
    this.cursed = false,
    this.rainbow = false,
    this.shake = false,
    this.slide = false,
    this.jam = false,
  });

  static const EmoteEffects none = EmoteEffects();

  final bool flipX;
  final bool flipY;
  final bool wide;
  final bool cursed;
  final bool rainbow;
  final bool shake;
  final bool slide;
  final bool jam;

  bool get isAnimated => rainbow || shake || slide || jam;
  bool get hasAny =>
      flipX || flipY || wide || cursed || rainbow || shake || slide || jam;

  EmoteEffects merge(EmoteEffects other) {
    return EmoteEffects(
      flipX: flipX ^ other.flipX,
      flipY: flipY ^ other.flipY,
      wide: wide || other.wide,
      cursed: cursed || other.cursed,
      rainbow: rainbow || other.rainbow,
      shake: shake || other.shake,
      slide: slide || other.slide,
      jam: jam || other.jam,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EmoteEffects &&
      flipX == other.flipX &&
      flipY == other.flipY &&
      wide == other.wide &&
      cursed == other.cursed &&
      rainbow == other.rainbow &&
      shake == other.shake &&
      slide == other.slide &&
      jam == other.jam;

  @override
  int get hashCode =>
      Object.hash(flipX, flipY, wide, cursed, rainbow, shake, slide, jam);
}

/// Custom [LeafRenderObjectWidget] that paints a decoded static/animated emote
/// (plus optional zero-width overlays and BTTV/FFZ effects) driven by a single
/// [SharedEmoteClock].
///
/// Only subscribes to the clock while attached to the render tree (visible in
/// the viewport), and only calls [RenderObject.markNeedsPaint] when the active
/// frame actually advances.
class AnimatedEmoteWidget extends LeafRenderObjectWidget {
  const AnimatedEmoteWidget({
    super.key,
    required this.emote,
    required this.clock,
    this.height = 28.0,
    this.maxWidth = 140.0,
    this.overlays = const <DecodedEmote>[],
    this.effects = EmoteEffects.none,
    this.hoverData,
  });

  final DecodedEmote emote;
  final SharedEmoteClock clock;
  final double height;
  final double maxWidth;
  final List<DecodedEmote> overlays;
  final EmoteEffects effects;
  final Object? hoverData;

  @override
  RenderAnimatedEmote createRenderObject(BuildContext context) {
    return RenderAnimatedEmote(
      emote: emote,
      clock: clock,
      emoteHeight: height,
      maxWidth: maxWidth,
      overlays: overlays,
      effects: effects,
      hoverData: hoverData,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderAnimatedEmote renderObject,
  ) {
    renderObject
      ..emote = emote
      ..clock = clock
      ..emoteHeight = height
      ..maxWidth = maxWidth
      ..overlays = overlays
      ..effects = effects
      ..hoverData = hoverData;
  }
}

class RenderAnimatedEmote extends RenderBox {
  RenderAnimatedEmote({
    required this._emote,
    required this._clock,
    required this._emoteHeight,
    required this._maxWidth,
    required this._overlays,
    required this._effects,
    this.hoverData,
  });

  DecodedEmote _emote;
  SharedEmoteClock _clock;
  double _emoteHeight;
  double _maxWidth;
  List<DecodedEmote> _overlays;
  EmoteEffects _effects;
  Object? hoverData;

  set maxWidth(double value) {
    if (_maxWidth == value) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  /// Resolves the topmost zero-width overlay index covering [localPosition],
  /// or `-1` if [localPosition] hits the base emote.
  int resolveOverlayIndexAt(Offset localPosition) {
    if (_overlays.isEmpty || !hasSize) return -1;
    final center = (Offset.zero & size).center;
    for (var i = _overlays.length - 1; i >= 0; i--) {
      final overlay = _overlays[i];
      if (overlay.isDisposed) continue;
      final oAspect = overlay.aspectRatio.clamp(0.4, 4.0);
      final oH = size.height;
      final oW = math.min(size.width * 1.35, oH * oAspect);
      final oRect = Rect.fromCenter(center: center, width: oW, height: oH);
      if (oRect.contains(localPosition)) return i;
    }
    return -1;
  }

  @override
  bool hitTestSelf(Offset position) => hoverData != null;

  bool _subscribed = false;
  bool _retained = false;
  int _lastPrimaryFrame = -1;
  int _lastOverlayHash = -1;
  int _lastElapsedMs = 0;

  static final Paint _basePaint = Paint()..filterQuality = FilterQuality.low;

  static const ColorFilter _cursedFilter = ColorFilter.matrix(<double>[
    0.35, 0.59, 0.11, 0, -25,
    0.35, 0.59, 0.11, 0, -25,
    0.35, 0.59, 0.11, 0, -25,
    0, 0, 0, 1, 0,
  ]);

  bool get _needsClock {
    if (_emote.isAnimated || _effects.isAnimated) return true;
    for (final overlay in _overlays) {
      if (overlay.isAnimated) return true;
    }
    return false;
  }

  set emote(DecodedEmote value) {
    if (identical(_emote, value)) return;
    if (_retained) {
      _emote.release();
      value.retain();
    }
    _emote = value;
    _lastPrimaryFrame = -1;
    _syncClockSubscription();
    markNeedsLayout();
  }

  set clock(SharedEmoteClock value) {
    if (identical(_clock, value)) return;
    final wasSubscribed = _subscribed;
    if (wasSubscribed) {
      _clock.removeListener(_onClockTick);
      _subscribed = false;
    }
    _clock = value;
    _syncClockSubscription();
  }

  set emoteHeight(double value) {
    if (_emoteHeight == value) return;
    _emoteHeight = value;
    markNeedsLayout();
  }

  set overlays(List<DecodedEmote> value) {
    if (_listIdentical(_overlays, value)) return;
    if (_retained) {
      for (final o in _overlays) {
        o.release();
      }
      for (final o in value) {
        o.retain();
      }
    }
    _overlays = value;
    _lastOverlayHash = -1;
    _syncClockSubscription();
    markNeedsPaint();
  }

  set effects(EmoteEffects value) {
    if (_effects == value) return;
    final wideChanged = _effects.wide != value.wide;
    _effects = value;
    _syncClockSubscription();
    if (wideChanged) {
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  static bool _listIdentical(List<DecodedEmote> a, List<DecodedEmote> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (!_retained) {
      _emote.retain();
      for (final o in _overlays) {
        o.retain();
      }
      _retained = true;
    }
    _syncClockSubscription();
  }

  @override
  void detach() {
    if (_subscribed) {
      _clock.removeListener(_onClockTick);
      _subscribed = false;
    }
    if (_retained) {
      _emote.release();
      for (final o in _overlays) {
        o.release();
      }
      _retained = false;
    }
    super.detach();
  }

  void _syncClockSubscription() {
    final shouldSubscribe = attached && _needsClock;
    if (shouldSubscribe && !_subscribed) {
      _clock.addListener(_onClockTick);
      _subscribed = true;
    } else if (!shouldSubscribe && _subscribed) {
      _clock.removeListener(_onClockTick);
      _subscribed = false;
    }
  }

  void _onClockTick(int elapsedMs) {
    _lastElapsedMs = elapsedMs;
    if (_effects.isAnimated) {
      markNeedsPaint();
      return;
    }
    final nextPrimary = _emote.frameIndexAt(elapsedMs);
    var nextOverlayHash = 0;
    for (var i = 0; i < _overlays.length; i++) {
      nextOverlayHash =
          (nextOverlayHash * 31) ^ _overlays[i].frameIndexAt(elapsedMs);
    }
    if (nextPrimary != _lastPrimaryFrame ||
        nextOverlayHash != _lastOverlayHash) {
      _lastPrimaryFrame = nextPrimary;
      _lastOverlayHash = nextOverlayHash;
      markNeedsPaint();
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final aspect = _emote.aspectRatio.clamp(0.4, 4.5);
    final wideScale = _effects.wide ? 1.85 : 1.0;
    final w = (_emoteHeight * aspect * wideScale).clamp(12.0, _maxWidth);
    return constraints.constrain(Size(w, _emoteHeight));
  }

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    return size.height * 0.82;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_emote.isDisposed) return;
    final canvas = context.canvas;
    final elapsed = _subscribed ? _lastElapsedMs : _clock.elapsedMs;
    final primaryIdx = _emote.frameIndexAt(elapsed);
    _lastPrimaryFrame = primaryIdx;
    final primaryImg = _emote.frames[primaryIdx].image;

    final dst = offset & size;
    final needsTransform = _effects.hasAny;

    if (needsTransform) {
      canvas.save();
      final center = dst.center;
      canvas.translate(center.dx, center.dy);
      if (_effects.shake) {
        final phase = elapsed * 0.06;
        canvas.translate(math.sin(phase) * 2.0, math.cos(phase * 1.3) * 1.6);
      }
      if (_effects.jam) {
        final angle = math.sin(elapsed * 0.015) * 0.18;
        canvas.rotate(angle);
      }
      if (_effects.slide) {
        final shift = ((elapsed % 900) / 900.0 - 0.5) * size.width * 0.35;
        canvas.translate(shift, 0);
      }
      canvas.scale(_effects.flipX ? -1.0 : 1.0, _effects.flipY ? -1.0 : 1.0);
      canvas.translate(-center.dx, -center.dy);
    }

    Paint paint = _basePaint;
    if (_effects.cursed) {
      paint = Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = _cursedFilter;
    } else if (_effects.rainbow) {
      final hue = (elapsed * 0.18) % 360.0;
      final tint = HSVColor.fromAHSV(1.0, hue, 0.75, 1.0).toColor();
      paint = Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate);
    }

    _drawImage(canvas, primaryImg, dst, paint);

    // Draw zero-width overlays centered on the base emote.
    for (final overlay in _overlays) {
      if (overlay.isDisposed) continue;
      final oIdx = overlay.frameIndexAt(elapsed);
      final oImg = overlay.frames[oIdx].image;
      final oAspect = overlay.aspectRatio.clamp(0.4, 4.0);
      final oH = size.height;
      final oW = math.min(size.width * 1.35, oH * oAspect);
      final oRect = Rect.fromCenter(
        center: dst.center,
        width: oW,
        height: oH,
      );
      _drawImage(canvas, oImg, oRect, _basePaint);
    }

    if (needsTransform) {
      canvas.restore();
    }
  }

  static void _drawImage(
    Canvas canvas,
    ui.Image image,
    Rect dst,
    Paint paint,
  ) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(image, src, dst, paint);
  }
}

/// Loads an emote (and optional zero-width overlays) via [EmoteCache] with a
/// zero-overhead synchronous fast path when already decoded in memory.
class CachedEmoteWidget extends StatefulWidget {
  const CachedEmoteWidget({
    super.key,
    required this.url,
    required this.cacheKey,
    required this.fallbackCode,
    required this.cache,
    required this.clock,
    this.height = 28.0,
    this.maxWidth = 140.0,
    this.aspectRatio,
    this.overlaySpecs = const <({String key, String url})>[],
    this.effects = EmoteEffects.none,
    this.tooltip,
    this.hoverData,
  });

  final String url;
  final String cacheKey;
  final String fallbackCode;
  final EmoteCache cache;
  final SharedEmoteClock clock;
  final double height;
  final double maxWidth;
  final double? aspectRatio;
  final List<({String key, String url})> overlaySpecs;
  final EmoteEffects effects;
  final String? tooltip;
  final Object? hoverData;

  @override
  State<CachedEmoteWidget> createState() => _CachedEmoteWidgetState();
}

class _CachedEmoteWidgetState extends State<CachedEmoteWidget> {
  DecodedEmote? _primary;
  List<DecodedEmote> _overlays = const <DecodedEmote>[];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _resolveSyncOrAsync();
  }

  @override
  void didUpdateWidget(CachedEmoteWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey ||
        oldWidget.overlaySpecs.length != widget.overlaySpecs.length) {
      _failed = false;
      _resolveSyncOrAsync();
    }
  }

  void _resolveSyncOrAsync() {
    final hit = widget.cache.getSync(widget.cacheKey);
    _primary = hit;

    final resolvedOverlays = <DecodedEmote>[];
    var missingOverlay = false;
    for (final spec in widget.overlaySpecs) {
      final oHit = widget.cache.getSync(spec.key);
      if (oHit != null) {
        resolvedOverlays.add(oHit);
      } else {
        missingOverlay = true;
      }
    }
    _overlays = resolvedOverlays;

    if (hit == null &&
        !widget.url.startsWith('http://') &&
        !widget.url.startsWith('https://')) {
      _failed = true;
      return;
    }

    if (hit == null || missingOverlay) {
      // ignore: unawaited_futures
      _loadAsync();
    }
  }

  Future<void> _loadAsync() async {
    final key = widget.cacheKey;
    final targetH = EmoteCache.recommendedTargetHeight(
      logicalHeight: widget.height,
    );
    final primary =
        _primary ??
        await widget.cache.load(
          widget.url,
          cacheKey: key,
          targetHeight: targetH,
        );

    final overlays = <DecodedEmote>[];
    for (final spec in widget.overlaySpecs) {
      final o = await widget.cache.load(
        spec.url,
        cacheKey: spec.key,
        targetHeight: targetH,
      );
      if (o != null) overlays.add(o);
    }

    if (!mounted || widget.cacheKey != key) return;
    if (primary != null) {
      setState(() {
        _primary = primary;
        _overlays = overlays;
        _failed = false;
      });
    } else if (!_failed) {
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = _primary;
    if (primary == null) {
      final aspect = (widget.aspectRatio ?? 1.0).clamp(0.6, 3.5);
      final wideScale = widget.effects.wide ? 1.85 : 1.0;
      final reservedWidth = (widget.height * aspect * wideScale).clamp(
        16.0,
        112.0,
      );
      if (_failed) {
        if (widget.fallbackCode.isEmpty) {
          return const SizedBox.shrink();
        }
        Widget fallback = SizedBox(
          height: widget.height,
          child: Center(
            widthFactor: 1,
            child: Text(
              widget.fallbackCode,
              style: TextStyle(
                fontSize: widget.height * 0.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
        if (widget.hoverData != null) {
          fallback = MetaData(
            metaData: widget.hoverData,
            behavior: HitTestBehavior.translucent,
            child: fallback,
          );
        }
        return fallback;
      }
      // Fixed-size soft placeholder prevents layout jumping while decoding.
      Widget placeholder = SizedBox(
        width: reservedWidth,
        height: widget.height,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      );
      if (widget.hoverData != null) {
        placeholder = MetaData(
          metaData: widget.hoverData,
          behavior: HitTestBehavior.translucent,
          child: placeholder,
        );
      }
      return placeholder;
    }

    final emoteWidget = AnimatedEmoteWidget(
      emote: primary,
      clock: widget.clock,
      height: widget.height,
      maxWidth: widget.maxWidth,
      overlays: _overlays,
      effects: widget.effects,
      hoverData: widget.hoverData,
    );

    if (widget.tooltip == null) return emoteWidget;
    return Tooltip(message: widget.tooltip!, child: emoteWidget);
  }
}
