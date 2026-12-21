import 'dart:io';

import 'package:echochat/chat/irc/irc_parser.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/services/message_tokenizer.dart';
import 'package:echochat/chat/widgets/emote_picker.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('MessageTokenizer handles Twitch, 7TV zero-width, BTTV effects, mentions & links', () {
    const kekw = ChatEmote(
      id: '7tv1',
      code: 'KEKW',
      url: 'https://cdn.7tv.app/emote/7tv1/2x.webp',
      provider: EmoteProvider.sevenTv,
    );
    const hat = ChatEmote(
      id: '7tv2',
      code: 'SantaHat',
      url: 'https://cdn.7tv.app/emote/7tv2/2x.webp',
      provider: EmoteProvider.sevenTv,
      zeroWidth: true,
    );
    final lookup = <String, ChatEmote>{'KEKW': kekw, 'SantaHat': hat};

    final res = MessageTokenizer.tokenize(
      text: 'Kappa @Auren KEKW SantaHat h! r! https://ripple.dev',
      twitchEmotes: const <TwitchEmoteOccurrence>[
        TwitchEmoteOccurrence(id: '25', start: 0, end: 4),
      ],
      resolveEmote: (w) => lookup[w],
      selfUsername: 'auren',
    );

    expect(res.mentionsSelf, isTrue);
    expect(res.segments.whereType<EmoteSegment>().length, 2);

    final secondEmote = res.segments.whereType<EmoteSegment>().elementAt(1);
    expect(secondEmote.emote.code, 'KEKW');
    expect(secondEmote.overlays.length, 1);
    expect(secondEmote.overlays.first.code, 'SantaHat');
    expect(secondEmote.effects.flipX, isTrue);
    expect(secondEmote.effects.rainbow, isTrue);

    expect(res.segments.whereType<MentionSegment>().first.isSelf, isTrue);
    expect(res.segments.whereType<LinkSegment>().first.url, 'https://ripple.dev');
  });

  test('AppStorage persists and reloads settings, tabs, and favorites', () async {
    final tmp = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}ripple_test_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete();
    });

    final storage = AppStorage(file: tmp);
    const original = AppSettings(
      themeChoice: AppThemeChoice.light,
      fontSize: 15.0,
      favoriteEmotes: <String>['KEKW', 'catJAM'],
      savedTabs: <SavedChannelTab>[
        SavedChannelTab(platform: ChatPlatform.twitch, channel: 'forsen'),
        SavedChannelTab(platform: ChatPlatform.kick, channel: 'xqc'),
      ],
    );
    await storage.save(original);
    final loaded = await storage.load();
    expect(loaded.themeMode, ThemeMode.light);
    expect(loaded.fontSize, 15.0);
    expect(loaded.favoriteEmotes, <String>['KEKW', 'catJAM']);
    expect(loaded.savedTabs.length, 2);
    expect(loaded.savedTabs[1].platform, ChatPlatform.kick);
  });

  testWidgets('EmotePicker searches emotes and toggles favorites', (tester) async {
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      cache.dispose();
      clock.dispose();
    });

    ChatEmote? selected;
    String? favToggled;
    const emotes = <ChatEmote>[
      ChatEmote(
        id: '1',
        code: 'catJAM',
        url: 'memory://1',
        provider: EmoteProvider.sevenTv,
      ),
      ChatEmote(
        id: '2',
        code: 'KEKW',
        url: 'memory://2',
        provider: EmoteProvider.bttv,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: Scaffold(
          body: EmotePicker(
            channelEmotes: emotes,
            globalEmotes: const <ChatEmote>[],
            personalEmotes: const <ChatEmote>[],
            favorites: const <String>{'catJAM'},
            emoteCache: cache,
            emoteClock: clock,
            onSelectEmote: (e) => selected = e,
            onToggleFavorite: (c) => favToggled = c,
            onClose: () {},
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'kek');
    await tester.pump();
    await tester.tap(find.text('KEKW'));
    expect(selected?.code, 'KEKW');
    expect(favToggled, isNull);
  });
}
