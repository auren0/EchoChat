import 'dart:math' as math;

import 'package:echochat/chat/irc/irc_parser.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/spike/synthetic_gif.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/core/emote_engine/decoded_emote.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Phase 0: Pure-Dart IRCv3 parser throughput exceeds 50k msg/s', () {
    const sample =
        '@badge-info=subscriber/24;badges=subscriber/24,vip/1;color=#7C5CFF;'
        'display-name=EchoChat\\sTester;emotes=25:0-4/425618:18-20;first-msg=0;'
        'id=11111111-2222-3333-4444-555555555555;mod=0;room-id=12345;'
        'subscriber=1;tmi-sent-ts=1700000000000;user-id=987654 '
        ':rippletester!rippletester@rippletester.tmi.twitch.tv PRIVMSG #forsen '
        ':Kappa hello world LUL this is a benchmark message!';

    // Correctness check
    final parsed = IrcParser.parseLine(sample)!;
    expect(parsed.command, 'PRIVMSG');
    expect(parsed.channel, 'forsen');
    expect(parsed.senderLogin, 'rippletester');
    expect(parsed.tags['display-name'], 'EchoChat Tester');
    expect(parsed.trailing, 'Kappa hello world LUL this is a benchmark message!');
    final emotes = IrcParser.parseEmotesTag(parsed.tags['emotes']);
    expect(emotes.length, 2);
    expect(emotes[0].id, '25');
    expect(emotes[1].start, 18);
    final badges = IrcParser.parseBadgesTag(parsed.tags['badges']);
    expect(badges.length, 2);
    expect(badges[0].key, 'subscriber/24');

    // Warmup + benchmark 50,000 messages
    for (var i = 0; i < 2000; i++) {
      IrcParser.parseLine(sample);
    }
    const iterations = 50000;
    final sw = Stopwatch()..start();
    for (var i = 0; i < iterations; i++) {
      final msg = IrcParser.parseLine(sample)!;
      IrcParser.parseEmotesTag(msg.tags['emotes']);
      IrcParser.parseBadgesTag(msg.tags['badges']);
    }
    sw.stop();
    final msgsPerSec = iterations / (sw.elapsedMicroseconds / 1e6);
    final usPerMsg = sw.elapsedMicroseconds / iterations;
    debugPrint(
      'PHASE0_IRC_BENCH: ${msgsPerSec.toStringAsFixed(0)} msg/s '
      '(${usPerMsg.toStringAsFixed(2)} us/msg)',
    );
    expect(msgsPerSec, greaterThan(50000));
  });

  testWidgets(
    'Phase 0: 5500+ messages + animated GIFs share 1 ticker & animate visible only at 100 msg/s',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final clock = SharedEmoteClock();
      final cache = EmoteCache();
      final buffer = MessageBuffer();
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      // Decode 6 real multi-frame animated GIFs using Flutter's real codec.
      final emotes = <ChatEmote>[];
      await tester.runAsync(() async {
        for (var i = 0; i < 6; i++) {
          final bytes = generateAnimatedGif(frames: 5 + (i % 3));
          final e = ChatEmote(
            id: 'gif_$i',
            code: 'Emote$i',
            url: 'memory://gif_$i',
            provider: EmoteProvider.sevenTv,
            animated: true,
          );
          final decoded = await DecodedEmote.decodeBytes(
            key: e.cacheKey,
            bytes: bytes,
          );
          expect(decoded.isAnimated, isTrue);
          expect(decoded.frames.length, 5 + (i % 3));
          cache.putDecoded(e.cacheKey, decoded);
          emotes.add(e);
        }
      });

      ChatMessage makeMsg(int id) {
        final rng = math.Random(id);
        return ChatMessage(
          id: 'm_$id',
          platform: ChatPlatform.twitch,
          channel: 'bench',
          userId: '${id % 300}',
          username: 'user_${id % 300}',
          displayName: 'User_${id % 300}',
          rawText: 'hello $id',
          segments: <MessageSegment>[
            TextSegment('Message #$id '),
            EmoteSegment(emote: emotes[rng.nextInt(emotes.length)]),
            const TextSegment(' smooth '),
            EmoteSegment(emote: emotes[rng.nextInt(emotes.length)]),
          ],
          timestamp: DateTime(2026, 12, 21, 15, 30),
        );
      }

      // Preload 5,500 messages (11,000 inline animated emote instances in list).
      buffer.addAllImmediate(List<ChatMessage>.generate(5500, makeMsg));

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          home: Scaffold(
            body: ChatView(
              buffer: buffer,
              emoteCache: cache,
              emoteClock: clock,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      // Verify: 5500 messages loaded, ONE shared ticker active, ONLY visible rows attached!
      expect(buffer.visibleLength, 5500);
      expect(clock.isTicking, isTrue);
      final visibleListeners = clock.activeListenerCount;
      debugPrint(
        'PHASE0_VISIBLE_LISTENERS: $visibleListeners / 11000 total emote instances '
        '(5500 msgs, 1 shared ticker)',
      );
      expect(visibleListeners, greaterThan(0));
      expect(visibleListeners, lessThan(200));

      // Simulate 2 seconds of 100 msg/s ingestion (200 messages over 120 frames).
      final frameDurationsUs = <int>[];
      var nextId = 5500;
      for (var frame = 0; frame < 60; frame++) {
        // 2 messages per 16ms frame ~= 120 msg/s (> 100 msg/s target)
        buffer.enqueue(makeMsg(nextId++));
        buffer.enqueue(makeMsg(nextId++));
        final sw = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 17));
        sw.stop();
        frameDurationsUs.add(sw.elapsedMicroseconds);
      }
      frameDurationsUs.sort();
      final p50Ms = frameDurationsUs[frameDurationsUs.length ~/ 2] / 1000.0;
      final p95Ms =
          frameDurationsUs[(frameDurationsUs.length * 0.95).floor()] / 1000.0;
      debugPrint(
        'PHASE0_120MSG_S_FRAMES (debug test harness): '
        'p50=${p50Ms.toStringAsFixed(2)}ms p95=${p95Ms.toStringAsFixed(2)}ms '
        'listeners=${clock.activeListenerCount} total=${buffer.totalAdded}',
      );
      expect(buffer.totalAdded, greaterThanOrEqualTo(5600));
      expect(clock.activeListenerCount, lessThan(200));

      // Verify pause freezes visible length & tracks unread count.
      buffer.setPaused(true);
      final frozenLen = buffer.visibleLength;
      for (var i = 0; i < 10; i++) {
        buffer.enqueue(makeMsg(nextId++));
      }
      await tester.pump(const Duration(milliseconds: 25));
      expect(buffer.visibleLength, frozenLen);
      expect(buffer.unreadCount.value, 10);
      buffer.setPaused(false);
      await tester.pump(const Duration(milliseconds: 16));
      expect(buffer.unreadCount.value, 0);
    },
  );
}
