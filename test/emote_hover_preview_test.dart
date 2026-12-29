import 'package:echochat/chat/models/badge.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/spike/synthetic_gif.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/chat/widgets/emote_picker.dart';
import 'package:echochat/chat/widgets/user_card_dialog.dart';
import 'package:echochat/core/emote_engine/animated_emote_widget.dart';
import 'package:echochat/core/emote_engine/decoded_emote.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/motion/echochat_motion.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<DecodedEmote> _makeDecoded(WidgetTester tester, String key) async {
  final decoded = await tester.runAsync(() async {
    final bytes = generateAnimatedGif(
      paletteRgb: const <int>[
        0x91, 0x46, 0xFF, 0xFF, 0x5E, 0x7E, 0xFF, 0xB7, 0x03, 0x4C, 0xC9, 0xF0,
      ],
    );
    return DecodedEmote.decodeBytes(key: key, bytes: bytes);
  });
  return decoded!;
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    theme: EchoChatTheme.build(brightness: Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  test('AppSettings persists emote hover preview settings', () {
    const defaults = AppSettings();
    expect(defaults.emoteHoverPreview, isTrue);
    expect(defaults.emotePreviewSize, EmotePreviewSize.medium);
    expect(defaults.emotePreviewDelay, EmotePreviewDelay.short);

    final custom = defaults.copyWith(
      emoteHoverPreview: false,
      emotePreviewSize: EmotePreviewSize.large,
      emotePreviewDelay: EmotePreviewDelay.normal,
    );
    final roundTrip = AppSettings.fromJson(custom.toJson());
    expect(roundTrip.emoteHoverPreview, isFalse);
    expect(roundTrip.emotePreviewSize, EmotePreviewSize.large);
    expect(roundTrip.emotePreviewDelay, EmotePreviewDelay.normal);
  });

  testWidgets('Setting off shows no emote hover preview', (tester) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    final buffer = MessageBuffer();
    addTearDown(() {
      buffer.dispose();
      cache.dispose();
      clock.dispose();
    });

    const emote = ChatEmote(
      id: '7tv_off',
      code: 'catJAM',
      url: 'memory://7tv_off',
      provider: EmoteProvider.sevenTv,
      animated: true,
      author: 'coolAuthor',
    );
    cache.putDecoded(emote.cacheKey, await _makeDecoded(tester, emote.cacheKey));

    buffer.addAllImmediate(<ChatMessage>[
      ChatMessage(
        id: 'm1',
        platform: ChatPlatform.twitch,
        channel: 'test',
        userId: '1',
        username: 'alice',
        displayName: 'Alice',
        rawText: 'catJAM',
        segments: const <MessageSegment>[EmoteSegment(emote: emote)],
        timestamp: DateTime(2026, 1, 1, 12),
      ),
    ]);

    await tester.pumpWidget(
      _wrapApp(
        ChatView(
          buffer: buffer,
          emoteCache: cache,
          emoteClock: clock,
          emoteHoverPreview: false,
          emotePreviewDelay: EmotePreviewDelay.instant,
        ),
      ),
    );
    await tester.pump();

    final emoteCenter = tester.getCenter(find.byType(AnimatedEmoteWidget));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(emoteCenter);
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsNothing,
    );
  });

  testWidgets(
    'Delay is respected, metadata is shown, and no overlay leaks after leaving',
    (tester) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final buffer = MessageBuffer();
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      const sevenTvEmote = ChatEmote(
        id: '7tv_1',
        code: 'Pepega',
        url: 'memory://7tv_1',
        provider: EmoteProvider.sevenTv,
        animated: true,
        author: 'PepeCreator',
      );
      const bttvGlobal = ChatEmote(
        id: 'bttv_1',
        code: 'KEKW',
        url: 'memory://bttv_1',
        provider: EmoteProvider.bttv,
        scope: EmoteScope.global,
      );
      const ffzPersonal = ChatEmote(
        id: 'ffz_1',
        code: 'LULW',
        url: 'memory://ffz_1',
        provider: EmoteProvider.ffz,
        scope: EmoteScope.personal,
        author: 'FfzOwner',
      );
      const twitchUnknown = ChatEmote(
        id: 'tw_1',
        code: 'Kappa',
        url: 'memory://tw_1',
        provider: EmoteProvider.twitch,
        scope: EmoteScope.global,
        hasExplicitScope: false,
      );

      for (final e in const <ChatEmote>[
        sevenTvEmote,
        bttvGlobal,
        ffzPersonal,
        twitchUnknown,
      ]) {
        cache.putDecoded(e.cacheKey, await _makeDecoded(tester, e.cacheKey));
      }

      buffer.addAllImmediate(<ChatMessage>[
        ChatMessage(
          id: 'm1',
          platform: ChatPlatform.twitch,
          channel: 'test',
          userId: '1',
          username: 'alice',
          displayName: 'Alice',
          rawText: 'Pepega KEKW LULW Kappa',
          segments: const <MessageSegment>[
            EmoteSegment(emote: sevenTvEmote),
            TextSegment(' '),
            EmoteSegment(emote: bttvGlobal),
            TextSegment(' '),
            EmoteSegment(emote: ffzPersonal),
            TextSegment(' '),
            EmoteSegment(emote: twitchUnknown),
          ],
          timestamp: DateTime(2026, 1, 1, 12),
        ),
      ]);

      await tester.pumpWidget(
        _wrapApp(
          ChatView(
            buffer: buffer,
            emoteCache: cache,
            emoteClock: clock,
            pauseMode: ChatPauseMode.onlyWhenScrolledUp,
          ),
        ),
      );
      await tester.pump();

      final emotes = find.byType(AnimatedEmoteWidget);
      expect(emotes, findsNWidgets(4));
      final centers = <Offset>[
        for (var i = 0; i < 4; i++) tester.getCenter(emotes.at(i)),
      ];

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      // Hover first emote (Channel 7TV with author).
      await gesture.moveTo(centers[0]);
      await tester.pump(const Duration(milliseconds: 100));
      // Delay (250ms) has not elapsed yet.
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsNothing,
      );

      // Advance past 250ms delay.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 150));

      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsOneWidget,
      );
      expect(find.text('Pepega'), findsOneWidget);
      expect(find.text('Channel 7TV Emote'), findsOneWidget);
      expect(find.text('By: PepeCreator'), findsOneWidget);

      // Move to second emote (Global BTTV, no author).
      await gesture.moveTo(centers[1]);
      await tester.pump();
      expect(find.text('KEKW'), findsOneWidget);
      expect(find.text('Global BTTV Emote'), findsOneWidget);
      expect(find.textContaining('By:'), findsNothing);

      // Move to third emote (Personal FFZ with author).
      await gesture.moveTo(centers[2]);
      await tester.pump();
      expect(find.text('LULW'), findsOneWidget);
      expect(find.text('Personal FFZ Emote'), findsOneWidget);
      expect(find.text('By: FfzOwner'), findsOneWidget);

      // Move to fourth emote (Twitch unknown scope, no author).
      await gesture.moveTo(centers[3]);
      await tester.pump();
      expect(find.text('Kappa'), findsOneWidget);
      expect(find.text('Twitch Emote'), findsOneWidget);
      expect(find.textContaining('By:'), findsNothing);

      // Leave the chat area -> preview fades out and overlay entry is removed.
      await gesture.moveTo(const Offset(1, 1));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsNothing,
      );
    },
  );

  testWidgets('Zero-width stacked emote preview shows hovered overlay', (
    tester,
  ) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    final buffer = MessageBuffer();
    addTearDown(() {
      buffer.dispose();
      cache.dispose();
      clock.dispose();
    });

    const baseEmote = ChatEmote(
      id: 'base_1',
      code: 'peepoHappy',
      url: 'memory://base_1',
      provider: EmoteProvider.sevenTv,
      author: 'BaseAuthor',
    );
    const hatOverlay = ChatEmote(
      id: 'hat_1',
      code: 'SantaHat',
      url: 'memory://hat_1',
      provider: EmoteProvider.sevenTv,
      scope: EmoteScope.global,
      zeroWidth: true,
      author: 'HatAuthor',
    );

    cache.putDecoded(baseEmote.cacheKey, await _makeDecoded(tester, baseEmote.cacheKey));
    cache.putDecoded(
      hatOverlay.cacheKey,
      await _makeDecoded(tester, hatOverlay.cacheKey),
    );

    buffer.addAllImmediate(<ChatMessage>[
      ChatMessage(
        id: 'm_zw',
        platform: ChatPlatform.twitch,
        channel: 'test',
        userId: '1',
        username: 'alice',
        displayName: 'Alice',
        rawText: 'peepoHappy SantaHat',
        segments: const <MessageSegment>[
          EmoteSegment(emote: baseEmote, overlays: <ChatEmote>[hatOverlay]),
        ],
        timestamp: DateTime(2026, 1, 1, 12),
      ),
    ]);

    await tester.pumpWidget(
      _wrapApp(
        ChatView(
          buffer: buffer,
          emoteCache: cache,
          emoteClock: clock,
          emotePreviewDelay: EmotePreviewDelay.instant,
        ),
      ),
    );
    await tester.pump();

    final emoteFinder = find.byType(AnimatedEmoteWidget);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    // Center hits the stacked zero-width overlay.
    await gesture.moveTo(tester.getCenter(emoteFinder));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('SantaHat'), findsOneWidget);
    expect(find.text('Global 7TV Emote'), findsOneWidget);
    expect(find.text('By: HatAuthor'), findsOneWidget);
  });

  testWidgets('Badge hover shows badge tooltip and cleans up on leave', (
    tester,
  ) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    final buffer = MessageBuffer();
    addTearDown(() {
      buffer.dispose();
      cache.dispose();
      clock.dispose();
    });

    const badge = ChatBadge(
      key: 'broadcaster/1',
      title: 'Broadcaster',
      description: 'Channel owner',
      url: 'memory://badge_broadcaster',
    );
    cache.putDecoded(badge.cacheKey, await _makeDecoded(tester, badge.cacheKey));

    buffer.addAllImmediate(<ChatMessage>[
      ChatMessage(
        id: 'm_b',
        platform: ChatPlatform.twitch,
        channel: 'test',
        userId: '1',
        username: 'streamer',
        displayName: 'Streamer',
        rawText: 'hello',
        segments: const <MessageSegment>[TextSegment('hello')],
        badges: const <ChatBadge>[badge],
        timestamp: DateTime(2026, 1, 1, 12),
      ),
    ]);

    await tester.pumpWidget(
      _wrapApp(
        ChatView(
          buffer: buffer,
          emoteCache: cache,
          emoteClock: clock,
          emotePreviewDelay: EmotePreviewDelay.instant,
        ),
      ),
    );
    await tester.pump();

    final badgeFinder = find.byType(AnimatedEmoteWidget);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(tester.getCenter(badgeFinder));
    await tester.pump(const Duration(milliseconds: 150));

    expect(
      find.byKey(const ValueKey<String>('badge-hover-tooltip-card')),
      findsOneWidget,
    );
    expect(find.text('Broadcaster'), findsOneWidget);
    expect(find.text('Channel owner'), findsOneWidget);

    await gesture.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byKey(const ValueKey<String>('badge-hover-tooltip-card')),
      findsNothing,
    );
  });

  testWidgets('Preview hides immediately during pointer down / selection drag', (
    tester,
  ) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    final buffer = MessageBuffer();
    addTearDown(() {
      buffer.dispose();
      cache.dispose();
      clock.dispose();
    });

    const emote = ChatEmote(
      id: 'drag_1',
      code: 'PogU',
      url: 'memory://drag_1',
      provider: EmoteProvider.sevenTv,
    );
    cache.putDecoded(emote.cacheKey, await _makeDecoded(tester, emote.cacheKey));

    buffer.addAllImmediate(<ChatMessage>[
      ChatMessage(
        id: 'm_d',
        platform: ChatPlatform.twitch,
        channel: 'test',
        userId: '1',
        username: 'alice',
        displayName: 'Alice',
        rawText: 'PogU',
        segments: const <MessageSegment>[EmoteSegment(emote: emote)],
        timestamp: DateTime(2026, 1, 1, 12),
      ),
    ]);

    await tester.pumpWidget(
      _wrapApp(
        ChatView(
          buffer: buffer,
          emoteCache: cache,
          emoteClock: clock,
          emotePreviewDelay: EmotePreviewDelay.instant,
        ),
      ),
    );
    await tester.pump();

    final emoteCenter = tester.getCenter(find.byType(AnimatedEmoteWidget));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(emoteCenter);
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsOneWidget,
    );

    // Press primary mouse button to begin selection drag -> preview hides immediately.
    await gesture.down(emoteCenter);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsNothing,
    );
    await gesture.moveTo(emoteCenter + const Offset(20, 0));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsNothing,
    );
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('EmotePicker shows floating preview card on hover and cleans up', (
    tester,
  ) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      cache.dispose();
      clock.dispose();
    });

    const emote = ChatEmote(
      id: 'pick_1',
      code: 'Sadge',
      url: 'memory://pick_1',
      provider: EmoteProvider.bttv,
      author: 'SadgeMaker',
    );
    cache.putDecoded(emote.cacheKey, await _makeDecoded(tester, emote.cacheKey));

    await tester.pumpWidget(
      _wrapApp(
        Center(
          child: EmotePicker(
            channelEmotes: const <ChatEmote>[emote],
            globalEmotes: const <ChatEmote>[],
            personalEmotes: const <ChatEmote>[],
            favorites: const <String>{},
            emoteCache: cache,
            emoteClock: clock,
            emotePreviewDelay: EmotePreviewDelay.instant,
            onSelectEmote: (_) {},
            onToggleFavorite: (_) {},
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    final emoteCenter = tester.getCenter(find.byType(AnimatedEmoteWidget));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(emoteCenter);
    await tester.pump(const Duration(milliseconds: 150));

    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsOneWidget,
    );
    expect(find.text('Sadge'), findsOneWidget);
    expect(find.text('Channel BTTV Emote'), findsOneWidget);
    expect(find.text('By: SadgeMaker'), findsOneWidget);

    await gesture.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byKey(const ValueKey<String>('emote-hover-preview-card')),
      findsNothing,
    );
  });

  testWidgets(
    'UserCardDialog shows emote hover preview & badge tooltip above dialog, respects setting, and cleans up',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final buffer = MessageBuffer();
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      const emote = ChatEmote(
        id: 'uc_7tv_1',
        code: 'catJAM',
        url: 'memory://uc_7tv_1',
        provider: EmoteProvider.sevenTv,
        animated: true,
        author: 'JamCreator',
      );
      const badge = ChatBadge(
        key: 'moderator/1',
        title: 'Moderator',
        url: 'memory://badge_mod',
      );
      cache.putDecoded(
        emote.cacheKey,
        await _makeDecoded(tester, emote.cacheKey),
      );
      cache.putDecoded(
        badge.cacheKey,
        await _makeDecoded(tester, badge.cacheKey),
      );

      final msg = ChatMessage(
        id: 'uc_m1',
        platform: ChatPlatform.kick,
        channel: 'testchan',
        userId: 'u42',
        username: 'alice',
        displayName: 'Alice',
        rawText: 'hello catJAM',
        badges: const <ChatBadge>[badge],
        segments: const <MessageSegment>[
          TextSegment('hello '),
          EmoteSegment(emote: emote),
        ],
        timestamp: DateTime(2026, 1, 1, 12),
      );
      buffer.addAllImmediate(<ChatMessage>[msg]);

      final tab = ChannelTabSession(
        platform: ChatPlatform.kick,
        channel: 'testchan',
        buffer: buffer,
      );

      final container = ProviderContainer(
        overrides: [
          emoteCacheProvider.overrideWithValue(cache),
          sharedEmoteClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(settingsProvider.notifier)
          .setEmotePreviewDelay(EmotePreviewDelay.instant);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: EchoChatTheme.build(brightness: Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: FilledButton(
                    key: const ValueKey<String>('open-user-card'),
                    onPressed: () {
                      EchoChatMotion.showAnimatedDialog<void>(
                        context: ctx,
                        builder: (_) => UserCardDialog(message: msg, tab: tab),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open the UserCardDialog via the real animated dialog route.
      await tester.tap(find.byKey(const ValueKey<String>('open-user-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(UserCardDialog), findsOneWidget);

      // Find the emote & badge inside the history ListView.
      final historyList = find.byType(ListView);
      final historyEmotes = find.descendant(
        of: historyList,
        matching: find.byType(AnimatedEmoteWidget),
      );
      // Badge (index 0) + Emote (index 1).
      expect(historyEmotes, findsNWidgets(2));

      final badgeCenter = tester.getCenter(historyEmotes.at(0));
      final emoteCenter = tester.getCenter(historyEmotes.at(1));

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      // Hover the emote -> preview card renders above dialog without closing it.
      await gesture.moveTo(emoteCenter);
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.byType(UserCardDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsOneWidget,
      );
      expect(find.text('catJAM'), findsOneWidget);
      expect(find.text('Channel 7TV Emote'), findsOneWidget);
      expect(find.text('By: JamCreator'), findsOneWidget);

      // Hover the badge in the history list -> badge tooltip card appears.
      await gesture.moveTo(badgeCenter);
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        find.byKey(const ValueKey<String>('badge-hover-tooltip-card')),
        findsOneWidget,
      );
      expect(find.text('Moderator'), findsOneWidget);

      // Disable emoteHoverPreview setting -> preview hides immediately and stays hidden.
      container.read(settingsProvider.notifier).setEmoteHoverPreview(false);
      await tester.pump();
      await gesture.moveTo(emoteCenter);
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsNothing,
      );

      // Re-enable, show preview, then close dialog -> overlay cleans up cleanly.
      container.read(settingsProvider.notifier).setEmoteHoverPreview(true);
      await tester.pump();
      await gesture.moveTo(emoteCenter + const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsOneWidget,
      );

      Navigator.of(tester.element(find.byType(UserCardDialog))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(UserCardDialog), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('emote-hover-preview-card')),
        findsNothing,
      );
    },
  );
}
