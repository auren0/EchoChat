import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/app_storage.dart';
import 'smooth_scroll.dart';

export 'smooth_scroll.dart';

/// Resolved motion tokens for the current [BuildContext], combining the user's
/// [AnimationLevel] preference with the OS reduce-motion accessibility flag.
@immutable
class EchoChatMotionData {
  const EchoChatMotionData(this.level);

  final AnimationLevel level;

  bool get enabled => level != AnimationLevel.off;
  bool get isFull => level == AnimationLevel.full;
  bool get isReduced => level == AnimationLevel.reduced;
  bool get isOff => level == AnimationLevel.off;

  Duration get fast => switch (level) {
    AnimationLevel.full => EchoChatMotion.fast,
    AnimationLevel.reduced => EchoChatMotion.reducedFast,
    AnimationLevel.off => Duration.zero,
  };

  Duration get indicator => switch (level) {
    AnimationLevel.full => EchoChatMotion.indicator,
    AnimationLevel.reduced => EchoChatMotion.reducedIndicator,
    AnimationLevel.off => Duration.zero,
  };

  Duration get normal => switch (level) {
    AnimationLevel.full => EchoChatMotion.normal,
    AnimationLevel.reduced => EchoChatMotion.reducedNormal,
    AnimationLevel.off => Duration.zero,
  };

  Duration get emphasized => switch (level) {
    AnimationLevel.full => EchoChatMotion.emphasized,
    AnimationLevel.reduced => EchoChatMotion.reducedEmphasized,
    AnimationLevel.off => Duration.zero,
  };

  Curve get curve => switch (level) {
    AnimationLevel.full => EchoChatMotion.curve,
    AnimationLevel.reduced => Curves.easeOut,
    AnimationLevel.off => Curves.linear,
  };

  Curve get reverseCurve => switch (level) {
    AnimationLevel.full => EchoChatMotion.reverseCurve,
    AnimationLevel.reduced => Curves.easeIn,
    AnimationLevel.off => Curves.linear,
  };

  AnimationStyle get menuAnimationStyle => enabled
      ? AnimationStyle(
          duration: fast,
          reverseDuration: fast,
          curve: curve,
          reverseCurve: reverseCurve,
        )
      : AnimationStyle.noAnimation;

  AnimationStyle get snackBarAnimationStyle => enabled
      ? AnimationStyle(
          duration: normal,
          reverseDuration: fast,
          curve: curve,
          reverseCurve: reverseCurve,
        )
      : AnimationStyle.noAnimation;

  @override
  bool operator ==(Object other) =>
      other is EchoChatMotionData && other.level == level;

  @override
  int get hashCode => level.hashCode;
}

/// Provides the user-selected [AnimationLevel] to the widget tree.
class EchoChatMotionScope extends InheritedWidget {
  const EchoChatMotionScope({
    super.key,
    required this.level,
    required super.child,
  });

  final AnimationLevel level;

  @override
  bool updateShouldNotify(EchoChatMotionScope oldWidget) =>
      oldWidget.level != level;
}

/// Shared tasteful M3 transitions, motion tokens, and helper widgets for EchoChat.
abstract final class EchoChatMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration indicator = Duration(milliseconds: 175);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration emphasized = Duration(milliseconds: 260);

  static const Duration reducedFast = Duration(milliseconds: 120);
  static const Duration reducedIndicator = Duration(milliseconds: 150);
  static const Duration reducedNormal = Duration(milliseconds: 150);
  static const Duration reducedEmphasized = Duration(milliseconds: 180);

  static const Curve curve = Curves.easeOutCubic;
  static const Curve reverseCurve = Curves.easeInCubic;

  /// Resolves the effective [EchoChatMotionData] and subscribes to changes.
  static EchoChatMotionData of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<EchoChatMotionScope>();
    final configured = scope?.level ?? AnimationLevel.full;
    final osDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return EchoChatMotionData(_resolve(configured, osDisable));
  }

  /// Resolves the effective [EchoChatMotionData] without registering a dependency.
  static EchoChatMotionData readOf(BuildContext context) {
    final scope = context
        .getInheritedWidgetOfExactType<EchoChatMotionScope>();
    final configured = scope?.level ?? AnimationLevel.full;
    final osDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return EchoChatMotionData(_resolve(configured, osDisable));
  }

  static AnimationLevel _resolve(AnimationLevel configured, bool osDisable) {
    if (configured == AnimationLevel.off) return AnimationLevel.off;
    if (osDisable) return AnimationLevel.reduced;
    return configured;
  }

  /// Presents a dialog with a smooth Material 3 fade + subtle scale transition
  /// respecting [AnimationLevel] and OS reduce-motion.
  static Future<T?> showAnimatedDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    final motion = readOf(context);
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: 0.54),
      transitionDuration: motion.normal,
      pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        if (motion.isOff) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: motion.curve,
          reverseCurve: motion.reverseCurve,
        );
        if (motion.isReduced) {
          return FadeTransition(opacity: curved, child: child);
        }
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

  /// Shows a popup menu with consistent rounded shape and motion-aware animation.
  static Future<T?> showAnimatedMenu<T>({
    required BuildContext context,
    required RelativeRect position,
    required List<PopupMenuEntry<T>> items,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final motion = readOf(context);
    return showMenu<T>(
      context: context,
      position: position,
      color: scheme.surfaceContainerHigh,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
      ),
      popUpAnimationStyle: motion.menuAnimationStyle,
      items: items,
    );
  }

  /// Shows a floating, rounded, animated SnackBar toast via [ScaffoldMessenger].
  ///
  /// When [replace] is `false`, queued messages wait smoothly instead of jumping.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showToast(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    bool isError = false,
    Duration? duration,
    bool replace = false,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return null;
    final motion = readOf(context);
    final scheme = Theme.of(context).colorScheme;

    if (replace) {
      messenger.hideCurrentSnackBar();
    }

    final bg = isError ? scheme.errorContainer : scheme.inverseSurface;
    final fg = isError ? scheme.onErrorContainer : scheme.onInverseSurface;

    return messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        backgroundColor: bg,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isError
                ? scheme.error.withValues(alpha: 0.38)
                : scheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
        duration: duration ?? Duration(seconds: actionLabel != null ? 4 : 2),
        content: Row(
          children: <Widget>[
            Icon(
              isError
                  ? FluentIcons.warning_20_regular
                  : FluentIcons.info_20_regular,
              size: 18,
              color: fg,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
        action: actionLabel != null && onAction != null
            ? SnackBarAction(
                label: actionLabel,
                textColor: isError ? scheme.error : scheme.inversePrimary,
                onPressed: onAction,
              )
            : null,
      ),
      snackBarAnimationStyle: motion.snackBarAnimationStyle,
    );
  }

  /// Layout builder for [AnimatedSwitcher] / [EchoChatAnimatedSwitcher] inside
  /// fixed-size containers (e.g. `Expanded`) so incoming and outgoing states
  /// fill the same bounds without shifting position.
  static Widget expandStackLayoutBuilder(
    Widget? currentChild,
    List<Widget> previousChildren,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[...previousChildren, ?currentChild],
    );
  }

  /// Creates a page route with a crisp fade + subtle upward slide transition.
  static Route<T> pageRoute<T>(WidgetBuilder builder) {
    return PageRouteBuilder<T>(
      transitionDuration: normal,
      reverseTransitionDuration: fast,
      pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
      transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
        final motion = of(ctx);
        if (motion.isOff) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: motion.curve,
          reverseCurve: motion.reverseCurve,
        );
        if (motion.isReduced) {
          return FadeTransition(opacity: curved, child: child);
        }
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

/// Motion-aware [AnimatedSwitcher] that allocates zero animation controllers
/// when [AnimationLevel.off] is active.
class EchoChatAnimatedSwitcher extends StatelessWidget {
  const EchoChatAnimatedSwitcher({
    super.key,
    required this.child,
    this.useFastDuration = false,
    this.slideOffset,
    this.scaleBegin,
    this.alignment = Alignment.center,
    this.layoutBuilder,
  });

  final Widget child;
  final bool useFastDuration;
  final Offset? slideOffset;
  final double? scaleBegin;
  final AlignmentGeometry alignment;
  final AnimatedSwitcherLayoutBuilder? layoutBuilder;

  @override
  Widget build(BuildContext context) {
    final motion = EchoChatMotion.of(context);
    if (motion.isOff) return child;

    final duration = useFastDuration ? motion.fast : motion.normal;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: motion.fast,
      switchInCurve: motion.curve,
      switchOutCurve: motion.reverseCurve,
      layoutBuilder:
          layoutBuilder ??
          (currentChild, previousChildren) => Stack(
            alignment: alignment,
            children: <Widget>[...previousChildren, ?currentChild],
          ),
      transitionBuilder: (child, animation) {
        Widget current = FadeTransition(opacity: animation, child: child);
        if (motion.isFull && scaleBegin != null) {
          current = ScaleTransition(
            alignment: alignment is Alignment ? alignment as Alignment : Alignment.center,
            scale: Tween<double>(begin: scaleBegin!, end: 1.0).animate(animation),
            child: current,
          );
        }
        if (motion.isFull && slideOffset != null) {
          current = SlideTransition(
            position: Tween<Offset>(
              begin: slideOffset!,
              end: Offset.zero,
            ).animate(animation),
            child: current,
          );
        }
        return current;
      },
      child: child,
    );
  }
}

/// Motion-aware [AnimatedSize] that allocates zero tickers when animations are Off.
class EchoChatAnimatedSize extends StatelessWidget {
  const EchoChatAnimatedSize({
    super.key,
    required this.child,
    this.useFastDuration = false,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
  });

  final Widget child;
  final bool useFastDuration;
  final AlignmentGeometry alignment;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final motion = EchoChatMotion.of(context);
    if (motion.isOff) return child;
    return AnimatedSize(
      duration: useFastDuration ? motion.fast : motion.normal,
      reverseDuration: motion.fast,
      curve: motion.curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}

/// Smoothly reveals or collapses a widget (size + fade + optional slide in Full,
/// fade in Reduced, instant with zero controllers in Off).
class EchoChatAnimatedReveal extends StatelessWidget {
  const EchoChatAnimatedReveal({
    super.key,
    required this.visible,
    required this.child,
    this.useFastDuration = false,
    this.alignment = Alignment.topCenter,
    this.slideOffset = const Offset(0, -0.08),
  });

  final bool visible;
  final Widget child;
  final bool useFastDuration;
  final AlignmentGeometry alignment;
  final Offset? slideOffset;

  @override
  Widget build(BuildContext context) {
    final motion = EchoChatMotion.of(context);
    if (motion.isOff) {
      return visible ? child : const SizedBox.shrink();
    }
    return EchoChatAnimatedSize(
      useFastDuration: useFastDuration,
      alignment: alignment,
      child: EchoChatAnimatedSwitcher(
        useFastDuration: useFastDuration,
        alignment: alignment,
        slideOffset: slideOffset,
        child: visible
            ? KeyedSubtree(
                key: const ValueKey<bool>(true),
                child: child,
              )
            : const SizedBox.shrink(key: ValueKey<bool>(false)),
      ),
    );
  }
}

/// Animates a widget's entrance once and disposes its [AnimationController]
/// immediately upon completion so settled items hold zero controllers.
class EchoChatAnimatedEntrance extends StatefulWidget {
  const EchoChatAnimatedEntrance({
    super.key,
    required this.child,
    this.slideOffset = const Offset(0, 0.06),
    this.scaleBegin,
    this.useFastDuration = true,
  });

  final Widget child;
  final Offset? slideOffset;
  final double? scaleBegin;
  final bool useFastDuration;

  @override
  State<EchoChatAnimatedEntrance> createState() =>
      _EchoChatAnimatedEntranceState();
}

class _EchoChatAnimatedEntranceState extends State<EchoChatAnimatedEntrance>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double> _curved = kAlwaysCompleteAnimation;
  bool _started = false;
  bool _animatedMode = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final motion = EchoChatMotion.of(context);
    if (motion.isOff) {
      _animatedMode = false;
      return;
    }
    _animatedMode = true;
    final ctrl = AnimationController(
      vsync: this,
      duration: widget.useFastDuration ? motion.fast : motion.normal,
    );
    _curved = CurvedAnimation(parent: ctrl, curve: motion.curve);
    ctrl.addStatusListener(_onStatus);
    _ctrl = ctrl;
    // ignore: unawaited_futures
    ctrl.forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _disposeController();
      if (mounted) {
        setState(() => _curved = kAlwaysCompleteAnimation);
      }
    }
  }

  void _disposeController() {
    final c = _ctrl;
    if (c != null) {
      c.removeStatusListener(_onStatus);
      c.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_animatedMode) return widget.child;
    final motion = EchoChatMotion.of(context);
    Widget current = FadeTransition(opacity: _curved, child: widget.child);
    if (motion.isFull && widget.scaleBegin != null) {
      current = ScaleTransition(
        scale: Tween<double>(begin: widget.scaleBegin!, end: 1.0).animate(_curved),
        child: current,
      );
    }
    if (motion.isFull && widget.slideOffset != null) {
      current = SlideTransition(
        position: Tween<Offset>(
          begin: widget.slideOffset!,
          end: Offset.zero,
        ).animate(_curved),
        child: current,
      );
    }
    return current;
  }
}

/// Rotates an icon smoothly while [spinning] is true, and disposes its
/// [AnimationController] immediately when idle or when animations are Off.
class EchoChatSpinningIcon extends StatefulWidget {
  const EchoChatSpinningIcon({
    super.key,
    required this.icon,
    required this.spinning,
    this.size = 18,
    this.color,
  });

  final IconData icon;
  final bool spinning;
  final double size;
  final Color? color;

  @override
  State<EchoChatSpinningIcon> createState() => _EchoChatSpinningIconState();
}

class _EchoChatSpinningIconState extends State<EchoChatSpinningIcon>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;

  void _sync() {
    final motion = EchoChatMotion.of(context);
    final shouldRun = widget.spinning && motion.enabled;
    if (shouldRun) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: motion.isFull
            ? const Duration(milliseconds: 700)
            : const Duration(milliseconds: 1100),
      )..repeat();
    } else {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(EchoChatSpinningIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spinning != widget.spinning) {
      _sync();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final iconWidget = Icon(widget.icon, size: widget.size, color: widget.color);
    final ctrl = _ctrl;
    if (ctrl == null) return iconWidget;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: ctrl,
        child: iconWidget,
        builder: (context, child) => Transform.rotate(
          angle: ctrl.value * 2 * math.pi,
          child: child,
        ),
      ),
    );
  }
}

/// Lightweight loading skeleton box that shimmers smoothly in Full mode and
/// renders a clean static surface in Reduced/Off modes (zero controllers).
class EchoChatShimmerBox extends StatefulWidget {
  const EchoChatShimmerBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  final double width;
  final double height;
  final double borderRadius;

  @override
  State<EchoChatShimmerBox> createState() => _EchoChatShimmerBoxState();
}

class _EchoChatShimmerBoxState extends State<EchoChatShimmerBox>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;

  void _sync() {
    final motion = EchoChatMotion.of(context);
    if (motion.isFull) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat(reverse: true);
    } else {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ctrl = _ctrl;
    if (ctrl == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      );
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, _) {
          final alpha = 0.35 + (ctrl.value * 0.35);
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: alpha),
              borderRadius: BorderRadius.circular(widget.borderRadius),
            ),
          );
        },
      ),
    );
  }
}

/// Smoothly animates text/number changes (viewer counts, uptime, timestamps,
/// counters) using [EchoChatAnimatedSwitcher].
class EchoChatAnimatedText extends StatelessWidget {
  const EchoChatAnimatedText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.alignment = Alignment.centerLeft,
    this.slide = true,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final AlignmentGeometry alignment;
  final bool slide;

  @override
  Widget build(BuildContext context) {
    return EchoChatAnimatedSwitcher(
      useFastDuration: true,
      alignment: alignment,
      slideOffset: slide ? const Offset(0, 0.22) : null,
      child: Text(
        text,
        key: ValueKey<String>(text),
        maxLines: maxLines,
        overflow: overflow,
        style: style,
      ),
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
