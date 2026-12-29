import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../irc/twitch_irc_client.dart';
import '../models/chat_message.dart';
import '../state/echochat_providers.dart';
import 'echochat_text_field.dart';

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
  _ExitingTab({
    required this.tab,
    required this.insertIndex,
    required this.leftOffset,
  });

  final ChannelTabSession tab;
  final int insertIndex;
  final double? leftOffset;
}

class _AllTabsSnapshot {
  const _AllTabsSnapshot({required this.tabs, required this.activeIndex});

  final List<ChannelTabSession> tabs;
  final int activeIndex;
}

class _ChannelTabBarState extends State<ChannelTabBar> {
  static const double _edgeFadeWidth = 22.0;
  static const double _revealMargin = 24.0;
  static const int _allTabsSearchThreshold = 6;

  final SmoothScrollController _scrollController = SmoothScrollController(
    debugLabel: 'channel_tab_bar',
  );
  final GlobalKey _stripKey = GlobalKey();
  final GlobalKey _allTabsBtnKey = GlobalKey();
  final Map<String, GlobalKey> _tabKeys = <String, GlobalKey>{};
  final Set<String> _knownTabIds = <String>{};
  final Set<String> _enteringTabIds = <String>{};
  final List<_ExitingTab> _exitingTabs = <_ExitingTab>[];

  late final ValueNotifier<_AllTabsSnapshot> _allTabsNotifier;

  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _scrollHintsScheduled = false;

  @override
  void initState() {
    super.initState();
    _allTabsNotifier = ValueNotifier<_AllTabsSnapshot>(
      _AllTabsSnapshot(tabs: widget.tabs, activeIndex: widget.activeIndex),
    );
    for (final t in widget.tabs) {
      _knownTabIds.add(t.id);
      _tabKeys[t.id] = GlobalKey();
    }
    _scrollController.addListener(_updateScrollHints);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateScrollHints();
      if (widget.activeIndex > 0 && widget.activeIndex < widget.tabs.length) {
        _scrollTabIntoView(
          widget.tabs[widget.activeIndex].id,
          widget.activeIndex,
        );
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateScrollHints);
    _scrollController.dispose();
    _allTabsNotifier.dispose();
    super.dispose();
  }

  double? _localLeftOffsetForTab(String tabId) {
    final stripObj = _stripKey.currentContext?.findRenderObject();
    final tabObj = _tabKeys[tabId]?.currentContext?.findRenderObject();
    if (stripObj is! RenderBox || tabObj is! RenderBox) return null;
    if (!stripObj.attached || !tabObj.attached) return null;
    final global = tabObj.localToGlobal(Offset.zero);
    return stripObj.globalToLocal(global).dx;
  }

  @override
  void didUpdateWidget(ChannelTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = EchoChatMotion.readOf(context);
    final newIds = <String>{for (final t in widget.tabs) t.id};

    // Detect newly added tabs.
    String? addedTabId;
    int? addedTabIndex;
    for (var i = 0; i < widget.tabs.length; i++) {
      final t = widget.tabs[i];
      _tabKeys.putIfAbsent(t.id, GlobalKey.new);
      if (!_knownTabIds.contains(t.id)) {
        addedTabId = t.id;
        addedTabIndex = i;
        if (motion.enabled) {
          _enteringTabIds.add(t.id);
        }
        _exitingTabs.removeWhere((e) => e.tab.id == t.id);
      }
    }

    // Detect removed tabs and keep a brief exiting ghost to shrink + fade out
    // in place without shifting the scroll position.
    if (motion.enabled) {
      for (var i = 0; i < oldWidget.tabs.length; i++) {
        final oldTab = oldWidget.tabs[i];
        if (!newIds.contains(oldTab.id) &&
            !_exitingTabs.any((e) => e.tab.id == oldTab.id)) {
          _exitingTabs.add(
            _ExitingTab(
              tab: oldTab,
              insertIndex: i,
              leftOffset: _localLeftOffsetForTab(oldTab.id),
            ),
          );
        }
      }
    } else {
      _exitingTabs.clear();
      _enteringTabIds.clear();
    }

    _tabKeys.removeWhere((id, _) => !newIds.contains(id));
    _knownTabIds
      ..clear()
      ..addAll(newIds);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _allTabsNotifier.value = _AllTabsSnapshot(
        tabs: widget.tabs,
        activeIndex: widget.activeIndex,
      );
    });

    final oldActiveId =
        oldWidget.activeIndex >= 0 &&
            oldWidget.activeIndex < oldWidget.tabs.length
        ? oldWidget.tabs[oldWidget.activeIndex].id
        : null;
    final newActiveId =
        widget.activeIndex >= 0 && widget.activeIndex < widget.tabs.length
        ? widget.tabs[widget.activeIndex].id
        : null;
    final tabRemoved = widget.tabs.length < oldWidget.tabs.length;

    if (addedTabId != null && addedTabIndex != null) {
      _scheduleScrollTabIntoView(addedTabId, addedTabIndex);
    } else if (newActiveId != null &&
        (newActiveId != oldActiveId ||
            (!tabRemoved && widget.activeIndex != oldWidget.activeIndex))) {
      _scheduleScrollTabIntoView(newActiveId, widget.activeIndex);
    }

    _scheduleScrollHintsUpdate();
  }

  void _finishExiting(String tabId) {
    if (!mounted) return;
    setState(() {
      _exitingTabs.removeWhere((e) => e.tab.id == tabId);
    });
  }

  void _scheduleScrollHintsUpdate() {
    if (_scrollHintsScheduled) return;
    _scrollHintsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollHintsScheduled = false;
      if (mounted) _updateScrollHints();
    });
  }

  void _updateScrollHints() {
    if (!mounted || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final canLeft = pos.hasPixels && pos.pixels > pos.minScrollExtent + 0.5;
    final canRight = pos.hasPixels && pos.pixels < pos.maxScrollExtent - 0.5;
    if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = canLeft;
        _canScrollRight = canRight;
      });
    }
  }

  void _scheduleScrollTabIntoView(String tabId, int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateScrollHints();
      _scrollTabIntoView(tabId, index);
    });
  }

  void _scrollTabIntoView(String tabId, int index, {int retries = 2}) {
    if (!mounted || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasPixels || pos.maxScrollExtent <= pos.minScrollExtent) return;

    final renderObj = _tabKeys[tabId]?.currentContext?.findRenderObject();
    if (renderObj != null && renderObj.attached) {
      final viewport = RenderAbstractViewport.maybeOf(renderObj);
      if (viewport != null) {
        final revealLeading = viewport.getOffsetToReveal(renderObj, 0.0).offset;
        final revealTrailing = viewport
            .getOffsetToReveal(renderObj, 1.0)
            .offset;
        final current = pos.pixels;
        double? target;
        if (current > revealLeading - _revealMargin) {
          target = (revealLeading - _revealMargin).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          );
        } else if (current < revealTrailing + _revealMargin) {
          target = (revealTrailing + _revealMargin).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          );
        }
        if (target != null && (target - current).abs() > 0.5) {
          final motion = EchoChatMotion.readOf(context);
          if (motion.isOff) {
            _scrollController.jumpTo(target);
          } else {
            _scrollController.smoothScrollTo(target);
          }
        }
        return;
      }
    }

    // Tab is currently outside the built viewport/cacheExtent; scroll to an
    // estimated offset first, then refine once laid out.
    if (retries <= 0 || widget.tabs.length <= 1) return;
    final clampedIndex = index.clamp(0, widget.tabs.length - 1);
    final fraction = clampedIndex / (widget.tabs.length - 1);
    final estimated = (fraction * pos.maxScrollExtent).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    final motion = EchoChatMotion.readOf(context);
    if (motion.isOff) {
      _scrollController.jumpTo(estimated);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollTabIntoView(tabId, clampedIndex, retries: retries - 1);
      });
    } else {
      _scrollController.smoothScrollTo(
        estimated,
        onComplete: () {
          if (!mounted) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scrollTabIntoView(tabId, clampedIndex, retries: retries - 1);
          });
        },
      );
    }
  }

  void _scrollByStep(int direction) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final step = (pos.viewportDimension * 0.65).clamp(160.0, 320.0);
    final motion = EchoChatMotion.readOf(context);
    final delta = step * direction;
    if (motion.isOff) {
      _scrollController.jumpTo(
        (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
    } else {
      _scrollController.smoothScrollBy(delta);
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // Horizontal wheel / Shift+wheel is handled natively by the horizontal
    // Scrollable (which also uses SmoothScrollPosition).
    if (event.scrollDelta.dx != 0.0 || event.scrollDelta.dy == 0.0) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= pos.minScrollExtent) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scrollEvent = e as PointerScrollEvent;
      if (!mounted || !_scrollController.hasClients) return;
      final smoothPos = _scrollController.smoothPosition;
      if (smoothPos != null) {
        SmoothScrollPointerTracker.record(scrollEvent);
        smoothPos.pointerScroll(scrollEvent.scrollDelta.dy);
      } else {
        _scrollController.smoothScrollBy(scrollEvent.scrollDelta.dy);
      }
    });
  }

  Future<void> _openAllTabsMenu() async {
    if (widget.tabs.isEmpty) return;
    final renderBox =
        _allTabsBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.attached) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final anchorRect = offset & renderBox.size;

    _allTabsNotifier.value = _AllTabsSnapshot(
      tabs: widget.tabs,
      activeIndex: widget.activeIndex,
    );
    await Navigator.of(context).push<void>(
      _AllTabsPopupRoute(
        anchorRect: anchorRect,
        snapshotNotifier: _allTabsNotifier,
        searchThreshold: _allTabsSearchThreshold,
        onSelectTab: (index) {
          if (index >= 0 && index < widget.tabs.length) {
            final tabId = widget.tabs[index].id;
            widget.onSelectTab(index);
            _scheduleScrollTabIntoView(tabId, index);
          }
        },
        onCloseTab: widget.onCloseTab,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final compactBtnStyle = EchoChatSizing.rowIconButtonStyle(
      size: EchoChatSizing.compactHeight,
      radius: EchoChatSizing.compactRadius,
    );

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
          // Left scroll arrow (only visible when hidden tabs exist to the left)
          EchoChatAnimatedSwitcher(
            useFastDuration: true,
            scaleBegin: 0.85,
            child: _canScrollLeft
                ? Padding(
                    key: const ValueKey<String>('tab-scroll-left-wrap'),
                    padding: const EdgeInsets.only(right: 2),
                    child: IconButton(
                      key: const ValueKey<String>('tab-scroll-left'),
                      onPressed: () => _scrollByStep(-1),
                      tooltip: 'Scroll tabs left',
                      icon: const Icon(
                        FluentIcons.chevron_left_20_regular,
                        size: 18,
                      ),
                      style: compactBtnStyle,
                    ),
                  )
                : const SizedBox.shrink(
                    key: ValueKey<String>('tab-scroll-left-empty'),
                  ),
          ),
          // Horizontally scrollable, draggable channel tabs with edge fades
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerSignal: _handlePointerSignal,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _scheduleScrollHintsUpdate();
                  return false;
                },
                child: Stack(
                  key: _stripKey,
                  children: <Widget>[
                    ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        scrollbars: false,
                        dragDevices: const <PointerDeviceKind>{
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                          PointerDeviceKind.stylus,
                          PointerDeviceKind.invertedStylus,
                          PointerDeviceKind.unknown,
                        },
                      ),
                      child: ReorderableListView.builder(
                        scrollController: _scrollController,
                        scrollDirection: Axis.horizontal,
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
                          final tabKey = _tabKeys.putIfAbsent(
                            tab.id,
                            GlobalKey.new,
                          );

                          return ReorderableDragStartListener(
                            key: ValueKey<String>('tab-${tab.id}'),
                            index: index,
                            enabled: widget.onReorderTabs != null,
                            child: KeyedSubtree(
                              key: tabKey,
                              child: _AnimatedTabItem(
                                animateIn: animateIn,
                                onEntered: () => _enteringTabIds.remove(tab.id),
                                child: _ChannelTabChip(
                                  tab: tab,
                                  active: active,
                                  shortcutIndex: index < 9 ? index + 1 : null,
                                  onSelect: () => widget.onSelectTab(index),
                                  onClose: () => widget.onCloseTab(index),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // Briefly animate out recently closed tabs in place without
                    // disturbing scroll offset or blocking pointer input.
                    for (final exiting in _exitingTabs)
                      Positioned(
                        key: ValueKey<String>('tab-exit-${exiting.tab.id}'),
                        left: exiting.leftOffset ?? 0.0,
                        top: 0,
                        bottom: 0,
                        child: _ExitingTabChip(
                          tab: exiting.tab,
                          onFinished: () => _finishExiting(exiting.tab.id),
                        ),
                      ),
                    // Left edge fade gradient
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _edgeFadeWidth,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _canScrollLeft ? 1.0 : 0.0,
                          duration: motion.fast,
                          curve: motion.curve,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  ripple.tabBarSurface,
                                  ripple.tabBarSurface.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Right edge fade gradient
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: _edgeFadeWidth,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _canScrollRight ? 1.0 : 0.0,
                          duration: motion.fast,
                          curve: motion.curve,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  ripple.tabBarSurface.withValues(alpha: 0.0),
                                  ripple.tabBarSurface,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Right scroll arrow (only visible when hidden tabs exist to the right)
          EchoChatAnimatedSwitcher(
            useFastDuration: true,
            scaleBegin: 0.85,
            child: _canScrollRight
                ? Padding(
                    key: const ValueKey<String>('tab-scroll-right-wrap'),
                    padding: const EdgeInsets.only(left: 2),
                    child: IconButton(
                      key: const ValueKey<String>('tab-scroll-right'),
                      onPressed: () => _scrollByStep(1),
                      tooltip: 'Scroll tabs right',
                      icon: const Icon(
                        FluentIcons.chevron_right_20_regular,
                        size: 18,
                      ),
                      style: compactBtnStyle,
                    ),
                  )
                : const SizedBox.shrink(
                    key: ValueKey<String>('tab-scroll-right-empty'),
                  ),
          ),
          // Pinned All Tabs button + Add Channel button (always visible)
          const SizedBox(width: 2),
          IconButton(
            key: _allTabsBtnKey,
            onPressed: widget.tabs.isEmpty ? null : _openAllTabsMenu,
            tooltip: 'All tabs (${widget.tabs.length})',
            icon: const Icon(FluentIcons.chevron_down_20_regular, size: 18),
            style: compactBtnStyle,
          ),
          const SizedBox(width: 2),
          IconButton(
            key: const ValueKey<String>('tab-add-channel'),
            onPressed: widget.onAddChannel,
            tooltip: EchoChatHotkeys.formatTooltip(
              l10n.joinChannelTooltip,
              widget.hotkeys.bindingFor(HotkeyAction.newChannel),
            ),
            icon: const Icon(FluentIcons.add_20_regular, size: 20),
            style: compactBtnStyle,
          ),
          const SizedBox(width: 4),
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
    this.shortcutIndex,
    required this.onSelect,
    required this.onClose,
  });

  static const double minTabWidth = 96.0;
  static const double maxTabWidth = 184.0;

  final ChannelTabSession tab;
  final bool active;
  final int? shortcutIndex;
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
    final displayName = tab.streamInfo?.displayName.isNotEmpty == true
        ? tab.streamInfo!.displayName
        : tab.channel;
    final fallbackLetter = tab.channel.isNotEmpty
        ? tab.channel[0].toUpperCase()
        : '?';
    final tooltipText = shortcutIndex != null
        ? '$displayName (Ctrl+$shortcutIndex)'
        : displayName;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Center(
        child: Tooltip(
          message: tooltipText,
          waitDuration: const Duration(milliseconds: 500),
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
              constraints: const BoxConstraints(
                minWidth: minTabWidth,
                maxWidth: maxTabWidth,
              ),
              decoration: BoxDecoration(
                color: active
                    ? scheme.secondaryContainer.withValues(alpha: 0.9)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(
                  EchoChatSizing.compactRadius,
                ),
                border: Border.all(
                  color: active
                      ? scheme.primary.withValues(alpha: 0.35)
                      : Colors.transparent,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  EchoChatSizing.compactRadius,
                ),
                onTap: onSelect,
                child: Padding(
                  padding: const EdgeInsets.only(left: 7, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _TabChannelAvatar(
                        avatarUrl: tab.streamInfo?.avatarUrl,
                        fallbackLetter: fallbackLetter,
                        accent: accent,
                        isLive: tab.streamInfo?.isLive ?? false,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: active
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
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

/// Anchored, animated rounded popup menu listing all open channel tabs.
class _AllTabsPopupRoute extends PopupRoute<void> {
  _AllTabsPopupRoute({
    required this.anchorRect,
    required this.snapshotNotifier,
    required this.searchThreshold,
    required this.onSelectTab,
    required this.onCloseTab,
  });

  final Rect anchorRect;
  final ValueListenable<_AllTabsSnapshot> snapshotNotifier;
  final int searchThreshold;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss all tabs menu';

  @override
  Duration get transitionDuration => EchoChatMotion.fast;

  @override
  Duration get reverseTransitionDuration => EchoChatMotion.fast;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final screen = MediaQuery.sizeOf(context);
    const menuWidth = 300.0;
    const margin = 8.0;
    final left = (anchorRect.right - menuWidth)
        .clamp(margin, math.max(margin, screen.width - menuWidth - margin))
        .toDouble();
    final top = (anchorRect.bottom + 6.0)
        .clamp(margin, math.max(margin, screen.height - 160.0))
        .toDouble();
    final maxHeight = math.min(400.0, screen.height - top - margin);

    return Stack(
      children: <Widget>[
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.max(140.0, maxHeight)),
            child: _AllTabsPopupContent(
              snapshotNotifier: snapshotNotifier,
              searchThreshold: searchThreshold,
              onSelectTab: onSelectTab,
              onCloseTab: onCloseTab,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final motion = EchoChatMotion.of(context);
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
        scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
        alignment: Alignment.topRight,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.025),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      ),
    );
  }
}

class _AllTabsPopupContent extends StatefulWidget {
  const _AllTabsPopupContent({
    required this.snapshotNotifier,
    required this.searchThreshold,
    required this.onSelectTab,
    required this.onCloseTab,
  });

  final ValueListenable<_AllTabsSnapshot> snapshotNotifier;
  final int searchThreshold;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;

  @override
  State<_AllTabsPopupContent> createState() => _AllTabsPopupContentState();
}

class _AllTabsPopupContentState extends State<_AllTabsPopupContent> {
  final TextEditingController _searchCtrl = TextEditingController();
  final SmoothScrollController _listScrollCtrl = SmoothScrollController(
    debugLabel: 'all_tabs_popup_list',
  );

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onQueryChanged);
  }

  void _onQueryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onQueryChanged);
    _searchCtrl.dispose();
    _listScrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;

    return Material(
      key: const ValueKey<String>('all-tabs-popup'),
      color: scheme.surfaceContainerHigh,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ValueListenableBuilder<_AllTabsSnapshot>(
        valueListenable: widget.snapshotNotifier,
        builder: (context, snapshot, _) {
          final tabs = snapshot.tabs;
          final query = _searchCtrl.text.trim().toLowerCase();
          final showSearch = tabs.length >= widget.searchThreshold;
          final filtered = <({int index, ChannelTabSession tab})>[];
          for (var i = 0; i < tabs.length; i++) {
            final tab = tabs[i];
            final display = tab.streamInfo?.displayName.isNotEmpty == true
                ? tab.streamInfo!.displayName
                : tab.channel;
            if (query.isEmpty ||
                tab.channel.toLowerCase().contains(query) ||
                display.toLowerCase().contains(query)) {
              filtered.add((index: i, tab: tab));
            }
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: EchoChatTextField(
                    key: const ValueKey<String>('all-tabs-search-field'),
                    controller: _searchCtrl,
                    autofocus: true,
                    hintText: 'Filter tabs…',
                    prefixIcon: const Icon(
                      FluentIcons.search_20_regular,
                      size: 18,
                    ),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: _searchCtrl.clear,
                            icon: const Icon(
                              FluentIcons.dismiss_20_regular,
                              size: 16,
                            ),
                            style: EchoChatSizing.rowIconButtonStyle(
                              size: 28,
                              radius: 8,
                            ),
                          ),
                  ),
                ),
              Flexible(
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 18,
                        ),
                        child: Text(
                          'No matching tabs',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _listScrollCtrl,
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(6),
                        itemCount: filtered.length,
                        itemBuilder: (context, idx) {
                          final entry = filtered[idx];
                          final tab = entry.tab;
                          final active = entry.index == snapshot.activeIndex;
                          final accent = tab.platform == ChatPlatform.kick
                              ? ripple.kickAccent
                              : ripple.twitchAccent;
                          final displayName =
                              tab.streamInfo?.displayName.isNotEmpty == true
                              ? tab.streamInfo!.displayName
                              : tab.channel;
                          final fallbackLetter = tab.channel.isNotEmpty
                              ? tab.channel[0].toUpperCase()
                              : '?';

                          return ListTile(
                            key: ValueKey<String>('all-tabs-item-${tab.id}'),
                            dense: true,
                            shape: EchoChatSizing.tileShape(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 2,
                            ),
                            selected: active,
                            selectedTileColor: scheme.secondaryContainer
                                .withValues(alpha: 0.72),
                            leading: _TabChannelAvatar(
                              avatarUrl: tab.streamInfo?.avatarUrl,
                              fallbackLetter: fallbackLetter,
                              accent: accent,
                              isLive: tab.streamInfo?.isLive ?? false,
                            ),
                            title: Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: active
                                    ? scheme.onSecondaryContainer
                                    : scheme.onSurface,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (!active && tab.unreadMentions > 0)
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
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
                                  )
                                else if (!active && tab.unreadMessages > 0)
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                IconButton(
                                  key: ValueKey<String>(
                                    'all-tabs-close-${tab.id}',
                                  ),
                                  tooltip: 'Close tab',
                                  onPressed: () {
                                    final willBeEmpty = tabs.length <= 1;
                                    widget.onCloseTab(entry.index);
                                    if (willBeEmpty && context.mounted) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                                  icon: Icon(
                                    FluentIcons.dismiss_20_regular,
                                    size: 16,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  style: EchoChatSizing.rowIconButtonStyle(
                                    size: 28,
                                    radius: 8,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onSelectTab(entry.index);
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
