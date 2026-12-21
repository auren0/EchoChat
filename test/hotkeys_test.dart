import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/channel_header.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/chat_input_bar.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/hotkeys/echochat_hotkeys.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryAppStorage extends AppStorage {
  AppSettings saved = const AppSettings();

  @override
  Future<AppSettings> load() async => saved;

  @override
  Future<void> save(AppSettings settings) async {
    saved = settings;
  }
}

void main() {
  test('HotkeyBindings persists via AppSettings JSON, validates, and detects conflicts', () {
    final custom = HotkeyBinding.fromKey(LogicalKeyboardKey.keyP, alt: true);
    expect(custom.formatted, 'Alt+P');
    expect(custom.validate(), HotkeyValidationStatus.valid);

    final bareA = HotkeyBinding.fromKey(LogicalKeyboardKey.keyA);
    expect(bareA.validate(), HotkeyValidationStatus.requiresModifier);

    final ctrlC = HotkeyBinding.fromKey(LogicalKeyboardKey.keyC, control: true);
    expect(ctrlC.validate(), HotkeyValidationStatus.reservedTextShortcut);

    final f2 = HotkeyBinding.fromKey(LogicalKeyboardKey.f2);
    expect(f2.validate(), HotkeyValidationStatus.valid);

    var bindings = const HotkeyBindings();
    bindings = bindings.withBinding(HotkeyAction.emotePicker, custom);
    expect(bindings.bindingFor(HotkeyAction.emotePicker), custom);
    expect(bindings.isCustom(HotkeyAction.emotePicker), isTrue);
    expect(
      bindings.findConflict(HotkeyAction.searchChat, custom),
      HotkeyAction.emotePicker,
    );
    expect(
      bindings.findConflict(HotkeyAction.emotePicker, custom),
      isNull,
    );

    final settings = const AppSettings().copyWith(hotkeys: bindings);
    final roundTrip = AppSettings.fromJson(settings.toJson());
    expect(roundTrip.hotkeys.bindingFor(HotkeyAction.emotePicker), custom);
    expect(
      roundTrip.hotkeys.bindingFor(HotkeyAction.newChannel),
      EchoChatHotkeys.defaultBinding(HotkeyAction.newChannel),
    );

    expect(
      EchoChatHotkeys.formatTooltip('Join channel (Ctrl+T)', custom),
      'Join channel (Alt+P)',
    );
    expect(
      EchoChatHotkeys.formatTooltip('Emote picker', custom),
      'Emote picker (Alt+P)',
    );
  });

  testWidgets(
    'Settings -> Hotkeys rebinds, detects conflicts, blocks unsafe keys, resets single and resets all',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemoryAppStorage();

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
              body: SettingsDialog(initialPage: SettingsPage.hotkeys),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Click "Join a new channel" row to start recording, then press Alt+N.
      final newChanRow = find.byKey(
        const ValueKey<String>('hotkey-row-newChannel'),
      );
      await tester.tap(newChanRow);
      await tester.pump();
      expect(find.text('Press keys…'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      final expectedAltN = HotkeyBinding.fromKey(
        LogicalKeyboardKey.keyN,
        alt: true,
      );
      expect(
        container.read(settingsProvider).hotkeys.bindingFor(HotkeyAction.newChannel),
        expectedAltN,
      );

      // 2. Conflict detection: try binding "Close current tab" to Alt+N.
      final closeTabRow = find.byKey(
        const ValueKey<String>('hotkey-row-closeTab'),
      );
      await tester.tap(closeTabRow);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('hotkey-error-banner')),
        findsOneWidget,
      );
      expect(
        container.read(settingsProvider).hotkeys.bindingFor(HotkeyAction.closeTab),
        EchoChatHotkeys.defaultBinding(HotkeyAction.closeTab),
      );

      // 3. Reject bare printable key ('a') while still recording.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('hotkey-error-banner')),
        findsOneWidget,
      );

      // 4. Reject reserved text-editing shortcut Ctrl+C.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('hotkey-error-banner')),
        findsOneWidget,
      );

      // 5. Bind "Close current tab" cleanly to Alt+Q.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('hotkey-error-banner')),
        findsNothing,
      );
      expect(
        container.read(settingsProvider).hotkeys.bindingFor(HotkeyAction.closeTab),
        HotkeyBinding.fromKey(LogicalKeyboardKey.keyQ, alt: true),
      );

      // 6. Per-action reset on newChannel restores Ctrl+T while keeping closeTab custom.
      await tester.tap(
        find.byKey(const ValueKey<String>('hotkey-reset-newChannel')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).hotkeys.isCustom(HotkeyAction.newChannel),
        isFalse,
      );
      expect(
        container.read(settingsProvider).hotkeys.isCustom(HotkeyAction.closeTab),
        isTrue,
      );

      // 7. Reset all restores every shortcut.
      await tester.tap(find.byKey(const ValueKey<String>('hotkey-reset-all')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).hotkeys.hasAnyCustom, isFalse);
      expect(storage.saved.hotkeys.hasAnyCustom, isFalse);
    },
  );

  testWidgets('Tooltips reflect custom hotkey bindings', (tester) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      cache.dispose();
      clock.dispose();
    });

    final hotkeys = const HotkeyBindings()
        .withBinding(
          HotkeyAction.newChannel,
          HotkeyBinding.fromKey(LogicalKeyboardKey.keyN, alt: true),
        )
        .withBinding(
          HotkeyAction.chatterList,
          HotkeyBinding.fromKey(LogicalKeyboardKey.keyU, alt: true),
        )
        .withBinding(
          HotkeyAction.emotePicker,
          HotkeyBinding.fromKey(LogicalKeyboardKey.keyP, alt: true),
        );

    await tester.pumpWidget(
      MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: <Widget>[
              ChannelTabBar(
                tabs: const <ChannelTabSession>[],
                activeIndex: 0,
                twitchStatus: ConnectionStatus.disconnected,
                loggedInUser: null,
                hotkeys: hotkeys,
                onSelectTab: (_) {},
                onCloseTab: (_) {},
                onAddChannel: () {},
                onOpenSettings: () {},
                onOpenBenchmark: () {},
              ),
              ChannelHeader(
                channel: 'forsen',
                platform: ChatPlatform.twitch,
                hotkeys: hotkeys,
                onToggleChatterList: () {},
              ),
              ChatInputBar(
                channelName: 'forsen',
                platform: ChatPlatform.twitch,
                isAuthenticated: true,
                availableEmotes: const <ChatEmote>[],
                recentUsers: const <String>[],
                emoteCache: cache,
                emoteClock: clock,
                hotkeys: hotkeys,
                onSend: (_) {},
                onToggleEmotePicker: () {},
                onRequestSignIn: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Join channel (Alt+N)'), findsOneWidget);
    expect(find.byTooltip('Chatter list (Alt+U)'), findsOneWidget);
    expect(find.byTooltip('Emote picker (Alt+P)'), findsOneWidget);
  });
}
