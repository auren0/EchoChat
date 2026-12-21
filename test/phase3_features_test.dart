import 'dart:convert';

import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/services/kick_chat_service.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/widgets/pinned_message_bar.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Task 1: Pinned Message', () {
    test('Kick Pusher parses PinnedMessageCreatedEvent and DeletedEvent', () {
      final reg = EmoteRegistry(enableNetwork: false);
      addTearDown(reg.dispose);

      final createFrame = jsonEncode(<String, Object?>{
        'event': r'App\Events\PinnedMessageCreatedEvent',
        'channel': 'chatrooms.4242.v2',
        'data': jsonEncode(<String, Object?>{
          'message': <String, Object?>{
            'id': 'pin-1',
            'content': 'Welcome [emote:12345:KEKW] to stream!',
            'created_at': '2026-12-21T16:00:00Z',
            'sender': <String, Object?>{
              'id': '99',
              'username': 'ModUser',
              'slug': 'moduser',
              'identity': <String, Object?>{'color': '#53FC18'},
            },
          },
          'pinned_by': <String, Object?>{'username': 'Streamer'},
        }),
      });

      PinnedMessage? received;
      var receivedNull = false;
      final kick = KickChatService(
        emoteRegistry: reg,
        onMessage: (_) {},
        onSystemNotice: (_, _) {},
        onDeleteMessage: (_, _) {},
        onUserBanned: (_, _) {},
        onPinnedMessage: (ch, pin) {
          if (pin == null) {
            receivedNull = true;
          } else {
            received = pin;
          }
        },
      );
      addTearDown(kick.dispose);

      final created = KickChatService.parsePusherFrame(
        raw: createFrame,
        roomIdToChannel: const <int, String>{4242: 'xqc'},
        emoteRegistry: reg,
      );
      expect(created, isNotNull);

      final deleteFrame = jsonEncode(<String, Object?>{
        'event': r'App\Events\PinnedMessageDeletedEvent',
        'channel': 'chatrooms.4242.v2',
        'data': '{}',
      });
      final deleted = KickChatService.parsePusherFrame(
        raw: deleteFrame,
        roomIdToChannel: const <int, String>{4242: 'xqc'},
        emoteRegistry: reg,
      );
      expect(deleted, isNotNull);
      expect(received, isNull); // parsePusherFrame is pure
      expect(receivedNull, isFalse);
    });

    test('Twitch Helix parsePinnedMessageResponse parses fragments & empty', () {
      final body = jsonEncode(<String, Object?>{
        'data': <Object?>[
          <String, Object?>{
            'message_id': 'tw-pin-1',
            'broadcaster_id': '100',
            'sender_user_id': '200',
            'sender_user_login': 'forsen',
            'sender_user_name': 'forsen',
            'pinned_by_user_name': 'ModOne',
            'message': <String, Object?>{
              'text': 'Check the schedule Kappa',
              'fragments': <Object?>[
                <String, Object?>{'type': 'text', 'text': 'Check the schedule '},
                <String, Object?>{
                  'type': 'emote',
                  'text': 'Kappa',
                  'emote': <String, Object?>{'id': '25'},
                },
              ],
            },
          },
        ],
      });

      final parsed = TwitchHelixService.parsePinnedMessageResponse(body);
      expect(parsed, isNotNull);
      expect(parsed!.messageId, 'tw-pin-1');
      expect(parsed.senderDisplayName, 'forsen');
      expect(parsed.pinnedByDisplayName, 'ModOne');
      expect(parsed.twitchEmoteIdsByText['Kappa'], '25');

      expect(
        TwitchHelixService.parsePinnedMessageResponse('{"data":[]}'),
        isNull,
      );
    });

    testWidgets('PinnedMessageBar expands and dismisses cleanly', (
      tester,
    ) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
      });

      var dismissed = false;
      const pin = PinnedMessage(
        id: 'p1',
        senderLogin: 'moduser',
        senderDisplayName: 'ModUser',
        rawText: 'Read the rules before chatting!',
        segments: <MessageSegment>[
          TextSegment('Read the rules before chatting!'),
        ],
        pinnedBy: 'Streamer',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PinnedMessageBar(
              pinned: pin,
              emoteCache: cache,
              emoteClock: clock,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
      expect(find.text('Pinned by Streamer'), findsNothing);

      // Expand
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Pinned by Streamer'), findsOneWidget);

      // Dismiss
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(dismissed, isTrue);
    });
  });
}
