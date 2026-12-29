import 'dart:io';

import 'package:echochat/app.dart';
import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/moderation.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/chat/widgets/chatter_list_panel.dart';
import 'package:echochat/chat/widgets/mod_log_dialog.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/motion/echochat_motion.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/core/storage/disk_cache.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(
  Widget child, {
  AnimationLevel level = AnimationLevel.full,
  bool disableAnimations = false,
  bool withProviderScope = true,
}) {
  final inner = EchoChatMotionScope(
    level: level,
    child: MediaQuery(
      data: MediaQueryData(
        size: const Size(1280, 800),
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(body: child),
      ),
    ),
  );
  return withProviderScope ? ProviderScope(child: inner) : inner;
}

ChannelTabSession _makeTab(String channel) => ChannelTabSession(
  platform: ChatPlatform.twitch,
  channel: channel,
  buffer: MessageBuffer(),
);

void main() {
  group('AnimationLevel setting & OS reduce-motion', () {
    test('AppSettings defaults to AnimationLevel.full and round-trips JSON', () {
      const defaults = AppSettings();
      expect(defaults.animationLevel, AnimationLevel.full);
      final encoded = defaults
          .copyWith(animationLevel: AnimationLevel.reduced)
          .toJson();
      final decoded = AppSettings.fromJson(encoded);
      expect(decoded.animationLevel, AnimationLevel.reduced);
    });

    testWidgets(
      'Off = no animation controllers running; Full = animations present',
      (tester) async {
        var revealed = false;
        late void Function(VoidCallback) setLocalState;

        Widget buildHarness(AnimationLevel level) {
          return _wrapApp(
            level: level,
            StatefulBuilder(
              builder: (context, setState) {
                setLocalState = setState;
                return Column(
                  children: <Widget>[
                    EchoChatAnimatedReveal(
                      visible: revealed,
                      child: const Text('Banner Content'),
                    ),
                    EchoChatSpinningIcon(
                      icon: FluentIcons.arrow_clockwise_20_regular,
                      spinning: revealed,
                    ),
                    const EchoChatShimmerBox(width: 80, height: 14),
                  ],
                );
              },
            ),
          );
        }

        // 1. AnimationLevel.off: zero controllers/frames scheduled even while active.
        await tester.pumpWidget(buildHarness(AnimationLevel.off));
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);

        setLocalState(() => revealed = true);
        await tester.pump();
        expect(find.text('Banner Content'), findsOneWidget);
        // No running AnimationController or scheduled frame when Off.
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(find.byType(AnimatedSwitcher), findsNothing);
        expect(find.byType(AnimatedSize), findsNothing);

        // 2. AnimationLevel.full: animations are present and actively animating.
        revealed = false;
        await tester.pumpWidget(buildHarness(AnimationLevel.full));
        await tester.pump();
        expect(find.byType(AnimatedSwitcher), findsOneWidget);
        expect(find.byType(AnimatedSize), findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isTrue); // shimmer running

        setLocalState(() => revealed = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.byType(FadeTransition), findsWidgets);
        expect(find.byType(SlideTransition), findsWidgets);

        // Unmount cleanly without leaks.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets('OS disableAnimations forces Full to Reduced', (tester) async {
      late EchoChatMotionData captured;
      await tester.pumpWidget(
        _wrapApp(
          disableAnimations: true,
          Builder(
            builder: (context) {
              captured = EchoChatMotion.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(captured.level, AnimationLevel.reduced);
      expect(captured.isReduced, isTrue);
      expect(captured.isFull, isFalse);
    });

    testWidgets(
      'Settings -> Appearance renders Animations ChoiceChips and updates provider',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final tmpDir = Directory.systemTemp.createTempSync('echochat_anim_');
        addTearDown(() => tmpDir.deleteSync(recursive: true));
        final storage = AppStorage(
          file: File('${tmpDir.path}${Platform.pathSeparator}state.json'),
        );
        final container = ProviderContainer(
          overrides: [appStorageProvider.overrideWithValue(storage)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EchoChatApp(
              home: Scaffold(
                body: SettingsDialog(initialPage: SettingsPage.appearance),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Animations'), findsOneWidget);
        expect(find.text('Full'), findsAtLeastNWidgets(1));
        expect(find.text('Reduced'), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);

        await tester.ensureVisible(find.text('Off'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Off'));
        await tester.pumpAndSettle();

        expect(
          container.read(settingsProvider).animationLevel,
          AnimationLevel.off,
        );
        expect(container.read(animationLevelProvider), AnimationLevel.off);
      },
    );
  });

  group('SnackBar enter/exit animations', () {
    testWidgets('EchoChatMotion.showToast animates enter and exit smoothly', (
      tester,
    ) async {
      late BuildContext hostCtx;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) {
              hostCtx = context;
              return const Center(child: Text('Host'));
            },
          ),
        ),
      );

      final controller = EchoChatMotion.showToast(
        hostCtx,
        'Saved changes',
        duration: const Duration(seconds: 2),
      );
      expect(controller, isNotNull);

      await tester.pump();
      // Mid-enter animation frame: SnackBar is present and animating in.
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('Saved changes'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Saved changes'), findsOneWidget);

      // Dismiss and verify exit completes cleanly.
      controller!.close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(find.text('Saved changes'), findsNothing);
    });

    testWidgets('EchoChatMotion.showToast in Off mode skips animation', (
      tester,
    ) async {
      late BuildContext hostCtx;
      await tester.pumpWidget(
        _wrapApp(
          level: AnimationLevel.off,
          Builder(
            builder: (context) {
              hostCtx = context;
              return const Center(child: Text('Host'));
            },
          ),
        ),
      );

      EchoChatMotion.showToast(hostCtx, 'Instant toast');
      await tester.pump();
      expect(find.text('Instant toast'), findsOneWidget);
    });
  });

  group('Channel tab add/remove animations', () {
    testWidgets(
      'ChannelTabBar animates tab add (SizeTransition+Fade) and remove (exiting ghost)',
      (tester) async {
        final tabs = <ChannelTabSession>[_makeTab('forsen')];
        late void Function(VoidCallback) setLocalState;

        await tester.pumpWidget(
          _wrapApp(
            StatefulBuilder(
              builder: (context, setState) {
                setLocalState = setState;
                return ChannelTabBar(
                  tabs: List<ChannelTabSession>.of(tabs),
                  activeIndex: 0,
                  twitchStatus: ConnectionStatus.connected,
                  loggedInUser: 'tester',
                  onSelectTab: (_) {},
                  onCloseTab: (_) {},
                  onAddChannel: () {},
                  onOpenSettings: () {},
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('forsen'), findsOneWidget);

        // Add a second tab -> enters with SizeTransition + FadeTransition.
        setLocalState(() => tabs.add(_makeTab('xqc')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.text('xqc'), findsOneWidget);
        expect(find.byType(SizeTransition), findsOneWidget);

        await tester.pumpAndSettle();
        // Settled tab disposes its entrance controller.
        expect(find.byType(SizeTransition), findsNothing);

        // Remove the second tab -> exiting ghost animates out then disappears.
        setLocalState(tabs.removeLast);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(SizeTransition), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.text('xqc'), findsNothing);
        expect(find.byType(SizeTransition), findsNothing);
      },
    );
  });

  group('Settings page switch animation', () {
    testWidgets(
      'SettingsDialog selects sidebar tile instantly with filled background and cross-fades content in Full mode',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(const SettingsDialog()),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedPositioned), findsNothing);

        final accountTileBefore = tester.widget<ListTile>(
          find.ancestor(
            of: find.text('Account'),
            matching: find.byType(ListTile),
          ),
        );
        expect(accountTileBefore.selected, isTrue);
        expect(accountTileBefore.selectedTileColor, isNotNull);
        expect(accountTileBefore.selectedTileColor, isNot(Colors.transparent));

        await tester.tap(find.text('Appearance'));
        await tester.pump();

        final appearanceTileAfter = tester.widget<ListTile>(
          find.ancestor(
            of: find.text('Appearance'),
            matching: find.byType(ListTile),
          ),
        );
        expect(appearanceTileAfter.selected, isTrue);
        expect(appearanceTileAfter.selectedTileColor, isNotNull);
        expect(
          appearanceTileAfter.selectedTileColor,
          isNot(Colors.transparent),
        );

        await tester.pumpAndSettle();
        expect(find.text('Animations'), findsOneWidget);
      },
    );
  });

  group('Mod/broadcaster ban error & ModLogDialog', () {
    test(
      'TwitchHelixService.friendlyModError maps Twitch 400 mod/broadcaster message',
      () {
        final l10n = lookupAppLocalizations(const Locale('en'));
        const raw =
            'The user specified in the user_id field may not be banned/timed out';
        expect(
          TwitchHelixService.isCannotBanModOrBroadcasterError(raw),
          isTrue,
        );
        expect(
          TwitchHelixService.friendlyModError(raw, l10n),
          "You can't ban or time out a moderator or the broadcaster",
        );

        final ru = lookupAppLocalizations(const Locale('ru'));
        expect(
          TwitchHelixService.friendlyModError(raw, ru),
          'Нельзя забанить или выдать таймаут модератору или стримеру',
        );
      },
    );

    testWidgets(
      'ModLogDialog marks failed ban with FAILED badge and animates Clear all',
      (tester) async {
        final container = ProviderContainer();

        container.read(chatSessionProvider.notifier).recordModLog(
          ModLogEntry(
            id: 'mod_fail_1',
            timestamp: DateTime(2026, 1, 1, 12),
            channel: 'forsen',
            broadcasterId: '123',
            action: 'ban',
            targetUser: 'channelmod',
            ok: false,
            detail:
                "You can't ban or time out a moderator or the broadcaster",
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _wrapApp(
              const ModLogDialog(),
              withProviderScope: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('FAILED'), findsOneWidget);
        expect(
          find.textContaining(
            "You can't ban or time out a moderator or the broadcaster",
          ),
          findsOneWidget,
        );
        expect(
          find.byIcon(FluentIcons.error_circle_20_regular),
          findsOneWidget,
        );

        await tester.tap(find.text('Clear'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('FAILED'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(seconds: 11));
      },
    );
  });

  group('Animation controller leak check', () {
    testWidgets(
      'Repeatedly toggling animated widgets & live chat settings disposes cleanly',
      (tester) async {
        final buffer = MessageBuffer();
        buffer.enqueue(
          ChatMessage(
            id: 'm1',
            platform: ChatPlatform.twitch,
            channel: 'forsen',
            userId: '1',
            username: 'alice',
            displayName: 'Alice',
            rawText: 'hello world',
            segments: const <MessageSegment>[TextSegment('hello world')],
            timestamp: DateTime(2026, 1, 1, 12),
          ),
        );
        final emoteCache = EmoteCache(diskCache: DiskCache());
        final emoteClock = SharedEmoteClock();
        addTearDown(() {
          emoteCache.dispose();
          emoteClock.dispose();
        });

        var drawerOpen = true;
        var spinning = true;
        var fontSize = 14.0;
        var showTimestamps = true;
        late void Function(VoidCallback) setLocalState;

        await tester.pumpWidget(
          _wrapApp(
            StatefulBuilder(
              builder: (context, setState) {
                setLocalState = setState;
                return Row(
                  children: <Widget>[
                    Expanded(
                      child: ChatView(
                        buffer: buffer,
                        emoteCache: emoteCache,
                        emoteClock: emoteClock,
                        fontSize: fontSize,
                        showTimestamps: showTimestamps,
                      ),
                    ),
                    EchoChatSpinningIcon(
                      icon: FluentIcons.arrow_clockwise_20_regular,
                      spinning: spinning,
                    ),
                    if (drawerOpen)
                      ChatterListDrawer(
                        open: drawerOpen,
                        onDismissed: () {},
                        child: const SizedBox(width: 200),
                      ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Toggle live chat settings mid-flight and toggle drawer/spinner.
        setLocalState(() {
          fontSize = 16.0;
          showTimestamps = false;
          spinning = false;
          drawerOpen = false;
        });
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        // Unmount everything — Flutter test framework asserts zero leaked tickers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  });
}
