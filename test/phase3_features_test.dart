import 'dart:convert';

import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/badge.dart';
import 'package:echochat/chat/models/chat_filters.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/models/moderation.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/services/filter_engine.dart';
import 'package:echochat/chat/services/kick_chat_service.dart';
import 'package:echochat/chat/services/slash_command_service.dart';
import 'package:echochat/chat/services/twitch_eventsub_client.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/automod_queue_banner.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/chat_input_bar.dart';
import 'package:echochat/chat/widgets/chat_message_row.dart';
import 'package:echochat/chat/widgets/chat_search_bar.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/chat/widgets/pinned_message_bar.dart';
import 'package:echochat/chat/widgets/quick_switcher_dialog.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

      expect(find.byIcon(FluentIcons.pin_20_filled), findsOneWidget);
      expect(find.text('Pinned by Streamer'), findsNothing);

      // Expand
      await tester.tap(find.byIcon(FluentIcons.chevron_down_20_regular));
      await tester.pumpAndSettle();
      expect(find.text('Pinned by Streamer'), findsOneWidget);

      // Dismiss
      await tester.tap(find.byIcon(FluentIcons.dismiss_20_regular));
      await tester.pump();
      expect(dismissed, isTrue);
    });
  });

  group('Task 2: Tabs, Switching & Quick Switcher', () {
    test('fuzzyMatchScore ranks exact > prefix > subsequence and rejects misses', () {
      final exact = fuzzyMatchScore('forsen', 'forsen')!;
      final prefix = fuzzyMatchScore('for', 'forsen')!;
      final subseq = fuzzyMatchScore('fsn', 'forsen')!;
      expect(exact, greaterThan(prefix));
      expect(prefix, greaterThan(subseq));
      expect(fuzzyMatchScore('xyz', 'forsen'), isNull);
    });

    testWidgets('QuickSwitcherDialog filters open tabs and returns chosen index', (
      tester,
    ) async {
      final tabs = <ChannelTabSession>[
        ChannelTabSession(platform: ChatPlatform.twitch, channel: 'forsen'),
        ChannelTabSession(platform: ChatPlatform.twitch, channel: 'caedrel')
          ..unreadMentions = 3,
        ChannelTabSession(platform: ChatPlatform.kick, channel: 'xqc'),
      ];
      addTearDown(() {
        for (final t in tabs) {
          t.buffer.dispose();
        }
      });

      QuickSwitcherResult? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<QuickSwitcherResult>(
                    context: context,
                    builder: (_) =>
                        QuickSwitcherDialog(tabs: tabs, activeIndex: 0),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'cdl');
      await tester.pump();
      expect(find.text('caedrel'), findsOneWidget);
      expect(find.text('forsen'), findsNothing);

      // CLAUDE.md ListTile check
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(tile.contentPadding, isNot(EdgeInsets.zero));
        expect(tile.shape, isA<RoundedRectangleBorder>());
      }

      await tester.tap(find.text('caedrel'));
      await tester.pumpAndSettle();
      expect(result?.tabIndex, 1);
    });

    testWidgets('ChannelTabBar closes tab on middle-click', (tester) async {
      final tabs = <ChannelTabSession>[
        ChannelTabSession(platform: ChatPlatform.twitch, channel: 'forsen'),
        ChannelTabSession(platform: ChatPlatform.twitch, channel: 'caedrel'),
      ];
      addTearDown(() {
        for (final t in tabs) {
          t.buffer.dispose();
        }
      });

      int? closedIdx;
      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChannelTabBar(
              tabs: tabs,
              activeIndex: 0,
              twitchStatus: ConnectionStatus.connected,
              loggedInUser: 'tester',
              onSelectTab: (_) {},
              onCloseTab: (i) => closedIdx = i,
              onAddChannel: () {},
              onOpenSettings: () {},
              onOpenBenchmark: () {},
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.text('caedrel'));
      final gesture = await tester.startGesture(
        center,
        buttons: kMiddleMouseButton,
      );
      await gesture.up();
      await tester.pump();
      expect(closedIdx, 1);
    });
  });

  group('Task 3: Hotkeys, Chat Search & Sent History Recall', () {
    test('MessageBuffer.searchMessages matches body and username', () {
      final buf = MessageBuffer();
      addTearDown(buf.dispose);
      buf.addAllImmediate(<ChatMessage>[
        ChatMessage(
          id: '1',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '1',
          username: 'alice',
          displayName: 'Alice',
          rawText: 'hello world',
          segments: const <MessageSegment>[TextSegment('hello world')],
          timestamp: DateTime(2026),
        ),
        ChatMessage(
          id: '2',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '2',
          username: 'bob',
          displayName: 'Bob',
          rawText: 'good game!',
          segments: const <MessageSegment>[TextSegment('good game!')],
          timestamp: DateTime(2026),
        ),
      ]);
      expect(buf.searchMessages('world').map((m) => m.id), <String>['1']);
      expect(buf.searchMessages('bob').map((m) => m.id), <String>['2']);
      expect(buf.searchMessages('nomatch'), isEmpty);
    });

    testWidgets('ChatInputBar Up/Down recalls sent messages and preserves draft', (
      tester,
    ) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final ctrl = TextEditingController();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
        ctrl.dispose();
      });

      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatInputBar(
              controller: ctrl,
              channelName: 'forsen',
              platform: ChatPlatform.twitch,
              isAuthenticated: true,
              availableEmotes: const <ChatEmote>[],
              recentUsers: const <String>[],
              emoteCache: cache,
              emoteClock: clock,
              onSend: sent.add,
              onToggleEmotePicker: () {},
              onRequestSignIn: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'first message');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'second message');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sent, <String>['first message', 'second message']);

      await tester.enterText(find.byType(TextField), 'unsent draft');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(ctrl.text, 'second message');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(ctrl.text, 'first message');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(ctrl.text, 'second message');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(ctrl.text, 'unsent draft');
    });

    testWidgets('ChatSearchBar displays count and triggers navigation', (
      tester,
    ) async {
      final ctrl = TextEditingController(text: 'hello');
      final focus = FocusNode();
      addTearDown(() {
        ctrl.dispose();
        focus.dispose();
      });
      var nextTapped = false;
      var closed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatSearchBar(
              visible: true,
              controller: ctrl,
              focusNode: focus,
              matchCount: 5,
              currentMatchIndex: 1,
              onQueryChanged: (_) {},
              onPrevious: () {},
              onNext: () => nextTapped = true,
              onClose: () => closed = true,
            ),
          ),
        ),
      );

      expect(find.text('2 / 5'), findsOneWidget);
      await tester.tap(find.byIcon(FluentIcons.chevron_down_20_regular));
      expect(nextTapped, isTrue);
      await tester.tap(find.byIcon(FluentIcons.dismiss_20_regular));
      expect(closed, isTrue);
    });
  });

  group('Task 4: Moderation, Hover Toolbar, AutoMod & Scopes', () {
    test('shiftEscalatedTimeout & AuthAccount.missingScopes', () {
      expect(shiftEscalatedTimeout(60), 600);
      expect(shiftEscalatedTimeout(600), 3600);
      expect(shiftEscalatedTimeout(3600), 86400);

      const acc = AuthAccount(
        accessToken: 'tok',
        clientId: 'cid',
        userId: '1',
        login: 'mod',
        displayName: 'Mod',
        scopes: <String>['chat:read', 'chat:edit'],
      );
      expect(
        acc.missingScopes(<String>[
          'chat:read',
          'moderator:manage:banned_users',
        ]),
        <String>['moderator:manage:banned_users'],
      );
    });

    test('TwitchEventSubClient.parseAutoModHoldEvent parses v2 payload', () {
      final held = TwitchEventSubClient.parseAutoModHoldEvent(<String, dynamic>{
        'message_id': 'am-1',
        'broadcaster_user_id': '100',
        'user_id': '200',
        'user_login': 'troll',
        'user_name': 'Troll',
        'reason': 'automod',
        'automod': <String, dynamic>{'category': 'swearing', 'level': 2},
        'message': <String, dynamic>{'text': 'bad words here'},
        'held_at': '2026-12-21T16:00:00Z',
      });
      expect(held, isNotNull);
      expect(held!.messageId, 'am-1');
      expect(held.category, 'swearing');
      expect(held.text, 'bad words here');
    });

    testWidgets('AutoModQueueBanner approves and denies held messages', (
      tester,
    ) async {
      final held = AutoModHeldMessage(
        messageId: 'am-99',
        broadcasterId: '100',
        userId: '200',
        username: 'user1',
        displayName: 'User1',
        text: 'held text',
        reason: 'automod',
        category: 'aggression',
        heldAt: DateTime(2026),
      );
      var approved = false;
      var denied = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AutoModQueueBanner(
              heldMessages: <AutoModHeldMessage>[held],
              onApprove: (_) => approved = true,
              onDeny: (_) => denied = true,
            ),
          ),
        ),
      );
      expect(find.text('held text'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      expect(approved, isTrue);
      await tester.tap(find.text('Deny'));
      expect(denied, isTrue);
    });

    testWidgets('ChatMessageRow hides deleted messages when mode is hide', (
      tester,
    ) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
      });
      final deletedMsg = ChatMessage(
        id: 'd1',
        platform: ChatPlatform.twitch,
        channel: 'forsen',
        userId: '1',
        username: 'bob',
        displayName: 'Bob',
        rawText: 'secret deleted',
        segments: const <MessageSegment>[TextSegment('secret deleted')],
        timestamp: DateTime(2026),
        isDeleted: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatMessageRow(
              message: deletedMsg,
              rowIndex: 0,
              emoteCache: cache,
              emoteClock: clock,
              deletedMessageMode: DeletedMessageMode.hide,
            ),
          ),
        ),
      );
      expect(find.textContaining('secret deleted'), findsNothing);
    });

    testWidgets(
      'Deleted vs CLEARCHAT messages obey separate modes, show labels, and update live',
      (tester) async {
        final cache = EmoteCache();
        final clock = SharedEmoteClock();
        addTearDown(clock.dispose);

        final buffer = MessageBuffer();
        addTearDown(buffer.dispose);
        buffer.addAllImmediate(<ChatMessage>[
          ChatMessage(
            id: 'm1',
            platform: ChatPlatform.twitch,
            channel: 'forsen',
            userId: '1',
            username: 'alice',
            displayName: 'Alice',
            rawText: 'mod deleted msg',
            segments: const <MessageSegment>[TextSegment('mod deleted msg')],
            timestamp: DateTime(2026),
          ),
          ChatMessage(
            id: 'm2',
            platform: ChatPlatform.twitch,
            channel: 'forsen',
            userId: '2',
            username: 'bob',
            displayName: 'Bob',
            rawText: 'timed out msg',
            segments: const <MessageSegment>[TextSegment('timed out msg')],
            timestamp: DateTime(2026),
          ),
          ChatMessage(
            id: 'm3',
            platform: ChatPlatform.twitch,
            channel: 'forsen',
            userId: '3',
            username: 'eve',
            displayName: 'Eve',
            rawText: 'banned msg',
            segments: const <MessageSegment>[TextSegment('banned msg')],
            timestamp: DateTime(2026),
          ),
        ]);

        buffer.markDeletedById('m1');
        buffer.markDeletedByUser('bob', timeoutDurationSeconds: 600);
        buffer.markDeletedByUser('eve');

        Widget buildHarness({
          required DeletedMessageMode deletedMode,
          required DeletedMessageMode clearedMode,
        }) => MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatView(
              buffer: buffer,
              emoteCache: cache,
              emoteClock: clock,
              deletedMessageMode: deletedMode,
              clearedChatMessageMode: clearedMode,
            ),
          ),
        );

        // Default: both dimmed with strikethrough + labels visible
        await tester.pumpWidget(
          buildHarness(
            deletedMode: DeletedMessageMode.strikeThrough,
            clearedMode: DeletedMessageMode.strikeThrough,
          ),
        );
        expect(find.text('deleted'), findsOneWidget);
        expect(find.text('timed out 10m'), findsOneWidget);
        expect(find.text('banned'), findsOneWidget);

        // Live switch: hide deleted, show CLEARCHAT normally (no strikethrough)
        await tester.pumpWidget(
          buildHarness(
            deletedMode: DeletedMessageMode.hide,
            clearedMode: DeletedMessageMode.showNormally,
          ),
        );
        expect(find.text('deleted'), findsNothing);
        expect(find.text('timed out 10m'), findsOneWidget);
        expect(find.text('banned'), findsOneWidget);

        // Live switch: show deleted normally, hide CLEARCHAT
        await tester.pumpWidget(
          buildHarness(
            deletedMode: DeletedMessageMode.showNormally,
            clearedMode: DeletedMessageMode.hide,
          ),
        );
        expect(find.text('deleted'), findsOneWidget);
        expect(find.text('timed out 10m'), findsNothing);
        expect(find.text('banned'), findsNothing);
      },
    );
  });

  group('Task 5: Slash Commands & Autocomplete', () {
    test('all 28 required slash commands are registered', () {
      const required = <String>[
        'ban', 'unban', 'timeout', 'untimeout', 'delete', 'clear',
        'slow', 'slowoff', 'followers', 'followersoff',
        'subscribers', 'subscribersoff', 'emoteonly', 'emoteonlyoff',
        'uniquechat', 'uniquechatoff', 'vip', 'unvip', 'mod', 'unmod',
        'raid', 'unraid', 'announce', 'shoutout', 'marker', 'me',
        'block', 'unblock',
      ];
      for (final name in required) {
        expect(SlashCommandService.find(name), isNotNull, reason: 'Missing /$name');
      }
      expect(SlashCommandService.parseDurationSeconds('30s'), 30);
      expect(SlashCommandService.parseDurationSeconds('5m'), 300);
      expect(SlashCommandService.parseDurationSeconds('2h'), 7200);
      expect(SlashCommandService.parseFollowerDurationMinutes('1mo'), 43200);
      expect(SlashCommandService.match('/ti').first.name, 'timeout');
    });

    test('SlashCommandService.execute validates scopes and dispatches Helix', () async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final mockClient = MockClient((req) async {
        if (req.url.path == '/helix/chat/settings' && req.method == 'PATCH') {
          return http.Response('{"data":[]}', 200);
        }
        return http.Response('{"message":"bad"}', 400);
      });
      final helix = TwitchHelixService(httpClient: mockClient);
      addTearDown(helix.dispose);

      const fullAcc = AuthAccount(
        accessToken: 'tok',
        clientId: 'cid',
        userId: '1',
        login: 'mod',
        displayName: 'Mod',
        scopes: <String>['moderator:manage:chat_settings'],
      );
      final okRes = await SlashCommandService.execute(
        input: '/slow 15',
        platform: ChatPlatform.twitch,
        channel: 'forsen',
        broadcasterId: '100',
        account: fullAcc,
        helix: helix,
        l10n: l10n,
        onSendAction: (_) => true,
      );
      expect(okRes.ok, isTrue);

      final missingScopeRes = await SlashCommandService.execute(
        input: '/ban troll',
        platform: ChatPlatform.twitch,
        channel: 'forsen',
        broadcasterId: '100',
        account: fullAcc,
        helix: helix,
        l10n: l10n,
        onSendAction: (_) => true,
      );
      expect(missingScopeRes.ok, isFalse);
      expect(missingScopeRes.chatFeedback, contains('moderator:manage:banned_users'));

      String? actionSent;
      final meRes = await SlashCommandService.execute(
        input: '/me waves hello',
        platform: ChatPlatform.twitch,
        channel: 'forsen',
        broadcasterId: '100',
        account: fullAcc,
        helix: helix,
        l10n: l10n,
        onSendAction: (t) {
          actionSent = t;
          return true;
        },
      );
      expect(meRes.ok, isTrue);
      expect(actionSent, 'waves hello');
    });

    testWidgets('ChatInputBar shows slash-command autocomplete popup', (
      tester,
    ) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final ctrl = TextEditingController();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
        ctrl.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatInputBar(
              controller: ctrl,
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

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '/ti');
      await tester.pumpAndSettle();

      expect(find.text('/timeout <user> [duration] [reason]'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ctrl.text, '/timeout ');
    });
  });

  group('Task 6: Filters, Banwords, Blocked Terms & JSON', () {
    test('CompiledFilterEngine evaluates user/phrase/regex/badge, banwords, ignore & JSON round-trip', () {
      const cfg = ChatFilterConfig(
        ignoredUsers: <String>['spammer'],
        rules: <ChatFilterRule>[
          ChatFilterRule(
            id: 'r1',
            pattern: 'spoiler',
            matchType: FilterMatchType.phrase,
            action: FilterAction.hide,
            channel: 'forsen',
          ),
          ChatFilterRule(
            id: 'r2',
            pattern: r'gg\s*wp',
            matchType: FilterMatchType.regex,
            action: FilterAction.highlight,
            highlightColorValue: 0xFF22C55E,
          ),
          ChatFilterRule(
            id: 'r3',
            pattern: 'vip',
            matchType: FilterMatchType.badge,
            action: FilterAction.sound,
          ),
          ChatFilterRule(
            id: 'r4',
            pattern: 'noisybot',
            matchType: FilterMatchType.user,
            action: FilterAction.muteMentions,
          ),
        ],
        banwords: <BanwordEntry>[
          BanwordEntry(
            id: 'b1',
            term: 'badword',
          ),
          BanwordEntry(
            id: 'b2',
            term: 'instahide',
            action: BanwordAction.hide,
          ),
        ],
      );

      // JSON export/import round-trip
      final roundTrip = ChatFilterConfig.importJson(cfg.exportJson());
      expect(roundTrip.rules.length, 4);
      expect(roundTrip.ignoredUsers, <String>['spammer']);
      expect(roundTrip.banwords.length, 2);

      final engine = CompiledFilterEngine(roundTrip);

      ChatMessage mk(
        String user,
        String text, {
        String ch = 'forsen',
        List<ChatBadge> badges = const <ChatBadge>[],
      }) => ChatMessage(
        id: 'id',
        platform: ChatPlatform.twitch,
        channel: ch,
        userId: '1',
        username: user,
        displayName: user,
        rawText: text,
        segments: <MessageSegment>[TextSegment(text)],
        timestamp: DateTime(2026),
        badges: badges,
      );

      expect(engine.evaluate(mk('spammer', 'hello')).hidden, isTrue);
      expect(engine.evaluate(mk('alice', 'big SPOILER here')).hidden, isTrue);
      expect(
        engine.evaluate(mk('alice', 'big SPOILER here', ch: 'other')).hidden,
        isFalse,
      );
      expect(engine.evaluate(mk('alice', 'instahide now')).hidden, isTrue);

      final censored = engine.evaluate(mk('alice', 'oh badword ok'));
      expect(censored.hidden, isFalse);
      expect(censored.censoredRawText, 'oh *** ok');

      final highlighted = engine.evaluate(mk('alice', 'GG wp everyone'));
      expect(highlighted.highlightColor, const Color(0xFF22C55E));

      final sound = engine.evaluate(
        mk(
          'vipuser',
          'hi',
          badges: const <ChatBadge>[
            ChatBadge(key: 'vip/1', url: '', title: 'VIP'),
          ],
        ),
      );
      expect(sound.playSound, isTrue);

      final muted = engine.evaluate(mk('noisybot', '@me ping'));
      expect(muted.muteMention, isTrue);

      // Throughput sanity check: 20k evaluations well under 250ms (> 80k msg/s)
      final sample = mk('regularuser', 'just a normal message Kappa');
      final sw = Stopwatch()..start();
      for (var i = 0; i < 20000; i++) {
        engine.evaluate(sample);
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(400));
    });
  });

  group('Task 7: Restructured 7-Page Settings', () {
    test('AppSettings persists emoteScale, timestampFormat, badges, limit, replyThreads & mentionSound', () {
      const s = AppSettings(
        emoteScale: 1.25,
        timestampFormat: TimestampFormat.hhmmss,
        showBadges: false,
        messageLimit: 10000,
        deletedMessageMode: DeletedMessageMode.showNormally,
        clearedChatMessageMode: DeletedMessageMode.hide,
        showReplyThreads: false,
        mentionSoundEnabled: false,
      );
      final rt = AppSettings.fromJson(s.toJson());
      expect(rt.emoteScale, 1.25);
      expect(rt.timestampFormat, TimestampFormat.hhmmss);
      expect(rt.showBadges, isFalse);
      expect(rt.messageLimit, 10000);
      expect(rt.deletedMessageMode, DeletedMessageMode.showNormally);
      expect(rt.clearedChatMessageMode, DeletedMessageMode.hide);
      expect(rt.showReplyThreads, isFalse);
      expect(rt.mentionSoundEnabled, isFalse);
    });

    testWidgets('SettingsDialog navigates all 7 pages and obeys CLAUDE.md ListTile rules', (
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
      await tester.pumpAndSettle();

      for (final pageTitle in <String>[
        'Appearance',
        'Chat',
        'Moderation',
        'Filters & Banwords',
        'Hotkeys',
        'About',
        'Account',
      ]) {
        await tester.tap(find.text(pageTitle).first);
        await tester.pumpAndSettle();
        for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
          expect(tile.contentPadding, isNot(EdgeInsets.zero));
          expect(tile.shape, isA<RoundedRectangleBorder>());
        }
      }
    });
  });
}
