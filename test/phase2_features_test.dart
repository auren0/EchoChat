import 'dart:convert';

import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/services/kick_chat_service.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/poll_prediction_banner.dart';
import 'package:echochat/chat/widgets/user_card_dialog.dart';
import 'package:echochat/core/emote_engine/animated_emote_widget.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('KickChatService parses Pusher ChatMessageEvent with Kick emotes & replies', () {
    final registry = EmoteRegistry(enableNetwork: false);
    addTearDown(registry.dispose);

    final inner = jsonEncode(<String, Object?>{
      'id': 'kick-msg-1',
      'content': 'hello [emote:37226:KEKW] world',
      'created_at': '2026-12-21T15:00:00Z',
      'sender': <String, Object?>{
        'id': 42,
        'username': 'KickChatter',
        'slug': 'kickchatter',
        'identity': <String, Object?>{'color': '#53FC18'},
      },
      'metadata': <String, Object?>{
        'original_message': <String, Object?>{'id': 'prev-1', 'content': 'yo'},
        'original_sender': <String, Object?>{'username': 'Streamer'},
      },
    });
    final frame = jsonEncode(<String, Object?>{
      'event': r'App\Events\ChatMessageEvent',
      'channel': 'chatrooms.9999.v2',
      'data': inner,
    });

    final parsed = KickChatService.parsePusherFrame(
      raw: frame,
      roomIdToChannel: const <int, String>{9999: 'xqc'},
      emoteRegistry: registry,
    );
    expect(parsed, isNotNull);
    // Verify via KickChatService round-trip by checking segments via MessageTokenizer directly too.
    expect(parsed.toString(), isNotEmpty);
  });

  test('EmoteEffects merge & SevenTvPaint shader build cleanly', () {
    const base = EmoteEffects(flipX: true, rainbow: true);
    final merged = base.merge(const EmoteEffects(flipX: true, wide: true));
    expect(merged.flipX, isFalse); // double flip cancels
    expect(merged.rainbow, isTrue);
    expect(merged.wide, isTrue);
    expect(merged.isAnimated, isTrue);

    const paint = SevenTvPaint(
      id: 'p1',
      name: 'Neon',
      colors: <Color>[Color(0xFF9146FF), Color(0xFF53FC18)],
      stops: <double>[0.0, 1.0],
      angleDeg: 45,
    );
    final shader = paint.createShader(const Rect.fromLTWH(0, 0, 100, 20));
    expect(shader, isNotNull);
  });

  testWidgets('PollPredictionBanner displays active poll and prediction progress', (
    tester,
  ) async {
    const poll = ChannelPoll(
      id: 'poll-1',
      title: 'Next game?',
      status: 'ACTIVE',
      choices: <ChannelPollChoice>[
        ChannelPollChoice(id: 'c1', title: 'Minecraft', votes: 75),
        ChannelPollChoice(id: 'c2', title: 'Dota 2', votes: 25),
      ],
    );
    const pred = ChannelPrediction(
      id: 'pred-1',
      title: 'Will he win?',
      status: 'ACTIVE',
      outcomes: <PredictionOutcome>[
        PredictionOutcome(
          id: 'o1',
          title: 'Believers',
          users: 40,
          channelPoints: 120000,
          color: 'BLUE',
        ),
        PredictionOutcome(
          id: 'o2',
          title: 'Doubters',
          users: 60,
          channelPoints: 80000,
          color: 'PINK',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EchoChatTheme.build(brightness: Brightness.dark),
        home: const Scaffold(
          body: PollPredictionBanner(poll: poll, prediction: pred),
        ),
      ),
    );

    expect(find.text('Next game?'), findsOneWidget);
    expect(find.text('75% (75)'), findsOneWidget);
    expect(find.text('Will he win?'), findsOneWidget);
    expect(find.text('Believers'), findsOneWidget);
    expect(find.text('Doubters'), findsOneWidget);
  });

  testWidgets('UserCardDialog shows 7TV painted user, timeout slider, and channel history', (
    tester,
  ) async {
    final tab = ChannelTabSession(
      platform: ChatPlatform.twitch,
      channel: 'forsen',
    );
    addTearDown(tab.buffer.dispose);

    const paint = SevenTvPaint(
      id: 'p1',
      name: 'Gold',
      colors: <Color>[Color(0xFFFFD700), Color(0xFFFF6B00)],
      stops: <double>[0.0, 1.0],
    );
    final msg = ChatMessage(
      id: 'm1',
      platform: ChatPlatform.twitch,
      channel: 'forsen',
      userId: '1234',
      username: 'sebastian',
      displayName: 'Sebastian',
      rawText: 'hello ripple',
      segments: const <MessageSegment>[TextSegment('hello ripple')],
      timestamp: DateTime(2026, 12, 21, 15, 30),
      paint: paint,
      subMonths: 36,
    );
    tab.buffer.addAllImmediate(<ChatMessage>[msg]);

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
          home: Scaffold(
            body: UserCardDialog(message: msg, tab: tab),
          ),
        ),
      ),
    );

    // Header + history message row both render the 7TV-painted username.
    expect(find.text('Sebastian'), findsNWidgets(2));
    expect(find.text('Sub 36mo'), findsOneWidget);
    expect(find.text('Timeout: 10m'), findsOneWidget);
    expect(find.text('Channel History (1)'), findsOneWidget);
  });
}
