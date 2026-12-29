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

        // Right arrow visible, left arrow hidden at offset 0.
        expect(
          find.byKey(const ValueKey<String>('tab-scroll-right')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('tab-scroll-left')),
          findsNothing,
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
          find.byKey(const ValueKey<String>('tab-scroll-left')),
          findsOneWidget,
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
}
