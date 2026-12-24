import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/app_storage.dart';

/// Process-wide fallback for the active [SmoothScrollMode], updated by
/// `SettingsNotifier` so every [SmoothScrollController] reads the latest
/// preference without triggering widget rebuilds of long lists.
abstract final class SmoothScrollSettings {
  static SmoothScrollMode mode = SmoothScrollMode.smooth;
}

/// Optional [InheritedWidget] override for [SmoothScrollMode] in a subtree
/// (mounted by `EchoChatApp` and handy for isolated widget tests).
class SmoothScrollScope extends InheritedWidget {
  const SmoothScrollScope({super.key, required this.mode, required super.child});

  final SmoothScrollMode mode;

  static SmoothScrollMode? maybeOf(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<SmoothScrollScope>()
        ?.mode;
  }

  @override
  bool updateShouldNotify(SmoothScrollScope oldWidget) =>
      mode != oldWidget.mode;
}

/// Tracks the [PointerDeviceKind] of the in-flight [PointerScrollEvent] during
/// hit-test dispatch, right before `PointerSignalResolver.resolve` invokes
/// `ScrollPosition.pointerScroll`.
abstract final class SmoothScrollPointerTracker {
  static PointerDeviceKind? _lastKind;
  static int _lastTimeStampMicros = -1;

  static void record(PointerScrollEvent event) {
    _lastKind = event.kind;
    _lastTimeStampMicros = event.timeStamp.inMicroseconds;
  }

  /// Returns the recorded [PointerDeviceKind] for the current pointer scroll
  /// event (defaulting to [PointerDeviceKind.mouse] when no tracker listener
  /// was mounted above the scrollable).
  static PointerDeviceKind consumeKind() {
    final kind = _lastKind;
    _lastKind = null;
    _lastTimeStampMicros = -1;
    return kind ?? PointerDeviceKind.mouse;
  }

  /// Visible for diagnostics/testing.
  static int get lastTimeStampMicros => _lastTimeStampMicros;
}

/// Desktop [ScrollBehavior] that records pointer-scroll device kinds so
/// precision touchpad events pass through unchanged while mouse-wheel ticks
/// are smoothly interpolated by [SmoothScrollPosition].
class EchoChatScrollBehavior extends MaterialScrollBehavior {
  const EchoChatScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          SmoothScrollPointerTracker.record(event);
        }
      },
      child: super.buildOverscrollIndicator(context, child, details),
    );
  }
}

/// [ScrollController] backed by [SmoothScrollPosition].
///
/// Uses at most ONE lightweight [Ticker] per active scroll animation, stops
/// immediately when idle or when the user drags/uses the scrollbar, and animates
/// the [ScrollPosition] directly without rebuilding the list per frame.
class SmoothScrollController extends ScrollController {
  SmoothScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    this.modeOverride,
  });

  final SmoothScrollMode? modeOverride;

  SmoothScrollPosition? get smoothPosition {
    if (!hasClients) return null;
    final pos = position;
    return pos is SmoothScrollPosition ? pos : null;
  }

  bool get isSmoothScrolling => smoothPosition?.isSmoothScrolling ?? false;

  void stopSmoothScroll() => smoothPosition?.stopSmoothScroll();

  /// Smoothly accumulates [delta] into the current target offset (or jumps
  /// immediately when [SmoothScrollMode.off]).
  void smoothScrollBy(double delta, {bool isUser = true}) {
    final pos = smoothPosition;
    if (pos != null) {
      pos.smoothScrollBy(delta, isUser: isUser);
    } else if (hasClients) {
      final target = (offset + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      jumpTo(target);
    }
  }

  /// Smoothly animates directly to [target] (or jumps immediately when
  /// [SmoothScrollMode.off]).
  void smoothScrollTo(
    double target, {
    bool isUser = false,
    VoidCallback? onComplete,
  }) {
    final pos = smoothPosition;
    if (pos != null) {
      pos.smoothScrollTo(target, isUser: isUser, onComplete: onComplete);
    } else if (hasClients) {
      jumpTo(target.clamp(position.minScrollExtent, position.maxScrollExtent));
      onComplete?.call();
    } else {
      onComplete?.call();
    }
  }

  /// Shifts a `reverse: true` chat list by [shift] pixels silently via
  /// `correctPixels` and eases smoothly back to `0.0` without firing user
  /// scroll notifications.
  void prepareIncomingAutoScroll(double shift, {VoidCallback? onComplete}) {
    smoothPosition?.prepareIncomingAutoScroll(shift, onComplete: onComplete);
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return SmoothScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
      modeOverride: modeOverride,
    );
  }
}

/// [ScrollPosition] that interpolates discrete mouse-wheel ticks, keyboard
/// scroll steps, and programmatic scrolls via a single on-demand [Ticker].
class SmoothScrollPosition extends ScrollPositionWithSingleContext {
  SmoothScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    this.modeOverride,
  });

  final SmoothScrollMode? modeOverride;

  Ticker? _smoothTicker;
  double? _smoothTarget;
  double _smoothDecay = _smoothModeDecay;
  double _smoothSnapEpsilon = _smoothModeSnapEpsilon;
  bool _smoothIsUser = false;
  VoidCallback? _smoothOnComplete;
  Duration _lastTickElapsed = Duration.zero;

  // Momentum tracking for Very smooth rapid mouse-wheel spinning.
  int _lastWheelMs = 0;
  int _wheelStreak = 0;
  int _lastWheelSign = 0;

  static const double _smoothModeStepMultiplier = 1.0;
  static const double _smoothModeDecay = 16.0;
  static const double _smoothModeSnapEpsilon = 0.35;

  static const double _verySmoothStepMultiplier = 1.25;
  static const double _verySmoothDecay = 7.5;
  static const double _verySmoothSnapEpsilon = 0.25;
  static const int _momentumWindowMs = 140;
  static const int _maxMomentumStreak = 5;

  bool get isSmoothScrolling => _smoothTicker?.isActive ?? false;

  /// Current target offset when a smooth scroll animation is active, or `null`.
  double? get smoothTarget => _smoothTarget;

  SmoothScrollMode get effectiveMode {
    if (modeOverride != null) return modeOverride!;
    final ctx = context.notificationContext;
    if (ctx != null) {
      final scoped = SmoothScrollScope.maybeOf(ctx);
      if (scoped != null) return scoped;
    }
    return SmoothScrollSettings.mode;
  }

  void _ensureTicker() {
    _smoothTicker ??= context.vsync.createTicker(_onSmoothTick);
  }

  void stopSmoothScroll({bool invokeComplete = false}) {
    final cb = _smoothOnComplete;
    _smoothTarget = null;
    _smoothOnComplete = null;
    _smoothIsUser = false;
    _lastTickElapsed = Duration.zero;
    _wheelStreak = 0;
    if (_smoothTicker?.isActive ?? false) {
      _smoothTicker!.stop();
    }
    if (invokeComplete) {
      cb?.call();
    }
  }

  @override
  void pointerScroll(double delta) {
    final kind = SmoothScrollPointerTracker.consumeKind();
    final mode = effectiveMode;
    if (delta == 0.0 ||
        mode == SmoothScrollMode.off ||
        kind != PointerDeviceKind.mouse) {
      stopSmoothScroll();
      super.pointerScroll(delta);
      return;
    }

    final double stepMultiplier;
    final double decay;
    final double snapEpsilon;
    if (mode == SmoothScrollMode.verySmooth) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final sign = delta > 0 ? 1 : -1;
      if (_lastWheelSign == sign && (nowMs - _lastWheelMs) <= _momentumWindowMs) {
        if (_wheelStreak < _maxMomentumStreak) _wheelStreak++;
      } else {
        _wheelStreak = 0;
      }
      _lastWheelMs = nowMs;
      _lastWheelSign = sign;
      stepMultiplier = _verySmoothStepMultiplier * (1.0 + _wheelStreak * 0.06);
      decay = _verySmoothDecay;
      snapEpsilon = _verySmoothSnapEpsilon;
    } else {
      _wheelStreak = 0;
      stepMultiplier = _smoothModeStepMultiplier;
      decay = _smoothModeDecay;
      snapEpsilon = _smoothModeSnapEpsilon;
    }

    _accumulateSmoothDelta(
      delta * stepMultiplier,
      decay: decay,
      snapEpsilon: snapEpsilon,
      isUser: true,
    );
  }

  void smoothScrollBy(double delta, {bool isUser = true}) {
    if (delta == 0.0 || !hasPixels) return;
    final mode = effectiveMode;
    if (mode == SmoothScrollMode.off) {
      final target = (pixels + delta).clamp(minScrollExtent, maxScrollExtent);
      if (target != pixels) {
        if (isUser) {
          goIdle();
          updateUserScrollDirection(
            -delta > 0.0 ? ScrollDirection.forward : ScrollDirection.reverse,
          );
        }
        jumpTo(target);
        if (isUser) {
          updateUserScrollDirection(ScrollDirection.idle);
        }
      }
      return;
    }
    final isVery = mode == SmoothScrollMode.verySmooth;
    _accumulateSmoothDelta(
      delta,
      decay: isVery ? _verySmoothDecay : _smoothModeDecay,
      snapEpsilon: isVery ? _verySmoothSnapEpsilon : _smoothModeSnapEpsilon,
      isUser: isUser,
    );
  }

  void smoothScrollTo(
    double target, {
    bool isUser = false,
    VoidCallback? onComplete,
  }) {
    if (!hasPixels) {
      onComplete?.call();
      return;
    }
    final clamped = target.clamp(minScrollExtent, maxScrollExtent);
    final mode = effectiveMode;
    if (mode == SmoothScrollMode.off || (clamped - pixels).abs() < 0.4) {
      stopSmoothScroll();
      if (clamped != pixels) {
        jumpTo(clamped);
      }
      onComplete?.call();
      return;
    }
    final isVery = mode == SmoothScrollMode.verySmooth;
    _startSmoothToTarget(
      clamped,
      decay: isVery ? _verySmoothDecay : _smoothModeDecay,
      snapEpsilon: isVery ? _verySmoothSnapEpsilon : _smoothModeSnapEpsilon,
      isUser: isUser,
      onComplete: onComplete,
    );
  }

  /// Shifts a `reverse: true` chat list up by [shift] pixels via `correctPixels`
  /// and smoothly eases back to `0.0` on the shared single ticker.
  void prepareIncomingAutoScroll(double shift, {VoidCallback? onComplete}) {
    if (!hasPixels || shift <= 0.0 || maxScrollExtent <= minScrollExtent) {
      onComplete?.call();
      return;
    }
    final mode = effectiveMode;
    if (mode == SmoothScrollMode.off) {
      onComplete?.call();
      return;
    }
    final shifted = (pixels + shift).clamp(minScrollExtent, maxScrollExtent);
    if (shifted <= 0.4) {
      onComplete?.call();
      return;
    }
    // Shift silently before paint so existing messages hold their visual
    // position and glide upward to 0 without triggering scrolled-up pause.
    correctPixels(shifted);
    final isVery = mode == SmoothScrollMode.verySmooth;
    _startSmoothToTarget(
      0.0,
      decay: isVery ? 10.5 : 18.0,
      snapEpsilon: isVery ? _verySmoothSnapEpsilon : _smoothModeSnapEpsilon,
      isUser: false,
      onComplete: onComplete,
    );
  }

  void _accumulateSmoothDelta(
    double scaledDelta, {
    required double decay,
    required double snapEpsilon,
    required bool isUser,
  }) {
    if (!hasPixels || maxScrollExtent <= minScrollExtent) return;
    final double base;
    if (_smoothTarget != null &&
        ((scaledDelta > 0 && _smoothTarget! >= pixels) ||
            (scaledDelta < 0 && _smoothTarget! <= pixels))) {
      base = _smoothTarget!;
    } else {
      base = pixels;
      _wheelStreak = 0;
    }
    final nextTarget = (base + scaledDelta).clamp(
      minScrollExtent,
      maxScrollExtent,
    );
    if ((nextTarget - pixels).abs() < 0.05) {
      if (_smoothTarget == null) return;
    }
    _startSmoothToTarget(
      nextTarget,
      decay: decay,
      snapEpsilon: snapEpsilon,
      isUser: isUser,
    );
  }

  void _startSmoothToTarget(
    double target, {
    required double decay,
    required double snapEpsilon,
    required bool isUser,
    VoidCallback? onComplete,
  }) {
    final prevTarget = _smoothTarget;
    final delta = target - (prevTarget ?? pixels);
    if (activity is! _SmoothScrollActivity) {
      beginActivity(_SmoothScrollActivity(this));
    }
    if (isUser && delta != 0.0) {
      updateUserScrollDirection(
        -delta > 0.0 ? ScrollDirection.forward : ScrollDirection.reverse,
      );
    }
    _smoothTarget = target;
    _smoothDecay = decay;
    _smoothSnapEpsilon = snapEpsilon;
    _smoothIsUser = isUser;
    _smoothOnComplete = onComplete;

    _ensureTicker();
    if (!_smoothTicker!.isActive) {
      _lastTickElapsed = Duration.zero;
      _smoothTicker!.start();
    }
  }

  void _onSmoothTick(Duration elapsed) {
    final target = _smoothTarget;
    if (target == null || !hasPixels) {
      stopSmoothScroll(invokeComplete: true);
      if (activity is _SmoothScrollActivity) {
        goIdle();
      }
      return;
    }
    final clampedTarget = target.clamp(minScrollExtent, maxScrollExtent);
    final double dt;
    if (_lastTickElapsed == Duration.zero) {
      dt = elapsed == Duration.zero
          ? (1.0 / 60.0)
          : (elapsed.inMicroseconds / 1e6).clamp(0.001, 1.0);
    } else {
      dt = ((elapsed - _lastTickElapsed).inMicroseconds / 1e6).clamp(
        0.001,
        1.0,
      );
    }
    _lastTickElapsed = elapsed;

    final current = pixels;
    final diff = clampedTarget - current;
    if (diff.abs() <= _smoothSnapEpsilon) {
      final wasUser = _smoothIsUser;
      final cb = _smoothOnComplete;
      _smoothTarget = null;
      _smoothOnComplete = null;
      _smoothIsUser = false;
      _lastTickElapsed = Duration.zero;
      _wheelStreak = 0;
      _smoothTicker?.stop();
      setPixels(clampedTarget);
      if (wasUser) {
        updateUserScrollDirection(ScrollDirection.idle);
      }
      if (activity is _SmoothScrollActivity) {
        goIdle();
      }
      cb?.call();
      return;
    }
    final factor = 1.0 - math.exp(-_smoothDecay * dt);
    final next = (current + diff * factor).clamp(
      minScrollExtent,
      maxScrollExtent,
    );
    setPixels(next);
  }

  @override
  void beginActivity(ScrollActivity? newActivity) {
    if (newActivity != null && newActivity is! _SmoothScrollActivity) {
      stopSmoothScroll();
    }
    super.beginActivity(newActivity);
  }

  @override
  void jumpTo(double value) {
    stopSmoothScroll();
    super.jumpTo(value);
  }

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    stopSmoothScroll();
    return super.drag(details, dragCancelCallback);
  }

  @override
  void dispose() {
    _smoothTicker?.dispose();
    _smoothTicker = null;
    super.dispose();
  }
}

class _SmoothScrollActivity extends ScrollActivity {
  _SmoothScrollActivity(super.delegate);

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => 0.0;
}

/// Intent to jump/smooth-scroll the focused scrollable to its start (Home) or
/// end (End).
class ScrollToEdgeIntent extends Intent {
  const ScrollToEdgeIntent({required this.toStart});

  final bool toStart;
}

/// Overrides Flutter's default [ScrollAction] so PageUp/PageDown/Arrow keys
/// accumulate into [SmoothScrollPosition] when smooth scrolling is enabled.
class SmoothScrollAction extends ScrollAction {
  @override
  void invoke(ScrollIntent intent, [BuildContext? context]) {
    if (context == null) return;
    final state = _resolveScrollable(context);
    if (state == null) {
      super.invoke(intent, context);
      return;
    }
    final pos = state.position;
    if (pos is! SmoothScrollPosition ||
        pos.effectiveMode == SmoothScrollMode.off) {
      super.invoke(intent, context);
      return;
    }
    if (state.resolvedPhysics != null &&
        !state.resolvedPhysics!.shouldAcceptUserOffset(pos)) {
      return;
    }
    final increment = ScrollAction.getDirectionalIncrement(state, intent);
    if (increment == 0.0) return;
    pos.smoothScrollBy(increment);
  }
}

/// Handles `Home` / `End` keys on any focused scrollable.
class ScrollToEdgeAction extends ContextAction<ScrollToEdgeIntent> {
  @override
  bool isEnabled(ScrollToEdgeIntent intent, [BuildContext? context]) {
    if (context == null) return false;
    return _resolveScrollable(context) != null;
  }

  @override
  void invoke(ScrollToEdgeIntent intent, [BuildContext? context]) {
    if (context == null) return;
    final state = _resolveScrollable(context);
    if (state == null) return;
    final pos = state.position;
    if (!pos.hasPixels) return;
    if (state.resolvedPhysics != null &&
        !state.resolvedPhysics!.shouldAcceptUserOffset(pos)) {
      return;
    }
    final reversed = axisDirectionIsReversed(state.axisDirection);
    final target = (intent.toStart ^ reversed)
        ? pos.minScrollExtent
        : pos.maxScrollExtent;
    if (pos is SmoothScrollPosition &&
        pos.effectiveMode != SmoothScrollMode.off) {
      pos.smoothScrollTo(target, isUser: true);
    } else {
      pos.jumpTo(target);
    }
  }
}

ScrollableState? _resolveScrollable(BuildContext context) {
  final direct = Scrollable.maybeOf(context);
  if (direct != null) return direct;
  final primary = PrimaryScrollController.maybeOf(context);
  if (primary != null && primary.positions.length == 1) {
    final notificationContext = primary.position.context.notificationContext;
    if (notificationContext != null) {
      return Scrollable.maybeOf(notificationContext);
    }
  }
  return null;
}

/// Extra desktop keyboard shortcuts for Home/End scrolling (deepest text fields
/// still consume Home/End for caret movement first).
const Map<ShortcutActivator, Intent> echoChatScrollShortcuts =
    <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.home): ScrollToEdgeIntent(
        toStart: true,
      ),
      SingleActivator(LogicalKeyboardKey.end): ScrollToEdgeIntent(
        toStart: false,
      ),
    };

/// Convenience widget that owns and disposes a [SmoothScrollController] for
/// stateless scrollable lists/grids.
class SmoothScrollControllerBuilder extends StatefulWidget {
  const SmoothScrollControllerBuilder({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    SmoothScrollController controller,
  )
  builder;

  @override
  State<SmoothScrollControllerBuilder> createState() =>
      _SmoothScrollControllerBuilderState();
}

class _SmoothScrollControllerBuilderState
    extends State<SmoothScrollControllerBuilder> {
  final SmoothScrollController _controller = SmoothScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
