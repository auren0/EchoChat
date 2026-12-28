import 'dart:io';
import 'dart:typed_data';

import 'package:echochat/app.dart';
import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/add_channel_dialog.dart';
import 'package:echochat/chat/widgets/channel_header.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/chat_input_bar.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/core/storage/disk_cache.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:echochat/theme/system_accent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('resolveEchoChatLocale supports EN/RU/UK/LT and falls back to English', () {
    const supported = AppLocalizations.supportedLocales;
    expect(resolveEchoChatLocale(const Locale('en', 'US'), supported), const Locale('en'));
    expect(resolveEchoChatLocale(const Locale('ru', 'RU'), supported), const Locale('ru'));
    expect(resolveEchoChatLocale(const Locale('uk', 'UA'), supported), const Locale('uk'));
    expect(resolveEchoChatLocale(const Locale('lt', 'LT'), supported), const Locale('lt'));
    expect(resolveEchoChatLocale(const Locale('ja', 'JP'), supported), const Locale('en'));
    expect(resolveEchoChatLocale(null, supported), const Locale('en'));
  });

  test('SystemAccent parses Windows DWM ABGR and ARGB registry outputs', () {
    const abgrOut =
        'HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\DWM\r\n'
        '    AccentColor    REG_DWORD    0xff00b9ff\r\n';
    expect(
      SystemAccent.parseWindowsAbgrRegOutput(abgrOut),
      const Color(0xFFFFB900),
    );
    const argbOut = '    ColorizationColor    REG_DWORD    0xc4ffb900\r\n';
    expect(
      SystemAccent.parseWindowsArgbRegOutput(argbOut),
      const Color(0xFFFFB900),
    );
  });

  test('AppSettings defaults to System theme, System accent, and System locale & persists OLED', () {
    const defaults = AppSettings();
    expect(defaults.themeChoice, AppThemeChoice.system);
    expect(defaults.themeMode, ThemeMode.system);
    expect(defaults.useSystemAccent, isTrue);
    expect(defaults.localeCode, isNull);
    expect(defaults.fontSize, 14.0);

    final roundTrip = AppSettings.fromJson(defaults.toJson());
    expect(roundTrip.themeChoice, AppThemeChoice.system);
    expect(roundTrip.themeMode, ThemeMode.system);
    expect(roundTrip.useSystemAccent, isTrue);
    expect(roundTrip.localeCode, isNull);

    final oledSettings = defaults.copyWith(themeChoice: AppThemeChoice.oled);
    final oledRoundTrip = AppSettings.fromJson(oledSettings.toJson());
    expect(oledRoundTrip.themeChoice, AppThemeChoice.oled);
    expect(oledRoundTrip.themeMode, ThemeMode.dark);

    final oledTheme = EchoChatTheme.build(
      brightness: Brightness.dark,
      oled: true,
    );
    expect(oledTheme.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(oledTheme.colorScheme.surface, const Color(0xFF000000));
  });

  test('MessageBuffer detects >15 msg/s burst mode', () async {
    final buf = MessageBuffer(flushInterval: const Duration(milliseconds: 5));
    addTearDown(buf.dispose);
    expect(buf.isHighVelocityBurst, isFalse);

    for (var i = 0; i < 20; i++) {
      buf.enqueue(
        ChatMessage(
          id: 'm$i',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '1',
          username: 'u',
          displayName: 'u',
          rawText: 'hi',
          segments: const <MessageSegment>[TextSegment('hi')],
          timestamp: DateTime.now(),
        ),
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(buf.isHighVelocityBurst, isTrue);
  });

  testWidgets('ChatInputBar emoji IconButton and Send button share exact height', (
    tester,
  ) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      cache.dispose();
      clock.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(
          body: ChatInputBar(
            channelName: 'forsen',
            platform: ChatPlatform.twitch,
            isAuthenticated: true,
            availableEmotes: const <ChatEmote>[],
            recentUsers: const <String>[],
            emoteCache: cache,
            emoteClock: clock,
            onSend: (_) {},
            onToggleEmotePicker: () {},
            onRequestSignIn: () {},
          ),
        ),
      ),
    );

    final fieldRect = tester.getRect(find.byType(TextField));
    final borderBoxRect = tester.getRect(
      find
          .descendant(
            of: find.byType(InputDecorator),
            matching: find.byType(CustomPaint),
          )
          .first,
    );
    final emojiRect = tester.getRect(find.byType(IconButton));
    final sendRect = tester.getRect(find.widgetWithText(FilledButton, 'Send'));
    expect(fieldRect.height, EchoChatSizing.inputHeight);
    expect(borderBoxRect.height, EchoChatSizing.inputHeight);
    expect(emojiRect.height, EchoChatSizing.inputHeight);
    expect(sendRect.height, EchoChatSizing.inputHeight);
    expect(borderBoxRect.height, emojiRect.height);
    expect(borderBoxRect.height, sendRect.height);
    expect(borderBoxRect.top, closeTo(emojiRect.top, 0.5));
    expect(borderBoxRect.bottom, closeTo(emojiRect.bottom, 0.5));
    expect(emojiRect.center.dy, closeTo(sendRect.center.dy, 0.5));

    // Growing to multi-line (up to 4 lines) keeps buttons at 48px and bottom-aligned.
    await tester.enterText(
      find.byType(TextField),
      'line1\nline2\nline3\nline4',
    );
    await tester.pump();
    final grownFieldRect = tester.getRect(find.byType(TextField));
    final grownBorderRect = tester.getRect(
      find
          .descendant(
            of: find.byType(InputDecorator),
            matching: find.byType(CustomPaint),
          )
          .first,
    );
    final grownEmojiRect = tester.getRect(find.byType(IconButton));
    final grownSendRect = tester.getRect(
      find.widgetWithText(FilledButton, 'Send'),
    );
    expect(grownFieldRect.height, greaterThan(EchoChatSizing.inputHeight));
    expect(grownBorderRect.height, closeTo(grownFieldRect.height, 0.5));
    expect(grownEmojiRect.height, EchoChatSizing.inputHeight);
    expect(grownSendRect.height, EchoChatSizing.inputHeight);
    expect(grownBorderRect.bottom, closeTo(grownEmojiRect.bottom, 0.5));
    expect(grownBorderRect.bottom, closeTo(grownSendRect.bottom, 0.5));
  });

  testWidgets('ChannelHeader renders live status, viewers, title and category', (
    tester,
  ) async {
    final info = ChannelStreamInfo(
      login: 'caedrel',
      displayName: 'Caedrel',
      isLive: true,
      viewerCount: 42150,
      startedAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 15)),
      title: 'MSI Watchparty!',
      categoryName: 'League of Legends',
      fetchedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(
          body: ChannelHeader(
            channel: 'caedrel',
            platform: ChatPlatform.twitch,
            info: info,
          ),
        ),
      ),
    );

    expect(find.text('Caedrel'), findsOneWidget);
    expect(find.text('42.1k'), findsOneWidget);
    expect(find.text('MSI Watchparty!'), findsOneWidget);
    expect(find.text('League of Legends'), findsOneWidget);
  });

  testWidgets('SettingsDialog shows 7 pages, clean Account page, inline language chips & no zero-padding ListTiles', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          emoteRegistryProvider.overrideWith((ref) {
            final reg = EmoteRegistry(enableNetwork: false);
            ref.onDispose(reg.dispose);
            return reg;
          }),
        ],
        child: MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsDialog()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Account'), findsAtLeastNWidgets(1));
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Moderation'), findsOneWidget);
    expect(find.text('Filters & Banwords'), findsOneWidget);
    expect(find.text('Hotkeys'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Sign in with Twitch'), findsOneWidget);
    expect(find.text('Advanced (usually not needed)'), findsNothing);
    expect(find.text('Twitch Client ID (optional override)'), findsNothing);
    expect(find.text('Paste OAuth access token'), findsNothing);

    // Switch to Appearance page and verify inline language ChoiceChips (no DropdownButton popup).
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<String?>), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'English'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Русский'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Українська'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Lietuvių'), findsOneWidget);
    expect(find.text('Emote size'), findsOneWidget);

    // Permanent rule check: no ListTile uses contentPadding == EdgeInsets.zero.
    for (final widget in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(widget.contentPadding, isNot(EdgeInsets.zero));
      expect(widget.shape, isA<RoundedRectangleBorder>());
    }
  });

  test('AppStorage & DiskCache perform one-time migration from legacy Ripple data', () async {
    final tempRoot = await Directory.systemTemp.createTemp('echochat_mig_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final legacyState = File(
      '${tempRoot.path}${Platform.pathSeparator}ripple_state.json',
    );
    await legacyState.writeAsString(
      '{"localeCode":"uk","fontSize":16,"account":{"accessToken":"tok123","login":"auren","displayName":"Auren"}}',
    );
    final newState = File(
      '${tempRoot.path}${Platform.pathSeparator}echochat_state.json',
    );

    final storage = AppStorage(file: newState, legacyFiles: [legacyState]);
    final loaded = await storage.load();
    expect(loaded.localeCode, 'uk');
    expect(loaded.fontSize, 16.0);
    expect(loaded.account?.accessToken, 'tok123');
    expect(await newState.exists(), isTrue);

    final legacyCacheDir = Directory(
      '${tempRoot.path}${Platform.pathSeparator}ripple_emotes',
    );
    await legacyCacheDir.create(recursive: true);
    final newCacheDir = Directory(
      '${tempRoot.path}${Platform.pathSeparator}echochat_emotes',
    );
    final oldCache = DiskCache(directory: legacyCacheDir, legacyDirectories: const []);
    await oldCache.write('emote_key', Uint8List.fromList([1, 2, 3, 4]));

    final migratedCache = DiskCache(
      directory: newCacheDir,
      legacyDirectories: [legacyCacheDir],
    );
    final bytes = await migratedCache.read('emote_key');
    expect(bytes, equals(Uint8List.fromList([1, 2, 3, 4])));
  });

  test('Bundled Manrope TTF covers ё ї і є ґ ąčęėįšųūž and digits', () {
    final file = File('assets/fonts/Manrope/Manrope-Regular.ttf');
    expect(file.existsSync(), isTrue);
    final data = ByteData.sublistView(file.readAsBytesSync());
    final numTables = data.getUint16(4);
    int? cmapOffset;
    for (var i = 0; i < numTables; i++) {
      final off = 12 + i * 16;
      final tag = String.fromCharCodes([
        data.getUint8(off),
        data.getUint8(off + 1),
        data.getUint8(off + 2),
        data.getUint8(off + 3),
      ]);
      if (tag == 'cmap') {
        cmapOffset = data.getUint32(off + 8);
        break;
      }
    }
    expect(cmapOffset, isNotNull);
    final nSub = data.getUint16(cmapOffset! + 2);
    final codepoints = <int>{};
    for (var i = 0; i < nSub; i++) {
      final subOff = data.getUint32(cmapOffset + 4 + i * 8 + 4);
      final o = cmapOffset + subOff;
      final fmt = data.getUint16(o);
      if (fmt == 4) {
        final segCount = data.getUint16(o + 6) ~/ 2;
        final endBase = o + 14;
        final startBase = endBase + segCount * 2 + 2;
        for (var s = 0; s < segCount; s++) {
          final start = data.getUint16(startBase + s * 2);
          final end = data.getUint16(endBase + s * 2);
          if (start == 0xFFFF) continue;
          for (var c = start; c <= end; c++) {
            codepoints.add(c);
          }
        }
      } else if (fmt == 12) {
        final nGroups = data.getUint32(o + 12);
        for (var g = 0; g < nGroups; g++) {
          final gOff = o + 16 + g * 12;
          final start = data.getUint32(gOff);
          final end = data.getUint32(gOff + 4);
          for (var c = start; c <= end; c++) {
            codepoints.add(c);
          }
        }
      }
    }

    const requiredChars = 'ёїієґЁЇІЄҐąčęėįšųūžĄČĘĖĮŠŲŪŽ0123456789';
    for (final rune in requiredChars.runes) {
      expect(
        codepoints.contains(rune),
        isTrue,
        reason: 'Missing glyph U+${rune.toRadixString(16)} (${String.fromCharCode(rune)})',
      );
    }
  });

  testWidgets('Overflow smoke test: main screens render cleanly in EN/RU/UK/LT', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      cache.dispose();
      clock.dispose();
    });

    for (final locale in AppLocalizations.supportedLocales) {
      // 1. SettingsDialog (Dark + OLED)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            emoteRegistryProvider.overrideWith((ref) {
              final reg = EmoteRegistry(enableNetwork: false);
              ref.onDispose(reg.dispose);
              return reg;
            }),
          ],
          child: MaterialApp(
            locale: locale,
            theme: EchoChatTheme.build(brightness: Brightness.dark, oled: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: SettingsDialog()),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'Settings overflow in $locale');

      // 2. AddChannelDialog
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: AddChannelDialog()),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'AddChannel overflow in $locale');

      // 3. ChannelHeader + ChatInputBar
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          theme: EchoChatTheme.build(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                ChannelHeader(
                  channel: 'caedrel',
                  platform: ChatPlatform.twitch,
                  info: ChannelStreamInfo(
                    login: 'caedrel',
                    displayName: 'Caedrel',
                    isLive: true,
                    viewerCount: 42100,
                    title: 'MSI Watchparty!',
                    categoryName: 'League of Legends',
                    fetchedAt: DateTime(2026),
                  ),
                ),
                const Spacer(),
                ChatInputBar(
                  channelName: 'caedrel',
                  platform: ChatPlatform.twitch,
                  isAuthenticated: true,
                  availableEmotes: const <ChatEmote>[],
                  recentUsers: const <String>[],
                  emoteCache: cache,
                  emoteClock: clock,
                  onSend: (_) {},
                  onToggleEmotePicker: () {},
                  onRequestSignIn: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'Chat chrome overflow in $locale');
    }
  });

  testWidgets('ChannelTabBar renders round channel avatar and live ring/dot transition', (
    tester,
  ) async {
    final buf = MessageBuffer();
    addTearDown(buf.dispose);

    Widget buildBar({required bool isLive}) {
      return MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(
          body: ChannelTabBar(
            tabs: <ChannelTabSession>[
              ChannelTabSession(
                platform: ChatPlatform.twitch,
                channel: 'caedrel',
                buffer: buf,
              )..streamInfo = ChannelStreamInfo(
                  login: 'caedrel',
                  displayName: 'Caedrel',
                  isLive: isLive,
                  fetchedAt: DateTime(2026),
                ),
            ],
            activeIndex: 0,
            twitchStatus: ConnectionStatus.connected,
            loggedInUser: 'auren',
            onSelectTab: (_) {},
            onCloseTab: (_) {},
            onAddChannel: () {},
            onOpenSettings: () {},
            onOpenBenchmark: () {},
          ),
        ),
      );
    }

    await tester.pumpWidget(buildBar(isLive: false));
    expect(find.text('Caedrel'), findsOneWidget);
    final offlineOpacity = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('tab-live-dot')),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(offlineOpacity.opacity, 0.0);

    await tester.pumpWidget(buildBar(isLive: true));
    await tester.pumpAndSettle();
    final liveOpacity = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('tab-live-dot')),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(liveOpacity.opacity, 1.0);
  });
}
