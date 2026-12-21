import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ripple/app.dart';
import 'package:ripple/chat/models/chat_message.dart';
import 'package:ripple/chat/models/emote.dart';
import 'package:ripple/chat/services/emote_registry.dart';
import 'package:ripple/chat/services/twitch_helix_service.dart';
import 'package:ripple/chat/state/message_buffer.dart';
import 'package:ripple/chat/state/ripple_providers.dart';
import 'package:ripple/chat/widgets/channel_header.dart';
import 'package:ripple/chat/widgets/chat_input_bar.dart';
import 'package:ripple/chat/widgets/settings_dialog.dart';
import 'package:ripple/core/emote_engine/emote_cache.dart';
import 'package:ripple/core/emote_engine/shared_emote_clock.dart';
import 'package:ripple/core/storage/app_storage.dart';
import 'package:ripple/l10n/l10n.dart';
import 'package:ripple/theme/ripple_theme.dart';
import 'package:ripple/theme/system_accent.dart';

void main() {
  test('resolveRippleLocale supports EN/RU/UK/LT and falls back to English', () {
    const supported = AppLocalizations.supportedLocales;
    expect(resolveRippleLocale(const Locale('en', 'US'), supported), const Locale('en'));
    expect(resolveRippleLocale(const Locale('ru', 'RU'), supported), const Locale('ru'));
    expect(resolveRippleLocale(const Locale('uk', 'UA'), supported), const Locale('uk'));
    expect(resolveRippleLocale(const Locale('lt', 'LT'), supported), const Locale('lt'));
    expect(resolveRippleLocale(const Locale('ja', 'JP'), supported), const Locale('en'));
    expect(resolveRippleLocale(null, supported), const Locale('en'));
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

  test('AppSettings defaults to System theme, System accent, and System locale', () {
    const defaults = AppSettings();
    expect(defaults.themeMode, ThemeMode.system);
    expect(defaults.useSystemAccent, isTrue);
    expect(defaults.localeCode, isNull);
    expect(defaults.fontSize, 14.0);

    final roundTrip = AppSettings.fromJson(defaults.toJson());
    expect(roundTrip.themeMode, ThemeMode.system);
    expect(roundTrip.useSystemAccent, isTrue);
    expect(roundTrip.localeCode, isNull);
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
        theme: RippleTheme.build(brightness: Brightness.dark),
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

    final emojiRect = tester.getRect(find.byType(IconButton));
    final sendRect = tester.getRect(find.widgetWithText(FilledButton, 'Send'));
    expect(emojiRect.height, RippleSizing.controlHeight);
    expect(sendRect.height, RippleSizing.controlHeight);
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
        theme: RippleTheme.build(brightness: Brightness.dark),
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

  testWidgets('SettingsDialog shows 4 section cards, collapsed Advanced & no zero-padding ListTiles', (
    tester,
  ) async {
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
          theme: RippleTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsDialog()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Sign in with Twitch'), findsOneWidget);
    expect(find.text('Advanced'), findsOneWidget);
    // Client ID field is hidden until Advanced is expanded.
    expect(find.text('Twitch Client ID (optional override)'), findsNothing);

    // Permanent rule check: no ListTile uses contentPadding == EdgeInsets.zero.
    for (final widget in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(widget.contentPadding, isNot(EdgeInsets.zero));
      expect(widget.shape, isA<RoundedRectangleBorder>());
    }
  });
}
