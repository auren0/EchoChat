import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/screens/home_screen.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/channel_header.dart';
import 'package:echochat/chat/widgets/emote_picker.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryStorage extends AppStorage {
  AppSettings saved = const AppSettings();

  @override
  Future<AppSettings> load() async => saved;

  @override
  Future<void> save(AppSettings settings) async {
    saved = settings;
  }
}

class _NoopTwitchIrcClient extends TwitchIrcClient {
  @override
  Future<void> connect() async {}

  @override
  void joinChannel(String channel) {}

  @override
  void partChannel(String channel) {}
}

void main() {
  testWidgets(
    'EmotePicker category chips scroll via mouse wheel, mouse drag, arrow buttons, and auto-scroll selected chip into view',
    (tester) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
      });

      const twitchEmote = ChatEmote(
        id: 't1',
        code: 'Kappa',
        url: 'memory://kappa',
        provider: EmoteProvider.twitch,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: EmotePicker(
                channelEmotes: const <ChatEmote>[],
                globalEmotes: const <ChatEmote>[twitchEmote],
                personalEmotes: const <ChatEmote>[],
                favorites: const <String>{},
                emoteCache: cache,
                emoteClock: clock,
                onSelectEmote: (_) {},
                onToggleFavorite: (_) {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollViewFinder = find.byKey(
        const ValueKey<String>('emote-chips-scroll'),
      );
      final scrollView = tester.widget<SingleChildScrollView>(scrollViewFinder);
      final ctrl = scrollView.controller!;
      expect(ctrl.position.maxScrollExtent, greaterThan(0));
      expect(ctrl.offset, 0);

      // 1. Vertical mouse wheel over chips converts to horizontal scroll.
      final chipsCenter = tester.getCenter(scrollViewFinder);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: chipsCenter);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: chipsCenter,
          scrollDelta: const Offset(0, 80),
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.offset, greaterThan(0));

      // 2. Mouse drag scrolls horizontally back toward 0.
      final offsetAfterWheel = ctrl.offset;
      final drag = await tester.startGesture(
        chipsCenter,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(ctrl.offset, lessThan(offsetAfterWheel));

      // 3. Clicking the right arrow scrolls toward the end so Twitch chip is reachable.
      await tester.tap(
        find.byKey(const ValueKey<String>('emote-chips-scroll-right')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('emote-chips-scroll-right')),
      );
      await tester.pumpAndSettle();
      expect(ctrl.offset, greaterThan(0));

      // 4. Selecting the Twitch chip selects it, shows Twitch emotes, and keeps it in view.
      await tester.tap(find.text('Twitch'));
      await tester.pumpAndSettle();
      final pickerRect = tester.getRect(scrollViewFinder);
      final twitchRect = tester.getRect(find.text('Twitch'));
      expect(twitchRect.left, greaterThanOrEqualTo(pickerRect.left));
      expect(twitchRect.right, lessThanOrEqualTo(pickerRect.right));
    },
  );

  test('closeEmotePickerOnOutsideClick defaults to false and persists via JSON', () {
    const defaults = AppSettings();
    expect(defaults.closeEmotePickerOnOutsideClick, isFalse);
    expect(
      AppSettings.fromJson(defaults.toJson()).closeEmotePickerOnOutsideClick,
      isFalse,
    );

    final enabled = defaults.copyWith(closeEmotePickerOnOutsideClick: true);
    expect(
      AppSettings.fromJson(enabled.toJson()).closeEmotePickerOnOutsideClick,
      isTrue,
    );
  });

  testWidgets(
    'Emote picker outside-click setting defaults OFF, closes outside when ON, and emoji button/Esc toggle it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemoryStorage();
      final container = ProviderContainer(
        overrides: [
          appStorageProvider.overrideWithValue(storage),
          twitchIrcClientProvider.overrideWith((ref) {
            final client = _NoopTwitchIrcClient();
            ref.onDispose(client.dispose);
            return client;
          }),
          emoteRegistryProvider.overrideWith((ref) {
            final reg = EmoteRegistry(enableNetwork: false);
            ref.onDispose(reg.dispose);
            return reg;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(chatSessionProvider.notifier).openChannel('forsen');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: EchoChatTheme.build(brightness: Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final emojiBtn = find.byTooltip('Emote picker (Ctrl+E)');
      expect(emojiBtn, findsOneWidget);

      // Default OFF: open picker, click outside on ChannelHeader -> stays open.
      await tester.tap(emojiBtn);
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsOneWidget);

      await tester.tap(find.byType(ChannelHeader));
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsOneWidget);

      // Esc still closes it.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsNothing);

      // Enable setting ON.
      container
          .read(settingsProvider.notifier)
          .setCloseEmotePickerOnOutsideClick(true);
      await tester.pumpAndSettle();

      // Open picker -> click inside picker -> stays open.
      await tester.tap(emojiBtn);
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsOneWidget);

      await tester.tap(find.text('Channel'));
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsOneWidget);

      // Click outside on ChannelHeader -> closes picker.
      await tester.tap(find.byType(ChannelHeader));
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsNothing);

      // Reopen picker -> clicking emoji button toggles it closed (not re-opened).
      await tester.tap(emojiBtn);
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsOneWidget);

      await tester.tap(emojiBtn);
      await tester.pumpAndSettle();
      expect(find.byType(EmotePicker), findsNothing);
    },
  );

  testWidgets('Settings -> Chat exposes close emote picker outside toggle', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _InMemoryStorage();
    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(storage),
        emoteRegistryProvider.overrideWith((ref) {
          final reg = EmoteRegistry(enableNetwork: false);
          ref.onDispose(reg.dispose);
          return reg;
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SettingsDialog(initialPage: SettingsPage.chat),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.text('Close emote picker when clicking outside');
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).closeEmotePickerOnOutsideClick,
      isTrue,
    );
  });
}
