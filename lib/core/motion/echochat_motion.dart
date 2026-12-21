import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Shared tasteful M3 transitions and desktop smooth-scroll physics for EchoChat.
abstract final class EchoChatMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Curve curve = Curves.easeOutCubic;

  /// Presents a dialog with a smooth Material 3 fade + subtle scale transition.
  static Future<T?> showAnimatedDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: 0.54),
      transitionDuration: normal,
      pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// Creates a page route with a crisp fade + subtle upward slide transition.
  static Route<T> pageRoute<T>(WidgetBuilder builder) {
    return PageRouteBuilder<T>(
      transitionDuration: normal,
      reverseTransitionDuration: fast,
      pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
      transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.025),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// Smooth interpolated mouse-wheel wrapper for desktop (Windows/Linux) scrollables.
///
/// Discrete mouse-wheel ticks (`PointerScrollEvent` from mouse) are accumulated
/// into a target scroll offset and eased via an exponentially-damped frame
/// ticker (`1 - exp(-18 * dt)`). Zero idle cost — ticker runs only while
/// easing and stops immediately on user drag or when within 0.4px of target.
class SmoothWheelScrollWrapper extends StatefulWidget {
  const SmoothWheelScrollWrapper({
    super.key,
    required this.controller,
    required this.child,
    this.reverse = false,
    this.wheelMultiplier = 1.15,
  });

  final ScrollController controller;
  final Widget child;
  final bool reverse;
  final double wheelMultiplier;

  @override
  State<SmoothWheelScrollWrapper> createState() =>
      _SmoothWheelScrollWrapperState();
}

class _SmoothWheelScrollWrapperState extends State<SmoothWheelScrollWrapper>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double? _targetOffset;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _stopEasing() {
    _targetOffset = null;
    if (_ticker.isActive) _ticker.stop();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.kind != PointerDeviceKind.mouse) return;
    if (!widget.controller.hasClients) return;

    final pos = widget.controller.position;
    if (pos.maxScrollExtent <= pos.minScrollExtent) return;

    // Register with PointerSignalResolver so the inner Scrollable does not also
    // jump-scroll the exact same mouse-wheel event.
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      if (!mounted || !widget.controller.hasClients) return;
      final scroll = e as PointerScrollEvent;
      final current = _targetOffset ?? pos.pixels;
      final signedDelta =
          (widget.reverse ? -scroll.scrollDelta.dy : scroll.scrollDelta.dy) *
          widget.wheelMultiplier;
      final next = (current + signedDelta).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      _targetOffset = next;
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    });
  }

  void _onTick(Duration elapsed) {
    final target = _targetOffset;
    if (target == null || !widget.controller.hasClients) {
      _stopEasing();
      return;
    }
    final pos = widget.controller.position;
    final clampedTarget = target.clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    final dt = _lastTick == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final current = pos.pixels;
    final diff = clampedTarget - current;
    if (diff.abs() < 0.45) {
      pos.jumpTo(clampedTarget);
      _stopEasing();
      return;
    }
    final factor = 1.0 - math.exp(-18.0 * dt);
    pos.jumpTo(current + diff * factor);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      onPointerDown: (_) => _stopEasing(),
      child: widget.child,
    );
  }
}
