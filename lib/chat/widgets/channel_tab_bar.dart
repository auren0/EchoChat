import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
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
    this.accounts = const <AuthAccount>[],
    this.activeAccount,
    this.authReconnecting = false,
    this.authSwitching = false,
    required this.onSelectTab,
    required this.onCloseTab,
    required this.onAddChannel,
    required this.onOpenSettings,
    this.onSwitchAccount,
    this.onAddAccount,
    this.onSignOutAccount,
    this.onOpenBenchmark,
    this.onReorderTabs,
    this.onOpenQuickSwitcher,
    this.hotkeys = const HotkeyBindings(),
    this.inactiveTabStyle = InactiveTabStyle.full,
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;
  final ConnectionStatus twitchStatus;
  final String? loggedInUser;
  final List<AuthAccount> accounts;
  final AuthAccount? activeAccount;
  final bool authReconnecting;
  final bool authSwitching;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;
  final VoidCallback onAddChannel;
  final VoidCallback onOpenSettings;
  final ValueChanged<String>? onSwitchAccount;
  final VoidCallback? onAddAccount;
  final ValueChanged<String>? onSignOutAccount;
  final VoidCallback? onOpenBenchmark;
  final void Function(int oldIndex, int newIndex)? onReorderTabs;
  final VoidCallback? onOpenQuickSwitcher;
  final HotkeyBindings hotkeys;
  final InactiveTabStyle inactiveTabStyle;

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
  static const double _edgeFadeWidth = 44.0;
  static const double _revealMargin = 38.0;
  static const int _allTabsSearchThreshold = 6;

  final SmoothScrollController _scrollController = SmoothScrollController(
    debugLabel: 'channel_tab_bar',
  );
  final GlobalKey _stripKey = GlobalKey();
  final GlobalKey _allTabsBtnKey = GlobalKey();
  final GlobalKey _accountBtnKey = GlobalKey();
  final Map<String, GlobalKey> _tabKeys = <String, GlobalKey>{};
  final Set<String> _knownTabIds = <String>{};
  final Set<String> _enteringTabIds = <String>{};
  final List<_ExitingTab> _exitingTabs = <_ExitingTab>[];

  late final ValueNotifier<_AllTabsSnapshot> _allTabsNotifier;
  final ValueNotifier<bool> _hasHiddenLeft = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hasHiddenRight = ValueNotifier<bool>(false);
  Timer? _revealFollowUpTimer;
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
    _revealFollowUpTimer?.cancel();
    _scrollController.removeListener(_updateScrollHints);
    _scrollController.dispose();
    _allTabsNotifier.dispose();
    _hasHiddenLeft.dispose();
    _hasHiddenRight.dispose();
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
            (!tabRemoved && widget.activeIndex != oldWidget.activeIndex) ||
            widget.inactiveTabStyle != oldWidget.inactiveTabStyle)) {
      _scheduleScrollTabIntoView(newActiveId, widget.activeIndex);
      if (widget.inactiveTabStyle == InactiveTabStyle.avatarOnly &&
          motion.enabled) {
        _revealFollowUpTimer?.cancel();
        _revealFollowUpTimer = Timer(motion.normal, () {
          if (!mounted) return;
          _updateScrollHints();
          if (widget.activeIndex >= 0 &&
              widget.activeIndex < widget.tabs.length &&
              widget.tabs[widget.activeIndex].id == newActiveId) {
            _scrollTabIntoView(newActiveId, widget.activeIndex, retries: 1);
          }
        });
      }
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
    if (_hasHiddenLeft.value != canLeft) {
      _hasHiddenLeft.value = canLeft;
    }
    if (_hasHiddenRight.value != canRight) {
      _hasHiddenRight.value = canRight;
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

  Future<void> _openAccountMenu() async {
    final renderBox =
        _accountBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.attached) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final anchorRect = offset & renderBox.size;

    await Navigator.of(context).push<void>(
      _AccountMenuPopupRoute(
        anchorRect: anchorRect,
        accounts: widget.accounts,
        activeAccountId: widget.activeAccount?.accountKey,
        onSwitchAccount: (id) => widget.onSwitchAccount?.call(id),
        onAddAccount: () {
          if (widget.onAddAccount != null) {
            widget.onAddAccount!();
          } else {
            widget.onOpenSettings();
          }
        },
        onSignOutAccount: (id) => widget.onSignOutAccount?.call(id),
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
          // Horizontally scrollable, draggable channel tabs with animated
          // edge fades and overlaid scroll arrows (zero layout jumps).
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
                                  inactiveTabStyle: widget.inactiveTabStyle,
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
                          inactiveTabStyle: widget.inactiveTabStyle,
                          onFinished: () => _finishExiting(exiting.tab.id),
                        ),
                      ),
                    // Left edge fade + animated scroll arrow
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _edgeFadeWidth,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _hasHiddenLeft,
                        builder: (context, visible, _) =>
                            _TabScrollEdgeOverlay(
                              isLeft: true,
                              visible: visible,
                              surfaceColor: ripple.tabBarSurface,
                              buttonStyle: compactBtnStyle,
                              onPressed: () => _scrollByStep(-1),
                            ),
                      ),
                    ),
                    // Right edge fade + animated scroll arrow
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: _edgeFadeWidth,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _hasHiddenRight,
                        builder: (context, visible, _) =>
                            _TabScrollEdgeOverlay(
                              isLeft: false,
                              visible: visible,
                              surfaceColor: ripple.tabBarSurface,
                              buttonStyle: compactBtnStyle,
                              onPressed: () => _scrollByStep(1),
                            ),
                      ),
                    ),
                  ],
                ),
              ),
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
          _AccountMenuChip(
            key: _accountBtnKey,
            status: widget.twitchStatus,
            user: widget.activeAccount?.displayName ?? widget.loggedInUser,
            avatarUrl: widget.activeAccount?.avatarUrl,
            authReconnecting: widget.authReconnecting,
            authSwitching: widget.authSwitching,
            interactive:
                widget.onAddAccount != null ||
                widget.onSwitchAccount != null ||
                widget.accounts.isNotEmpty,
            onTap: _openAccountMenu,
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

/// Overlaid edge fade + animated scroll arrow for the tab strip.
///
/// Rebuilds only when [visible] flips, never on every scroll tick, and keeps
/// the tab strip width constant so tabs never jump when arrows appear/disappear.
class _TabScrollEdgeOverlay extends StatelessWidget {
  const _TabScrollEdgeOverlay({
    required this.isLeft,
    required this.visible,
    required this.surfaceColor,
    required this.buttonStyle,
    required this.onPressed,
  });

  final bool isLeft;
  final bool visible;
  final Color surfaceColor;
  final ButtonStyle buttonStyle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final duration = motion.isOff
        ? Duration.zero
        : (motion.isReduced ? motion.fast : const Duration(milliseconds: 180));
    final side = isLeft ? 'left' : 'right';

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        IgnorePointer(
          child: AnimatedOpacity(
            key: ValueKey<String>('tab-edge-fade-$side'),
            opacity: visible ? 1.0 : 0.0,
            duration: duration,
            curve: motion.curve,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isLeft
                      ? <Color>[
                          surfaceColor,
                          surfaceColor.withValues(alpha: 0.82),
                          surfaceColor.withValues(alpha: 0.0),
                        ]
                      : <Color>[
                          surfaceColor.withValues(alpha: 0.0),
                          surfaceColor.withValues(alpha: 0.82),
                          surfaceColor,
                        ],
                  stops: const <double>[0.0, 0.58, 1.0],
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
          child: IgnorePointer(
            key: ValueKey<String>('tab-scroll-$side-ignore'),
            ignoring: !visible,
            child: AnimatedOpacity(
              key: ValueKey<String>('tab-scroll-$side-opacity'),
              opacity: visible ? 1.0 : 0.0,
              duration: duration,
              curve: motion.curve,
              child: AnimatedSlide(
                offset: visible || !motion.isFull
                    ? Offset.zero
                    : Offset(isLeft ? -0.25 : 0.25, 0.0),
                duration: duration,
                curve: motion.curve,
                child: AnimatedScale(
                  scale: visible || !motion.isFull ? 1.0 : 0.85,
                  duration: duration,
                  curve: motion.curve,
                  child: IconButton(
                    key: ValueKey<String>('tab-scroll-$side'),
                    onPressed: onPressed,
                    tooltip: isLeft ? 'Scroll tabs left' : 'Scroll tabs right',
                    icon: Icon(
                      isLeft
                          ? FluentIcons.chevron_left_20_regular
                          : FluentIcons.chevron_right_20_regular,
                      size: 18,
                    ),
                    style: buttonStyle.copyWith(
                      backgroundColor: WidgetStateProperty.resolveWith<Color?>((
                        states,
                      ) {
                        if (states.contains(WidgetState.hovered)) {
                          return scheme.surfaceContainerHigh;
                        }
                        return surfaceColor.withValues(alpha: 0.92);
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shrinks + fades out a recently removed tab, then invokes [onFinished].
class _ExitingTabChip extends StatefulWidget {
  const _ExitingTabChip({
    required this.tab,
    required this.inactiveTabStyle,
    required this.onFinished,
  });

  final ChannelTabSession tab;
  final InactiveTabStyle inactiveTabStyle;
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
        inactiveTabStyle: widget.inactiveTabStyle,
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

class _ChannelTabChip extends StatefulWidget {
  const _ChannelTabChip({
    required this.tab,
    required this.active,
    this.inactiveTabStyle = InactiveTabStyle.full,
    this.shortcutIndex,
    required this.onSelect,
    required this.onClose,
  });

  static const double minTabWidth = 96.0;
  static const double maxTabWidth = 184.0;
  static const double compactWidth = 36.0;

  final ChannelTabSession tab;
  final bool active;
  final InactiveTabStyle inactiveTabStyle;
  final int? shortcutIndex;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  State<_ChannelTabChip> createState() => _ChannelTabChipState();
}

class _ChannelTabChipState extends State<_ChannelTabChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandCtrl;
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);

  bool get _isExpanded =>
      widget.active || widget.inactiveTabStyle == InactiveTabStyle.full;

  @override
  void initState() {
    super.initState();
    _expandCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: _isExpanded ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(_ChannelTabChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasExpanded =
        oldWidget.active || oldWidget.inactiveTabStyle == InactiveTabStyle.full;
    final isExpanded = _isExpanded;
    if (wasExpanded != isExpanded) {
      final motion = EchoChatMotion.readOf(context);
      if (motion.isOff) {
        _expandCtrl.value = isExpanded ? 1.0 : 0.0;
      } else {
        _expandCtrl.duration = motion.isFull
            ? const Duration(milliseconds: 200)
            : motion.fast;
        if (isExpanded) {
          // ignore: unawaited_futures
          _expandCtrl.forward();
        } else {
          // ignore: unawaited_futures
          _expandCtrl.reverse();
        }
      }
    }
  }

  @override
  void dispose() {
    _expandCtrl.dispose();
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final tab = widget.tab;
    final active = widget.active;
    final isExpanded = _isExpanded;
    final accent = tab.platform == ChatPlatform.kick
        ? ripple.kickAccent
        : ripple.twitchAccent;
    final displayName = tab.streamInfo?.displayName.isNotEmpty == true
        ? tab.streamInfo!.displayName
        : tab.channel;
    final fallbackLetter = tab.channel.isNotEmpty
        ? tab.channel[0].toUpperCase()
        : '?';
    final tooltipText = widget.shortcutIndex != null
        ? '$displayName (Ctrl+${widget.shortcutIndex})'
        : displayName;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Center(
        child: MouseRegion(
          onEnter: (_) {
            if ((ModalRoute.of(context)?.isCurrent ?? true) &&
                !_hovered.value) {
              _hovered.value = true;
            }
          },
          onExit: (_) {
            if (_hovered.value) {
              _hovered.value = false;
            }
          },
          child: Tooltip(
            message: tooltipText,
            waitDuration: const Duration(milliseconds: 500),
            child: Listener(
              onPointerDown: (event) {
                if (event.buttons == kMiddleMouseButton) {
                  widget.onClose();
                }
              },
              child: AnimatedBuilder(
                animation: _expandCtrl,
                builder: (context, _) {
                  final raw = motion.isOff
                      ? (isExpanded ? 1.0 : 0.0)
                      : _expandCtrl.value;
                  final t = motion.isOff
                      ? raw
                      : motion.curve.transform(raw).clamp(0.0, 1.0);
                  final showCompactBadge = !active && !isExpanded && t < 0.35;

                  return Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      AnimatedContainer(
                        duration: motion.fast,
                        curve: motion.curve,
                        height: EchoChatSizing.compactHeight,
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
                          onTap: widget.onSelect,
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: lerpDouble(6.0, 7.0, t)!,
                              right: lerpDouble(6.0, 4.0, t)!,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _TabChannelAvatar(
                                  tabId: tab.id,
                                  avatarUrl: tab.streamInfo?.avatarUrl,
                                  fallbackLetter: fallbackLetter,
                                  accent: accent,
                                  isLive: tab.streamInfo?.isLive ?? false,
                                  surfaceColor: ripple.tabBarSurface,
                                ),
                                if (t > 0.001)
                                  ClipRect(
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      widthFactor: t,
                                      child: Opacity(
                                        opacity: t,
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minWidth:
                                                _ChannelTabChip.minTabWidth -
                                                _ChannelTabChip.compactWidth,
                                            maxWidth:
                                                _ChannelTabChip.maxTabWidth -
                                                _ChannelTabChip.compactWidth,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  displayName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  softWrap: false,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: active
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: active
                                                        ? scheme
                                                              .onSecondaryContainer
                                                        : scheme
                                                              .onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              _TabTrailingIndicatorSlot(
                                                tabId: tab.id,
                                                active: active,
                                                unreadMessages:
                                                    tab.unreadMessages,
                                                unreadMentions:
                                                    tab.unreadMentions,
                                                hoveredListenable: _hovered,
                                                onClose: widget.onClose,
                                              ),
                                            ],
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
                      if (!isExpanded)
                        Positioned(
                          top: -3,
                          right: -3,
                          child: _CompactTabCornerSlot(
                            tabId: tab.id,
                            showCompactBadge: showCompactBadge,
                            unreadMessages: tab.unreadMessages,
                            unreadMentions: tab.unreadMentions,
                            surfaceColor: ripple.tabBarSurface,
                            hoveredListenable: _hovered,
                            onClose: widget.onClose,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountMenuChip extends StatelessWidget {
  const _AccountMenuChip({
    super.key,
    required this.status,
    required this.user,
    this.avatarUrl,
    this.authReconnecting = false,
    this.authSwitching = false,
    this.interactive = true,
    this.onTap,
  });

  final ConnectionStatus status;
  final String? user;
  final String? avatarUrl;
  final bool authReconnecting;
  final bool authSwitching;
  final bool interactive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final (Color dot, String label) = authSwitching
        ? (scheme.primary, l10n.accountSwitching)
        : authReconnecting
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
              user ?? l10n.statusConnecting,
            ),
            ConnectionStatus.reconnecting => (
              Colors.orange,
              user != null
                  ? '$user · ${l10n.statusReconnecting}'
                  : l10n.statusReconnecting,
            ),
            ConnectionStatus.disconnected => (
              scheme.outline,
              user ?? l10n.statusOffline,
            ),
          };
    final hasAvatar = avatarUrl != null && avatarUrl!.isNotEmpty;
    final hasUser = user != null && user!.isNotEmpty;
    final radius = BorderRadius.circular(EchoChatSizing.compactRadius);

    final inner = Container(
      height: EchoChatSizing.compactHeight,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.78),
        borderRadius: radius,
        border: Border.all(
          color: authSwitching
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (authSwitching)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            )
          else if (hasUser)
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                CircleAvatar(
                  radius: 10,
                  backgroundColor: ext.twitchAccent.withValues(alpha: 0.22),
                  backgroundImage: hasAvatar ? NetworkImage(avatarUrl!) : null,
                  child: hasAvatar
                      ? null
                      : Text(
                          user![0].toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: ext.twitchAccent,
                          ),
                        ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: AnimatedContainer(
                    duration: motion.fast,
                    curve: motion.curve,
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: scheme.surfaceContainerHigh,
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            )
          else ...<Widget>[
            AnimatedContainer(
              duration: motion.fast,
              curve: motion.curve,
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Icon(
              FluentIcons.person_20_regular,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ],
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: EchoChatAnimatedText(
              label,
              slide: false,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (interactive) ...<Widget>[
            const SizedBox(width: 4),
            Icon(
              FluentIcons.chevron_down_16_regular,
              size: 14,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    if (!interactive || onTap == null) return inner;
    return Tooltip(
      message: l10n.accountSwitchTooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey<String>('header-account-button'),
          borderRadius: radius,
          onTap: authSwitching ? null : onTap,
          child: inner,
        ),
      ),
    );
  }
}

class _AccountMenuPopupRoute extends PopupRoute<void> {
  _AccountMenuPopupRoute({
    required this.anchorRect,
    required this.accounts,
    required this.activeAccountId,
    required this.onSwitchAccount,
    required this.onAddAccount,
    required this.onSignOutAccount,
  });

  final Rect anchorRect;
  final List<AuthAccount> accounts;
  final String? activeAccountId;
  final ValueChanged<String> onSwitchAccount;
  final VoidCallback onAddAccount;
  final ValueChanged<String> onSignOutAccount;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Account menu';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 170);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final screenSize = MediaQuery.sizeOf(context);
    const double menuWidth = 286;
    final double maxHeight = math.min(380, screenSize.height - 84);
    final double left = (anchorRect.right - menuWidth).clamp(
      8.0,
      math.max(8.0, screenSize.width - menuWidth - 8.0),
    );
    final double top = (anchorRect.bottom + 6).clamp(
      8.0,
      math.max(8.0, screenSize.height - maxHeight - 8.0),
    );

    return Stack(
      children: <Widget>[
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Material(
              key: const ValueKey<String>('account-switcher-menu'),
              elevation: 10,
              shadowColor: Colors.black.withValues(alpha: 0.36),
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: _AccountMenuContent(
                accounts: accounts,
                activeAccountId: activeAccountId,
                onSwitchAccount: onSwitchAccount,
                onAddAccount: onAddAccount,
                onSignOutAccount: onSignOutAccount,
              ),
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
        scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
        alignment: Alignment.topRight,
        child: child,
      ),
    );
  }
}

class _AccountMenuContent extends StatelessWidget {
  const _AccountMenuContent({
    required this.accounts,
    required this.activeAccountId,
    required this.onSwitchAccount,
    required this.onAddAccount,
    required this.onSignOutAccount,
  });

  final List<AuthAccount> accounts;
  final String? activeAccountId;
  final ValueChanged<String> onSwitchAccount;
  final VoidCallback onAddAccount;
  final ValueChanged<String> onSignOutAccount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final acc in accounts) ...<Widget>[
            Builder(
              builder: (context) {
                final isActive = acc.accountKey == activeAccountId;
                final hasAvatar =
                    acc.avatarUrl != null && acc.avatarUrl!.isNotEmpty;
                return ListTile(
                  key: ValueKey<String>('account-menu-item-${acc.accountKey}'),
                  dense: true,
                  shape: EchoChatSizing.tileShape(),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  selected: isActive,
                  selectedTileColor: scheme.secondaryContainer.withValues(
                    alpha: 0.72,
                  ),
                  leading: CircleAvatar(
                    radius: 15,
                    backgroundColor: ext.twitchAccent.withValues(alpha: 0.2),
                    backgroundImage: hasAvatar
                        ? NetworkImage(acc.avatarUrl!)
                        : null,
                    child: hasAvatar
                        ? null
                        : Text(
                            acc.displayName[0].toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: ext.twitchAccent,
                            ),
                          ),
                  ),
                  title: Text(
                    acc.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                      color: isActive
                          ? scheme.onSecondaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    '@${acc.login}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (isActive)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            FluentIcons.checkmark_circle_20_filled,
                            size: 18,
                            color: scheme.primary,
                          ),
                        ),
                      IconButton(
                        key: ValueKey<String>(
                          'account-menu-signout-${acc.accountKey}',
                        ),
                        tooltip: l10n.signOut,
                        onPressed: () {
                          Navigator.of(context).pop();
                          onSignOutAccount(acc.accountKey);
                        },
                        style: EchoChatSizing.rowIconButtonStyle(
                          size: 28,
                          radius: 8,
                        ),
                        icon: Icon(
                          FluentIcons.sign_out_20_regular,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    if (!isActive) {
                      onSwitchAccount(acc.accountKey);
                    }
                  },
                );
              },
            ),
            const SizedBox(height: 2),
          ],
          if (accounts.isNotEmpty)
            Divider(
              height: 10,
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ListTile(
            key: const ValueKey<String>('account-menu-add'),
            dense: true,
            shape: EchoChatSizing.tileShape(),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 4,
            ),
            leading: Icon(
              accounts.isEmpty
                  ? FluentIcons.arrow_enter_20_regular
                  : FluentIcons.person_add_20_regular,
              size: 18,
              color: ext.twitchAccent,
            ),
            title: Text(
              accounts.isEmpty ? l10n.signInWithTwitch : l10n.accountAdd,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            onTap: () {
              Navigator.of(context).pop();
              onAddAccount();
            },
          ),
        ],
      ),
    );
  }
}

class _TabChannelAvatar extends StatelessWidget {
  const _TabChannelAvatar({
    this.tabId,
    required this.avatarUrl,
    required this.fallbackLetter,
    required this.accent,
    required this.isLive,
    this.surfaceColor,
  });

  final String? tabId;
  final String? avatarUrl;
  final String fallbackLetter;
  final Color accent;
  final bool isLive;
  final Color? surfaceColor;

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
                duration: motion.indicator,
                curve: motion.curve,
                child: AnimatedScale(
                  scale: (isLive || !motion.isFull) ? 1.0 : 0.4,
                  duration: motion.indicator,
                  curve: motion.curve,
                  child: Container(
                    key: const ValueKey<String>('tab-live-dot'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _liveRed,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: surfaceColor ?? scheme.surface,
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

/// Fixed-size trailing slot for expanded channel tabs that smoothly cross-fades
/// between the unread dot/mention indicator and the close button on hover.
///
/// Isolated inside a [RepaintBoundary] and driven by [hoveredListenable] so
/// hovering a tab never rebuilds the parent tab bar or tab chip, and the dot
/// and close button can never be visible together.
class _TabTrailingIndicatorSlot extends StatelessWidget {
  const _TabTrailingIndicatorSlot({
    required this.tabId,
    required this.active,
    required this.unreadMessages,
    required this.unreadMentions,
    required this.hoveredListenable,
    required this.onClose,
  });

  final String tabId;
  final bool active;
  final int unreadMessages;
  final int unreadMentions;
  final ValueListenable<bool> hoveredListenable;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;

    return RepaintBoundary(
      child: SizedBox(
        width: 22,
        height: 20,
        child: ValueListenableBuilder<bool>(
          valueListenable: hoveredListenable,
          builder: (context, hovered, _) {
            final isHovered = hovered && routeCurrent;
            final showClose = active || isHovered;
            final showMentions = !showClose && unreadMentions > 0;
            final showDot = !showClose && !showMentions && unreadMessages > 0;
            final duration = motion.indicator;

            return Stack(
              alignment: Alignment.center,
              children: <Widget>[
                IgnorePointer(
                  child: AnimatedOpacity(
                    key: ValueKey<String>('tab-unread-dot-opacity-$tabId'),
                    opacity: showDot ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showDot || !motion.isFull) ? 1.0 : 0.6,
                      duration: duration,
                      curve: motion.curve,
                      child: Container(
                        key: ValueKey<String>('tab-unread-dot-$tabId'),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    key: ValueKey<String>('tab-unread-mention-opacity-$tabId'),
                    opacity: showMentions ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showMentions || !motion.isFull) ? 1.0 : 0.6,
                      duration: duration,
                      curve: motion.curve,
                      child: Container(
                        key: ValueKey<String>('tab-unread-mention-$tabId'),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 15,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.error,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          unreadMentions > 9 ? '9+' : '$unreadMentions',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                            color: scheme.onError,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  ignoring: !showClose,
                  child: AnimatedOpacity(
                    key: ValueKey<String>('tab-close-opacity-$tabId'),
                    opacity: showClose ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showClose || !motion.isFull) ? 1.0 : 0.75,
                      duration: duration,
                      curve: motion.curve,
                      child: InkWell(
                        key: ValueKey<String>('tab-close-$tabId'),
                        borderRadius: BorderRadius.circular(6),
                        onTap: onClose,
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: Center(
                            child: Icon(
                              FluentIcons.dismiss_20_regular,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Isolated top-right corner slot for compact (`avatarOnly`) inactive tabs.
///
/// Cross-fades mutually exclusively between the unread dot/mention badge and
/// the hover close button inside a fixed 16x16 [RepaintBoundary] slot.
class _CompactTabCornerSlot extends StatelessWidget {
  const _CompactTabCornerSlot({
    required this.tabId,
    required this.showCompactBadge,
    required this.unreadMessages,
    required this.unreadMentions,
    required this.surfaceColor,
    required this.hoveredListenable,
    required this.onClose,
  });

  final String tabId;
  final bool showCompactBadge;
  final int unreadMessages;
  final int unreadMentions;
  final Color surfaceColor;
  final ValueListenable<bool> hoveredListenable;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;

    return RepaintBoundary(
      child: SizedBox(
        width: 16,
        height: 16,
        child: ValueListenableBuilder<bool>(
          valueListenable: hoveredListenable,
          builder: (context, hovered, _) {
            final isHovered = hovered && routeCurrent;
            final showClose = isHovered;
            final showMentions =
                !showClose && showCompactBadge && unreadMentions > 0;
            final showDot =
                !showClose &&
                showCompactBadge &&
                !showMentions &&
                unreadMessages > 0;
            final duration = motion.indicator;

            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: <Widget>[
                IgnorePointer(
                  child: AnimatedOpacity(
                    key: ValueKey<String>(
                      'tab-avatar-unread-opacity-$tabId',
                    ),
                    opacity: showDot ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showDot || !motion.isFull) ? 1.0 : 0.55,
                      duration: duration,
                      curve: motion.curve,
                      child: Container(
                        key: ValueKey<String>('tab-avatar-unread-$tabId'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: surfaceColor, width: 1.3),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    key: ValueKey<String>(
                      'tab-avatar-mention-opacity-$tabId',
                    ),
                    opacity: showMentions ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showMentions || !motion.isFull) ? 1.0 : 0.55,
                      duration: duration,
                      curve: motion.curve,
                      child: Container(
                        key: ValueKey<String>('tab-avatar-mention-$tabId'),
                        constraints: const BoxConstraints(
                          minWidth: 13,
                          minHeight: 13,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.error,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: surfaceColor, width: 1.2),
                        ),
                        child: Text(
                          unreadMentions > 9 ? '9+' : '$unreadMentions',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                            color: scheme.onError,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  ignoring: !showClose,
                  child: AnimatedOpacity(
                    key: ValueKey<String>(
                      'tab-compact-close-opacity-$tabId',
                    ),
                    opacity: showClose ? 1.0 : 0.0,
                    duration: duration,
                    curve: motion.curve,
                    child: AnimatedScale(
                      scale: (showClose || !motion.isFull) ? 1.0 : 0.7,
                      duration: duration,
                      curve: motion.curve,
                      child: Material(
                        color: scheme.surfaceContainerHighest,
                        shape: CircleBorder(
                          side: BorderSide(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.65,
                            ),
                          ),
                        ),
                        elevation: 2,
                        child: InkWell(
                          key: ValueKey<String>('tab-compact-close-$tabId'),
                          customBorder: const CircleBorder(),
                          onTap: onClose,
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: Icon(
                              FluentIcons.dismiss_16_regular,
                              size: 10,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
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
