import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../irc/twitch_irc_client.dart';
import '../models/chat_message.dart';
import '../state/echochat_providers.dart';

class ChannelTabBar extends StatefulWidget {
  const ChannelTabBar({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.twitchStatus,
    required this.loggedInUser,
    this.authReconnecting = false,
    required this.onSelectTab,
    required this.onCloseTab,
    required this.onAddChannel,
    required this.onOpenSettings,
    this.onOpenBenchmark,
    this.onReorderTabs,
    this.onOpenQuickSwitcher,
    this.hotkeys = const HotkeyBindings(),
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;
  final ConnectionStatus twitchStatus;
  final String? loggedInUser;
  final bool authReconnecting;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;
  final VoidCallback onAddChannel;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenBenchmark;
  final void Function(int oldIndex, int newIndex)? onReorderTabs;
  final VoidCallback? onOpenQuickSwitcher;
  final HotkeyBindings hotkeys;

  @override
  State<ChannelTabBar> createState() => _ChannelTabBarState();
}

class _ExitingTab {
  _ExitingTab({required this.tab, required this.insertIndex});

  final ChannelTabSession tab;
  final int insertIndex;
}

class _ChannelTabBarState extends State<ChannelTabBar> {
  final Set<String> _knownTabIds = <String>{};
  final Set<String> _enteringTabIds = <String>{};
  final List<_ExitingTab> _exitingTabs = <_ExitingTab>[];

  @override
  void initState() {
    super.initState();
    for (final t in widget.tabs) {
      _knownTabIds.add(t.id);
    }
  }

  @override
  void didUpdateWidget(ChannelTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = EchoChatMotion.readOf(context);
    final newIds = <String>{for (final t in widget.tabs) t.id};

    // Detect newly added tabs.
    for (final t in widget.tabs) {
      if (!_knownTabIds.contains(t.id)) {
        if (motion.enabled) {
          _enteringTabIds.add(t.id);
        }
        _exitingTabs.removeWhere((e) => e.tab.id == t.id);
      }
    }

    // Detect removed tabs and keep a brief exiting ghost to shrink + fade out.
    if (motion.enabled) {
      for (var i = 0; i < oldWidget.tabs.length; i++) {
        final oldTab = oldWidget.tabs[i];
        if (!newIds.contains(oldTab.id) &&
            !_exitingTabs.any((e) => e.tab.id == oldTab.id)) {
          _exitingTabs.add(_ExitingTab(tab: oldTab, insertIndex: i));
        }
      }
    } else {
      _exitingTabs.clear();
      _enteringTabIds.clear();
    }

    _knownTabIds
      ..clear()
      ..addAll(newIds);
  }

  void _finishExiting(String tabId) {
    if (!mounted) return;
    setState(() {
      _exitingTabs.removeWhere((e) => e.tab.id == tabId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ripple.tabBarSurface,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.32),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          // Brand title (text only)
          Padding(
            padding: const EdgeInsets.only(right: 10, left: 6),
            child: Text(
              'EchoChat',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: scheme.onSurface,
              ),
            ),
          ),
          // Draggable channel tabs + exiting ghosts + Add Channel button
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    onReorderItem: (oldIndex, newIndex) =>
                        widget.onReorderTabs?.call(oldIndex, newIndex),
                    proxyDecorator: (child, index, animation) {
                      if (motion.isOff) {
                        return Material(
                          color: Colors.transparent,
                          elevation: 4,
                          borderRadius: BorderRadius.circular(
                            EchoChatSizing.compactRadius,
                          ),
                          child: child,
                        );
                      }
                      final scale = Tween<double>(begin: 1.0, end: 1.03)
                          .animate(
                            CurvedAnimation(
                              parent: animation,
                              curve: motion.curve,
                            ),
                          );
                      return ScaleTransition(
                        scale: scale,
                        child: Material(
                          color: Colors.transparent,
                          elevation: 6,
                          borderRadius: BorderRadius.circular(
                            EchoChatSizing.compactRadius,
                          ),
                          child: child,
                        ),
                      );
                    },
                    itemCount: widget.tabs.length,
                    itemBuilder: (context, index) {
                      final tab = widget.tabs[index];
                      final active = index == widget.activeIndex;
                      final animateIn = _enteringTabIds.contains(tab.id);

                      return ReorderableDragStartListener(
                        key: ValueKey<String>('tab-${tab.id}'),
                        index: index,
                        child: _AnimatedTabItem(
                          animateIn: animateIn,
                          onEntered: () => _enteringTabIds.remove(tab.id),
                          child: _ChannelTabChip(
                            tab: tab,
                            active: active,
                            onSelect: () => widget.onSelectTab(index),
                            onClose: () => widget.onCloseTab(index),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // Briefly animate out recently closed tabs without blocking input.
                for (final exiting in _exitingTabs)
                  _ExitingTabChip(
                    key: ValueKey<String>('tab-exit-${exiting.tab.id}'),
                    tab: exiting.tab,
                    onFinished: () => _finishExiting(exiting.tab.id),
                  ),
                Center(
                  child: IconButton(
                    onPressed: widget.onAddChannel,
                    tooltip: EchoChatHotkeys.formatTooltip(
                      l10n.joinChannelTooltip,
                      widget.hotkeys.bindingFor(HotkeyAction.newChannel),
                    ),
                    icon: const Icon(FluentIcons.add_20_regular, size: 20),
                    style: EchoChatSizing.rowIconButtonStyle(
                      size: EchoChatSizing.compactHeight,
                      radius: EchoChatSizing.compactRadius,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Status & actions
          EchoChatAnimatedSwitcher(
            useFastDuration: true,
            scaleBegin: 0.85,
            child: widget.onOpenQuickSwitcher != null && widget.tabs.isNotEmpty
                ? Padding(
                    key: const ValueKey<bool>(true),
                    padding: const EdgeInsets.only(right: 4),
                    child: IconButton(
                      onPressed: widget.onOpenQuickSwitcher,
                      tooltip: EchoChatHotkeys.formatTooltip(
                        l10n.quickSwitcherTooltip,
                        widget.hotkeys.bindingFor(HotkeyAction.quickSwitcher),
                      ),
                      icon: const Icon(FluentIcons.search_20_regular, size: 20),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey<bool>(false)),
          ),
          _ConnectionChip(
            status: widget.twitchStatus,
            user: widget.loggedInUser,
            authReconnecting: widget.authReconnecting,
          ),
          const SizedBox(width: 4),
          if (!kReleaseMode && widget.onOpenBenchmark != null) ...<Widget>[
            IconButton(
              onPressed: widget.onOpenBenchmark,
              tooltip: l10n.benchmarkTooltip,
              icon: const Icon(FluentIcons.top_speed_20_regular, size: 20),
            ),
            const SizedBox(width: 2),
          ],
          IconButton(
            onPressed: widget.onOpenSettings,
            tooltip: EchoChatHotkeys.formatTooltip(
              l10n.settingsTooltip,
              widget.hotkeys.bindingFor(HotkeyAction.openSettings),
            ),
            icon: const Icon(FluentIcons.options_20_regular, size: 20),
          ),
        ],
      ),
    );
  }
}

/// Animates a newly added tab growing/sliding in + fading, then disposes its
/// [AnimationController] immediately on settle so idle tabs hold zero tickers.
class _AnimatedTabItem extends StatefulWidget {
  const _AnimatedTabItem({
    required this.animateIn,
    required this.onEntered,
    required this.child,
  });

  final bool animateIn;
  final VoidCallback onEntered;
  final Widget child;

  @override
  State<_AnimatedTabItem> createState() => _AnimatedTabItemState();
}

class _AnimatedTabItemState extends State<_AnimatedTabItem>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double>? _curved;
  bool _settled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_settled) return;
    final motion = EchoChatMotion.of(context);
    if (!widget.animateIn || motion.isOff) {
      _settled = true;
      widget.onEntered();
      return;
    }
    if (_ctrl == null) {
      final ctrl = AnimationController(vsync: this, duration: motion.normal);
      _curved = CurvedAnimation(parent: ctrl, curve: motion.curve);
      ctrl.addStatusListener(_onStatus);
      _ctrl = ctrl;
      // ignore: unawaited_futures
      ctrl.forward();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _disposeController();
      widget.onEntered();
      if (mounted) setState(() => _settled = true);
    }
  }

  void _disposeController() {
    final c = _ctrl;
    if (c != null) {
      c.removeStatusListener(_onStatus);
      c.dispose();
      _ctrl = null;
      _curved = null;
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (_settled || curved == null) return widget.child;
    final motion = EchoChatMotion.of(context);
    Widget inner = FadeTransition(opacity: curved, child: widget.child);
    if (motion.isFull) {
      inner = SizeTransition(
        axis: Axis.horizontal,
        alignment: Alignment.centerLeft,
        sizeFactor: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(-0.15, 0),
            end: Offset.zero,
          ).animate(curved),
          child: inner,
        ),
      );
    }
    return inner;
  }
}

/// Shrinks + fades out a recently removed tab, then invokes [onFinished].
class _ExitingTabChip extends StatefulWidget {
  const _ExitingTabChip({
    super.key,
    required this.tab,
    required this.onFinished,
  });

  final ChannelTabSession tab;
  final VoidCallback onFinished;

  @override
  State<_ExitingTabChip> createState() => _ExitingTabChipState();
}

class _ExitingTabChipState extends State<_ExitingTabChip>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double>? _curved;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl != null) return;
    final motion = EchoChatMotion.of(context);
    if (motion.isOff) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFinished());
      return;
    }
    final ctrl = AnimationController(
      vsync: this,
      duration: motion.fast,
      value: 1.0,
    );
    _curved = CurvedAnimation(parent: ctrl, curve: motion.reverseCurve);
    ctrl.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        widget.onFinished();
      }
    });
    _ctrl = ctrl;
    // ignore: unawaited_futures
    ctrl.reverse();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (curved == null) return const SizedBox.shrink();
    final motion = EchoChatMotion.of(context);
    final chip = IgnorePointer(
      child: _ChannelTabChip(
        tab: widget.tab,
        active: false,
        onSelect: () {},
        onClose: () {},
      ),
    );
    if (motion.isReduced) {
      return FadeTransition(opacity: curved, child: chip);
    }
    return SizeTransition(
      axis: Axis.horizontal,
      alignment: Alignment.centerLeft,
      sizeFactor: curved,
      child: FadeTransition(opacity: curved, child: chip),
    );
  }
}

class _ChannelTabChip extends StatelessWidget {
  const _ChannelTabChip({
    required this.tab,
    required this.active,
    required this.onSelect,
    required this.onClose,
  });

  final ChannelTabSession tab;
  final bool active;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final accent = tab.platform == ChatPlatform.kick
        ? ripple.kickAccent
        : ripple.twitchAccent;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Center(
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons == kMiddleMouseButton) {
              onClose();
            }
          },
          child: AnimatedContainer(
            duration: motion.fast,
            curve: motion.curve,
            height: EchoChatSizing.compactHeight,
            decoration: BoxDecoration(
              color: active
                  ? scheme.secondaryContainer.withValues(alpha: 0.9)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(EchoChatSizing.compactRadius),
              border: Border.all(
                color: active
                    ? scheme.primary.withValues(alpha: 0.35)
                    : Colors.transparent,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(EchoChatSizing.compactRadius),
              onTap: onSelect,
              child: Padding(
                padding: const EdgeInsets.only(left: 7, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _TabChannelAvatar(
                      avatarUrl: tab.streamInfo?.avatarUrl,
                      fallbackLetter: tab.channel[0].toUpperCase(),
                      accent: accent,
                      isLive: tab.streamInfo?.isLive ?? false,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tab.streamInfo?.displayName.isNotEmpty == true
                          ? tab.streamInfo!.displayName
                          : tab.channel,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: EchoChatTheme.uiLineHeight,
                        leadingDistribution: TextLeadingDistribution.even,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    EchoChatAnimatedSwitcher(
                      useFastDuration: true,
                      scaleBegin: 0.6,
                      child: (!active && tab.unreadMentions > 0)
                          ? Padding(
                              key: ValueKey<String>(
                                'mentions-${tab.unreadMentions}',
                              ),
                              padding: const EdgeInsets.only(left: 5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.error,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${tab.unreadMentions}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onError,
                                  ),
                                ),
                              ),
                            )
                          : (!active && tab.unreadMessages > 0)
                          ? Padding(
                              key: const ValueKey<String>('unread-dot'),
                              padding: const EdgeInsets.only(left: 5),
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey<String>('no-unread'),
                            ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          FluentIcons.dismiss_20_regular,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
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
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({
    required this.status,
    required this.user,
    this.authReconnecting = false,
  });

  final ConnectionStatus status;
  final String? user;
  final bool authReconnecting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final (Color dot, String label) = authReconnecting
        ? (
            Colors.orange,
            user != null
                ? '$user · ${l10n.statusReconnecting}'
                : l10n.statusReconnecting,
          )
        : switch (status) {
            ConnectionStatus.connected => (
              const Color(0xFF38D39F),
              user ?? l10n.statusAnonymous,
            ),
            ConnectionStatus.connecting => (
              Colors.amber,
              l10n.statusConnecting,
            ),
            ConnectionStatus.reconnecting => (
              Colors.orange,
              l10n.statusReconnecting,
            ),
            ConnectionStatus.disconnected => (
              scheme.outline,
              l10n.statusOffline,
            ),
          };
    return Container(
      height: EchoChatSizing.compactHeight,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(EchoChatSizing.compactRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedContainer(
            duration: motion.fast,
            curve: motion.curve,
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          EchoChatAnimatedText(
            label,
            slide: false,
            style: TextStyle(
              fontSize: 11.5,
              height: EchoChatTheme.uiLineHeight,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChannelAvatar extends StatelessWidget {
  const _TabChannelAvatar({
    required this.avatarUrl,
    required this.fallbackLetter,
    required this.accent,
    required this.isLive,
  });

  final String? avatarUrl;
  final String fallbackLetter;
  final Color accent;
  final bool isLive;

  static const Color _liveRed = Color(0xFFFF3B30);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final hasAvatar = avatarUrl != null && avatarUrl!.isNotEmpty;

    final fallback = Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        fallbackLetter,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );

    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedContainer(
            duration: motion.normal,
            curve: motion.curve,
            width: 23,
            height: 23,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isLive ? _liveRed : Colors.transparent,
                width: isLive ? 1.6 : 0.0,
              ),
              boxShadow: isLive
                  ? <BoxShadow>[
                      BoxShadow(
                        color: _liveRed.withValues(alpha: 0.32),
                        blurRadius: 5,
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: ClipOval(
              child: hasAvatar
                  ? Image.network(
                      avatarUrl!,
                      width: 18,
                      height: 18,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                      frameBuilder: (context, child, frame, wasSync) {
                        if (wasSync || motion.isOff) {
                          return frame == null ? fallback : child;
                        }
                        return AnimatedOpacity(
                          opacity: frame == null ? 0.0 : 1.0,
                          duration: motion.fast,
                          curve: motion.curve,
                          child: frame == null ? fallback : child,
                        );
                      },
                    )
                  : fallback,
            ),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: isLive ? 1.0 : 0.0,
                duration: motion.fast,
                curve: motion.curve,
                child: AnimatedScale(
                  scale: isLive ? 1.0 : 0.4,
                  duration: motion.fast,
                  curve: motion.curve,
                  child: Container(
                    key: const ValueKey<String>('tab-live-dot'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _liveRed,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: scheme.surface,
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
