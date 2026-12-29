import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/core/motion/echochat_motion.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapTabBar(
  Widget child, {
  AnimationLevel motionLevel = AnimationLevel.full,
  SmoothScrollMode scrollMode = SmoothScrollMode.smooth,
}) {
  return SmoothScrollScope(
    mode: scrollMode,
    child: EchoChatMotionScope(
      level: motionLevel,
      child: MaterialApp(
        locale: const Locale('en'),
        scrollBehavior: const EchoChatScrollBehavior(),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(body: Align(alignment: Alignment.topCenter, child: child)),
      ),
    ),
  );
}

List<ChannelTabSession> _makeManyTabs(int count) {
  return List<ChannelTabSession>.generate(count, (i) {
    final tab = ChannelTabSession(
      platform: i.isEven ? ChatPlatform.twitch : ChatPlatform.kick,
      channel: 'channel_${i.toString().padLeft(2, '0')}',
      buffer: MessageBuffer(),
    );
    if (i == 0) {
      tab.streamInfo = ChannelStreamInfo(
        login: 'channel_00',
        displayName: 'Channel_00',
        isLive: true,
        viewerCount: 4200,
        categoryName: 'Just Chatting',
        title: 'Live',
        fetchedAt: DateTime(2026),
      );
    }
    if (i == 3) tab.unreadMessages = 5;
    if (i == 4) tab.unreadMentions = 2;
    return tab;
  });
}

ScrollPosition _tabBarScrollPosition(WidgetTester tester) {
  final scrollableFinder = find.descendant(
    of: find.byType(ChannelTabBar),
    matching: find.byType(Scrollable),
  );
  final state = tester.state<ScrollableState>(scrollableFinder);
  return state.position;
}

void main() {
  group('ChannelTabBar overflow & scrolling', () {
    testWidgets(
      'many tabs: no overflow, + button stays pinned, wheel scrolls horizontally, arrows update',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tabs = _makeManyTabs(18);
        addTearDown(() {
          for (final t in tabs) {
            t.buffer.dispose();
          }
        });

        await tester.pumpWidget(
          _wrapTabBar(
            ChannelTabBar(
              tabs: tabs,
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: 'tester',
              onSelectTab: (_) {},
              onCloseTab: (_) {},
              onAddChannel: () {},
              onOpenSettings: () {},
              onReorderTabs: (_, _) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pos = _tabBarScrollPosition(tester);
        expect(pos.maxScrollExtent, greaterThan(200.0));
        expect(pos.pixels, 0.0);

        // "+" button is pinned and fully inside the 900 px viewport.
        final addBtn = find.byKey(const ValueKey<String>('tab-add-channel'));
        expect(addBtn, findsOneWidget);
        final addRect = tester.getRect(addBtn);
        expect(addRect.right, lessThanOrEqualTo(900.0));
        expect(addRect.left, greaterThan(0.0));

        // Right arrow visible, left arrow hidden & ignoring pointer at offset 0.
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-right-opacity')),
              )
              .opacity,
          1.0,
        );
        expect(
          tester
              .widget<IgnorePointer>(
                find.byKey(const ValueKey<String>('tab-scroll-right-ignore')),
              )
              .ignoring,
          isFalse,
        );
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-left-opacity')),
              )
              .opacity,
          0.0,
        );
        expect(
          tester
              .widget<IgnorePointer>(
                find.byKey(const ValueKey<String>('tab-scroll-left-ignore')),
              )
              .ignoring,
          isTrue,
        );

        // Vertical mouse wheel over the tab strip scrolls horizontally via smooth scroll.
        final stripCenter = tester.getCenter(find.byType(ReorderableListView));
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(pointer.hover(stripCenter));
        tester.binding.handlePointerEvent(
          pointer.scroll(const Offset(0, 180)),
        );
        // Pump a few frames so the smooth scroll ticker advances and settles.
        await tester.pump(const Duration(milliseconds: 50));
        expect(pos.pixels, greaterThan(0.0));
        await tester.pumpAndSettle();
        expect(pos.pixels, greaterThanOrEqualTo(150.0));

        // Left arrow now appears since we scrolled away from 0.
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-left-opacity')),
              )
              .opacity,
          1.0,
        );
        expect(
          tester
              .widget<IgnorePointer>(
                find.byKey(const ValueKey<String>('tab-scroll-left-ignore')),
              )
              .ignoring,
          isFalse,
        );

        // "+" button remains pinned at the exact same x-coordinate after scrolling.
        expect(tester.getRect(addBtn).right, closeTo(addRect.right, 1.0));
      },
    );

    testWidgets(
      'active tab auto-scrolls into view on switch, add scrolls new tab in, close keeps scroll stable',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tabs = _makeManyTabs(18);
        addTearDown(() {
          for (final t in tabs) {
            t.buffer.dispose();
          }
        });
        var activeIndex = 0;
        late void Function(VoidCallback) setLocalState;

        await tester.pumpWidget(
          _wrapTabBar(
            StatefulBuilder(
              builder: (context, setState) {
                setLocalState = setState;
                return ChannelTabBar(
                  tabs: List<ChannelTabSession>.of(tabs),
                  activeIndex: activeIndex,
                  twitchStatus: ConnectionStatus.connected,
                  loggedInUser: 'tester',
                  onSelectTab: (i) => setState(() => activeIndex = i),
                  onCloseTab: (_) {},
                  onAddChannel: () {},
                  onOpenSettings: () {},
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pos = _tabBarScrollPosition(tester);
        expect(pos.pixels, 0.0);

        // Programmatically switch to the last tab (e.g. Ctrl+Tab / Ctrl+K).
        setLocalState(() => activeIndex = tabs.length - 1);
        await tester.pumpAndSettle();

        expect(pos.pixels, greaterThan(pos.maxScrollExtent - 80.0));
        expect(find.text('channel_17'), findsOneWidget);

        // Switch back to tab 0 -> scrolls back to the start.
        setLocalState(() => activeIndex = 0);
        await tester.pumpAndSettle();
        expect(pos.pixels, lessThan(40.0));

        // Add a new tab at the end -> auto-scrolls into view.
        final newTab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'brand_new_channel',
          buffer: MessageBuffer(),
        );
        addTearDown(newTab.buffer.dispose);
        setLocalState(() {
          tabs.add(newTab);
          activeIndex = tabs.length - 1;
        });
        await tester.pumpAndSettle();
        expect(find.text('brand_new_channel'), findsOneWidget);
        expect(pos.pixels, greaterThan(pos.maxScrollExtent - 80.0));

        // Scroll to the middle with an active visible tab, then close an
        // inactive tab far to the right: scroll position must stay stable.
        setLocalState(() => activeIndex = 3);
        await tester.pumpAndSettle();
        pos.jumpTo(300.0);
        await tester.pumpAndSettle();
        final beforeClose = pos.pixels;
        setLocalState(tabs.removeLast);
        await tester.pumpAndSettle();
        expect(pos.pixels, closeTo(beforeClose, 1.0));
      },
    );

    testWidgets(
      'all-tabs menu lists every tab, filters via search, selects & scrolls tab into view',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tabs = _makeManyTabs(16);
        addTearDown(() {
          for (final t in tabs) {
            t.buffer.dispose();
          }
        });
        var activeIndex = 0;
        int? closedIdx;

        await tester.pumpWidget(
          _wrapTabBar(
            StatefulBuilder(
              builder: (context, setState) {
                return ChannelTabBar(
                  tabs: List<ChannelTabSession>.of(tabs),
                  activeIndex: activeIndex,
                  twitchStatus: ConnectionStatus.connected,
                  loggedInUser: 'tester',
                  onSelectTab: (i) => setState(() => activeIndex = i),
                  onCloseTab: (i) {
                    closedIdx = i;
                    setState(() {
                      tabs.removeAt(i);
                      if (activeIndex >= tabs.length) {
                        activeIndex = tabs.length - 1;
                      }
                    });
                  },
                  onAddChannel: () {},
                  onOpenSettings: () {},
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open the all-tabs popup.
        await tester.tap(find.byIcon(FluentIcons.chevron_down_20_regular));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('all-tabs-popup')),
          findsOneWidget,
        );
        // Search field appears because there are many tabs (>= 6).
        final searchField = find.byKey(
          const ValueKey<String>('all-tabs-search-field'),
        );
        expect(searchField, findsOneWidget);

        // Verify CLAUDE.md ListTile rules: rounded shape and non-zero contentPadding.
        final firstTile = tester.widget<ListTile>(find.byType(ListTile).first);
        expect(firstTile.shape, isA<RoundedRectangleBorder>());
        expect(firstTile.contentPadding, isNot(EdgeInsets.zero));

        // Filter to the last tab (which is currently offscreen in the tab strip).
        await tester.enterText(searchField, 'channel_15');
        await tester.pumpAndSettle();

        final targetItem = find.byKey(
          ValueKey<String>('all-tabs-item-${tabs[15].id}'),
        );
        expect(targetItem, findsOneWidget);

        // Tap to select channel_15 -> closes menu, activates index 15, scrolls it into view.
        await tester.tap(targetItem);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('all-tabs-popup')),
          findsNothing,
        );
        expect(activeIndex, 15);
        final pos = _tabBarScrollPosition(tester);
        expect(pos.pixels, greaterThan(pos.maxScrollExtent - 80.0));
        expect(find.text('channel_15'), findsOneWidget);

        // Re-open all-tabs menu and close a tab from inside the menu.
        await tester.tap(find.byIcon(FluentIcons.chevron_down_20_regular));
        await tester.pumpAndSettle();
        final closeFirstBtn = find.byKey(
          ValueKey<String>('all-tabs-close-${tabs[0].id}'),
        );
        expect(closeFirstBtn, findsOneWidget);
        await tester.tap(closeFirstBtn);
        await tester.pumpAndSettle();
        expect(closedIdx, 0);
      },
    );

    testWidgets('reorder drag near the right edge auto-scrolls the tab row', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tabs = _makeManyTabs(16);
      addTearDown(() {
        for (final t in tabs) {
          t.buffer.dispose();
        }
      });

      await tester.pumpWidget(
        _wrapTabBar(
          ChannelTabBar(
            tabs: tabs,
            activeIndex: 0,
            twitchStatus: ConnectionStatus.connected,
            loggedInUser: 'tester',
            onSelectTab: (_) {},
            onCloseTab: (_) {},
            onAddChannel: () {},
            onOpenSettings: () {},
            onReorderTabs: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pos = _tabBarScrollPosition(tester);
      expect(pos.pixels, 0.0);

      final stripRect = tester.getRect(find.byType(ReorderableListView));
      final firstTabCenter = tester.getCenter(find.text('Channel_00'));

      // Start dragging tab 0 and move it to the right edge of the tab strip.
      final gesture = await tester.startGesture(firstTabCenter);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset(stripRect.right - 8, stripRect.center.dy));
      // Hold near the right edge across several frames so ReorderableListView
      // auto-scrolls the horizontal viewport.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(pos.pixels, greaterThan(0.0));

      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('ChannelTabBar smooth scroll arrows', () {
    testWidgets(
      'arrows hidden when no overflow, animate on scroll, ignore pointer when hidden, no strip jump',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Few tabs -> no overflow -> both arrows hidden and ignoring pointer.
        final fewTabs = _makeManyTabs(2);
        addTearDown(() {
          for (final t in fewTabs) {
            t.buffer.dispose();
          }
        });

        await tester.pumpWidget(
          _wrapTabBar(
            ChannelTabBar(
              tabs: fewTabs,
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: 'tester',
              onSelectTab: (_) {},
              onCloseTab: (_) {},
              onAddChannel: () {},
              onOpenSettings: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-left-opacity')),
              )
              .opacity,
          0.0,
        );
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-right-opacity')),
              )
              .opacity,
          0.0,
        );
        expect(
          find.byKey(const ValueKey<String>('tab-scroll-left')).hitTestable(),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('tab-scroll-right')).hitTestable(),
          findsNothing,
        );

        // Many tabs -> right arrow visible, left arrow hidden.
        final manyTabs = _makeManyTabs(18);
        addTearDown(() {
          for (final t in manyTabs) {
            t.buffer.dispose();
          }
        });

        await tester.pumpWidget(
          _wrapTabBar(
            ChannelTabBar(
              key: const ValueKey<String>('many-tabs-bar'),
              tabs: manyTabs,
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: 'tester',
              onSelectTab: (_) {},
              onCloseTab: (_) {},
              onAddChannel: () {},
              onOpenSettings: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stripWidthBefore = tester
            .getSize(find.byType(ReorderableListView))
            .width;
        final pos = _tabBarScrollPosition(tester);

        // Scroll right -> left arrow animates in (duration > 0 in Full mode).
        pos.jumpTo(150.0);
        await tester.pump();
        final leftAnim = tester.widget<AnimatedOpacity>(
          find.byKey(const ValueKey<String>('tab-scroll-left-opacity')),
        );
        expect(leftAnim.duration, greaterThan(Duration.zero));
        expect(leftAnim.opacity, 1.0);

        // Mid-animation check: AnimatedOpacity is actively running (not settled yet).
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.binding.hasScheduledFrame, isTrue);

        await tester.pumpAndSettle();
        // Tab strip width stays identical (zero layout jump).
        expect(
          tester.getSize(find.byType(ReorderableListView)).width,
          stripWidthBefore,
        );

        // Scroll to the very end -> right arrow hides & ignores pointer.
        // ReorderableListView.builder lazily refines maxScrollExtent as
        // trailing variable-width items enter the cacheExtent.
        for (var i = 0; i < 6 && pos.pixels < pos.maxScrollExtent - 0.5; i++) {
          pos.jumpTo(pos.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        expect(pos.pixels, closeTo(pos.maxScrollExtent, 0.5));
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey<String>('tab-scroll-right-opacity')),
              )
              .opacity,
          0.0,
        );
        expect(
          tester
              .widget<IgnorePointer>(
                find.byKey(const ValueKey<String>('tab-scroll-right-ignore')),
              )
              .ignoring,
          isTrue,
        );
        expect(
          find.byKey(const ValueKey<String>('tab-scroll-right')).hitTestable(),
          findsNothing,
        );
      },
    );

    testWidgets('Animations Off makes arrow transitions instant', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tabs = _makeManyTabs(18);
      addTearDown(() {
        for (final t in tabs) {
          t.buffer.dispose();
        }
      });

      await tester.pumpWidget(
        _wrapTabBar(
          ChannelTabBar(
            tabs: tabs,
            activeIndex: 0,
            twitchStatus: ConnectionStatus.connected,
            loggedInUser: 'tester',
            onSelectTab: (_) {},
            onCloseTab: (_) {},
            onAddChannel: () {},
            onOpenSettings: () {},
          ),
          motionLevel: AnimationLevel.off,
        ),
      );
      await tester.pumpAndSettle();

      final pos = _tabBarScrollPosition(tester);
      pos.jumpTo(150.0);
      await tester.pump();

      final leftAnim = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey<String>('tab-scroll-left-opacity')),
      );
      expect(leftAnim.duration, Duration.zero);
      expect(leftAnim.opacity, 1.0);
    });
  });

  group('ChannelTabBar compact inactive tabs (avatarOnly)', () {
    testWidgets(
      'inactive tabs show avatar only with badges & live ring, active shows label, switching swaps label smoothly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tabs = _makeManyTabs(6);
        // Make tab 2 also live while inactive to verify live ring on compact tab.
        tabs[2].streamInfo = ChannelStreamInfo(
          login: 'channel_02',
          displayName: 'Channel_02',
          isLive: true,
          viewerCount: 900,
          categoryName: 'Games',
          title: 'Live 2',
          fetchedAt: DateTime(2026),
        );
        addTearDown(() {
          for (final t in tabs) {
            t.buffer.dispose();
          }
        });

        var activeIndex = 0;
        int? closedIdx;
        late void Function(VoidCallback) setLocalState;

        await tester.pumpWidget(
          _wrapTabBar(
            StatefulBuilder(
              builder: (context, setState) {
                setLocalState = setState;
                return ChannelTabBar(
                  tabs: List<ChannelTabSession>.of(tabs),
                  activeIndex: activeIndex,
                  inactiveTabStyle: InactiveTabStyle.avatarOnly,
                  twitchStatus: ConnectionStatus.connected,
                  loggedInUser: 'tester',
                  onSelectTab: (i) => setState(() => activeIndex = i),
                  onCloseTab: (i) => closedIdx = i,
                  onAddChannel: () {},
                  onOpenSettings: () {},
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Active tab 0 shows its label; inactive tabs show no label text.
        expect(find.text('Channel_00'), findsOneWidget);
        expect(find.text('channel_01'), findsNothing);
        expect(find.text('Channel_02'), findsNothing);
        expect(find.text('channel_03'), findsNothing);

        // Inactive tab 3 keeps unread dot badge; tab 4 keeps mention badge.
        expect(
          find.byKey(ValueKey<String>('tab-avatar-unread-${tabs[3].id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('tab-avatar-mention-${tabs[4].id}')),
          findsOneWidget,
        );

        // Inactive live tab 2 keeps its live dot (active tab 0 + inactive tab 2).
        expect(
          find.byKey(const ValueKey<String>('tab-live-dot')),
          findsNWidgets(6),
        );
        final tab2Finder = find.byKey(ValueKey<String>('tab-${tabs[2].id}'));
        final tab2LiveOpacity = tester.widget<AnimatedOpacity>(
          find
              .descendant(
                of: tab2Finder,
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        );
        expect(tab2LiveOpacity.opacity, 1.0);

        // Inactive compact tab is much narrower than the active expanded tab.
        final activeWidth = tester
            .getSize(find.byKey(ValueKey<String>('tab-${tabs[0].id}')))
            .width;
        final inactiveWidth = tester.getSize(tab2Finder).width;
        expect(activeWidth, greaterThan(inactiveWidth + 30.0));

        // Hover inactive compact tab 1 -> close button becomes interactive and closes tab.
        final tab1Finder = find.byKey(ValueKey<String>('tab-${tabs[1].id}'));
        final hoverPointer = TestPointer(2, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(
          hoverPointer.hover(tester.getCenter(tab1Finder)),
        );
        await tester.pumpAndSettle();
        final compactClose = find.byKey(
          ValueKey<String>('tab-compact-close-${tabs[1].id}'),
        );
        expect(compactClose.hitTestable(), findsOneWidget);
        await tester.tap(compactClose);
        await tester.pumpAndSettle();
        expect(closedIdx, 1);

        // Switch active tab from 0 -> 2: animate smoothly without overflow,
        // then tab 2 shows its label and tab 0 hides its label.
        setLocalState(() => activeIndex = 2);
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();

        expect(find.text('Channel_02'), findsOneWidget);
        expect(find.text('Channel_00'), findsNothing);
      },
    );

    testWidgets('overflow scrolling works with many compact tabs', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(600, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tabs = _makeManyTabs(25);
      addTearDown(() {
        for (final t in tabs) {
          t.buffer.dispose();
        }
      });

      var activeIndex = 0;
      late void Function(VoidCallback) setLocalState;

      await tester.pumpWidget(
        _wrapTabBar(
          StatefulBuilder(
            builder: (context, setState) {
              setLocalState = setState;
              return ChannelTabBar(
                tabs: List<ChannelTabSession>.of(tabs),
                activeIndex: activeIndex,
                inactiveTabStyle: InactiveTabStyle.avatarOnly,
                twitchStatus: ConnectionStatus.connected,
                loggedInUser: 'tester',
                onSelectTab: (i) => setState(() => activeIndex = i),
                onCloseTab: (_) {},
                onAddChannel: () {},
                onOpenSettings: () {},
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pos = _tabBarScrollPosition(tester);
      expect(pos.maxScrollExtent, greaterThan(100.0));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey<String>('tab-scroll-right-opacity')),
            )
            .opacity,
        1.0,
      );

      // Switch to last tab -> auto-scrolls into view and shows its label.
      setLocalState(() => activeIndex = tabs.length - 1);
      await tester.pumpAndSettle();
      expect(pos.pixels, greaterThan(pos.maxScrollExtent - 80.0));
      expect(find.text('channel_24'), findsOneWidget);
    });

    test('AppSettings persists inactiveTabStyle in JSON', () {
      const defaults = AppSettings();
      expect(defaults.inactiveTabStyle, InactiveTabStyle.full);

      final compact = defaults.copyWith(
        inactiveTabStyle: InactiveTabStyle.avatarOnly,
      );
      final restored = AppSettings.fromJson(compact.toJson());
      expect(restored.inactiveTabStyle, InactiveTabStyle.avatarOnly);
    });
  });

  group('ChannelTabBar unread dot animation & account menu isolation', () {
    testWidgets(
      'opening account menu does not alter tab dot/close state and dot/x are mutually exclusive on hover',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(960, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final activeTab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          buffer: MessageBuffer(),
        );
        final unreadTab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'vlad1000x',
          buffer: MessageBuffer(),
        )..unreadMessages = 3;
        addTearDown(() {
          activeTab.buffer.dispose();
          unreadTab.buffer.dispose();
        });

        const account = AuthAccount(
          accessToken: 'tok',
          refreshToken: 'ref',
          clientId: 'cid',
          userId: '1',
          login: 'tester',
          displayName: 'Tester',
        );

        await tester.pumpWidget(
          _wrapTabBar(
            ChannelTabBar(
              tabs: <ChannelTabSession>[activeTab, unreadTab],
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: account.displayName,
              accounts: <AuthAccount>[account],
              activeAccount: account,
              onSelectTab: (_) {},
              onCloseTab: (_) {},
              onAddChannel: () {},
              onOpenSettings: () {},
              onSwitchAccount: (_) {},
              onAddAccount: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dotOpacityFinder = find.byKey(
          ValueKey<String>('tab-unread-dot-opacity-${unreadTab.id}'),
        );
        final closeOpacityFinder = find.byKey(
          ValueKey<String>('tab-close-opacity-${unreadTab.id}'),
        );
        final closeBtnFinder = find.byKey(
          ValueKey<String>('tab-close-${unreadTab.id}'),
        );
        final tabFinder = find.byKey(ValueKey<String>('tab-${unreadTab.id}'));

        // Unhovered inactive tab with unread messages: dot visible, close x hidden.
        expect(
          tester.widget<AnimatedOpacity>(dotOpacityFinder).opacity,
          1.0,
        );
        expect(
          tester.widget<AnimatedOpacity>(closeOpacityFinder).opacity,
          0.0,
        );
        expect(closeBtnFinder.hitTestable(), findsNothing);
        final widthBeforeHover = tester.getSize(tabFinder).width;

        // Open the header account menu -> tab state must remain completely unchanged.
        await tester.tap(
          find.byKey(const ValueKey<String>('header-account-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('account-switcher-menu')),
          findsOneWidget,
        );
        expect(
          tester.widget<AnimatedOpacity>(dotOpacityFinder).opacity,
          1.0,
        );
        expect(
          tester.widget<AnimatedOpacity>(closeOpacityFinder).opacity,
          0.0,
        );
        expect(tester.getSize(tabFinder).width, widthBeforeHover);

        // Dismiss the account menu.
        await tester.tapAt(const Offset(10, 500));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('account-switcher-menu')),
          findsNothing,
        );

        // Hover over the unread tab -> dot cross-fades out, close x cross-fades in, zero width jump.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(tabFinder));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getSize(tabFinder).width, widthBeforeHover);
        await tester.pumpAndSettle();

        expect(
          tester.widget<AnimatedOpacity>(dotOpacityFinder).opacity,
          0.0,
        );
        expect(
          tester.widget<AnimatedOpacity>(closeOpacityFinder).opacity,
          1.0,
        );
        expect(closeBtnFinder.hitTestable(), findsOneWidget);
        expect(tester.getSize(tabFinder).width, widthBeforeHover);

        // Move pointer away -> dot cross-fades back in, close x fades out.
        await mouse.moveTo(const Offset(10, 500));
        await tester.pumpAndSettle();
        expect(
          tester.widget<AnimatedOpacity>(dotOpacityFinder).opacity,
          1.0,
        );
        expect(
          tester.widget<AnimatedOpacity>(closeOpacityFinder).opacity,
          0.0,
        );
      },
    );

    testWidgets(
      'unread dot animates in/out respecting Full, Reduced, Off, and OS disableAnimations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final activeTab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          buffer: MessageBuffer(),
        );
        final otherTab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'vlad1000x',
          buffer: MessageBuffer(),
        );
        addTearDown(() {
          activeTab.buffer.dispose();
          otherTab.buffer.dispose();
        });

        Widget buildWith({
          required AnimationLevel level,
          bool osDisable = false,
        }) {
          final app = _wrapTabBar(
            ChannelTabBar(
              tabs: <ChannelTabSession>[activeTab, otherTab],
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: 'tester',
              onSelectTab: (_) {},
              onCloseTab: (_) {},
              onAddChannel: () {},
              onOpenSettings: () {},
            ),
            motionLevel: level,
          );
          if (!osDisable) return app;
          return MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: app,
          );
        }

        // Full mode: 175ms fade + scale.
        await tester.pumpWidget(buildWith(level: AnimationLevel.full));
        await tester.pumpAndSettle();
        final dotOp = find.byKey(
          ValueKey<String>('tab-unread-dot-opacity-${otherTab.id}'),
        );
        expect(tester.widget<AnimatedOpacity>(dotOp).opacity, 0.0);
        expect(
          tester.widget<AnimatedOpacity>(dotOp).duration,
          EchoChatMotion.indicator,
        );

        otherTab.unreadMessages = 1;
        await tester.pumpWidget(buildWith(level: AnimationLevel.full));
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.pumpAndSettle();
        expect(tester.widget<AnimatedOpacity>(dotOp).opacity, 1.0);

        // Off mode: Duration.zero.
        otherTab.unreadMessages = 0;
        await tester.pumpWidget(buildWith(level: AnimationLevel.off));
        await tester.pump();
        expect(tester.widget<AnimatedOpacity>(dotOp).duration, Duration.zero);
        expect(tester.widget<AnimatedOpacity>(dotOp).opacity, 0.0);

        // OS disableAnimations downgrades Full -> Reduced (150ms, no scale).
        otherTab.unreadMessages = 1;
        await tester.pumpWidget(
          buildWith(level: AnimationLevel.full, osDisable: true),
        );
        await tester.pump();
        expect(
          tester.widget<AnimatedOpacity>(dotOp).duration,
          EchoChatMotion.reducedIndicator,
        );
      },
    );
  });
}
