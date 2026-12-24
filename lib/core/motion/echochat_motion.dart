import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'smooth_scroll.dart';

export 'smooth_scroll.dart';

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

/// Lightweight wrapper that tracks pointer-scroll device kinds for a subtree
/// (used alongside [SmoothScrollController] so mouse-wheel ticks are smoothly
/// interpolated while precision touchpad events pass through unchanged).
class SmoothWheelScrollWrapper extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          SmoothScrollPointerTracker.record(event);
        }
      },
      child: child,
    );
  }
}
