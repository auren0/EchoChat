import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echochat/chat/irc/irc_parser.dart';
import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/models/badge.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/chatter_list.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/spike/synthetic_gif.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_message_row.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/core/emote_engine/animated_emote_widget.dart';
import 'package:echochat/core/emote_engine/decoded_emote.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/logging/auth_event_logger.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/core/storage/disk_cache.dart';
import 'package:echochat/core/storage/secure_token_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _FakeIrcTransport implements IrcSocketTransport {
  final StreamController<dynamic> incoming =
      StreamController<dynamic>.broadcast();
  final List<String> sentLines = <String>[];

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  void add(String data) => sentLines.add(data.trim());

  void pushLine(String line) {
    if (!incoming.isClosed) incoming.add('$line\r\n');
  }

  @override
  Future<void> close() async {
    if (!incoming.isClosed) await incoming.close();
  }
}

Future<DecodedEmote> _makeDecoded(WidgetTester tester, String key) async {
  final decoded = await tester.runAsync(() async {
    final bytes = generateAnimatedGif(
      paletteRgb: const <int>[
        0x00, 0xAD, 0x03, 0x91, 0x46, 0xFF, 0xFF, 0xB7, 0x03, 0x4C, 0xC9, 0xF0,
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

AuthAccount _testAccount({
  String accessToken = 'tok_1',
  String userId = '555',
  String login = 'mod_user',
}) {
  return AuthAccount(
    accessToken: accessToken,
    clientId: 'cid_test',
    userId: userId,
    login: login,
    displayName: 'ModUser',
    scopes: const <String>['chat:read', 'chat:edit', 'moderator:read:chatters'],
  );
}

void main() {
  group('IRC badge & USERSTATE tag parsing', () {
    test('parses complex Twitch badges and badge-info combinations', () {
      const line =
          '@badge-info=subscriber/24,predictions/Blue\\s1/Win;'
          'badges=broadcaster/1,moderator/1,vip/1,subscriber/12,bits/1000,'
          'artist-badge/1,turbo/1,partner/1,staff/1,predictions/blue-1;'
          'color=#00FF7F;display-name=ComboUser;mod=1;subscriber=1;user-id=42 '
          ':combouser!combouser@combouser.tmi.twitch.tv PRIVMSG #forsen :hello';

      final parsed = IrcParser.parseLine(line)!;
      final badges = IrcParser.parseBadgesTag(parsed.tags['badges']);
      final info = IrcParser.parseBadgeInfoTag(parsed.tags['badge-info']);

      expect(
        badges.map((b) => b.key).toList(),
        <String>[
          'broadcaster/1',
          'moderator/1',
          'vip/1',
          'subscriber/12',
          'bits/1000',
          'artist-badge/1',
          'turbo/1',
          'partner/1',
          'staff/1',
          'predictions/blue-1',
        ],
      );
      expect(info['subscriber'], '24');
      expect(info['predictions'], 'Blue 1/Win');
    });

    test('ignores malformed or empty badge entries cleanly', () {
      expect(IrcParser.parseBadgesTag(''), isEmpty);
      expect(IrcParser.parseBadgesTag(null), isEmpty);
      final refs = IrcParser.parseBadgesTag(
        ',badentry,subscriber/6,noslash,/1,emptyver/,bits/5000,',
      );
      expect(
        refs.map((b) => b.key).toList(),
        <String>['subscriber/6', 'bits/5000'],
      );
    });

    test('parses USERSTATE and GLOBALUSERSTATE own roles accurately', () {
      final modState = UserStateInfo.fromTags(
        IrcParser.parseLine(
          '@badge-info=subscriber/18;badges=moderator/1,subscriber/12;'
          'color=#1E90FF;display-name=MyMod;emote-sets=0,300374282;'
          'mod=1;subscriber=1;user-type=mod :tmi.twitch.tv USERSTATE #forsen',
        )!.tags,
      );
      expect(modState.isModerator, isTrue);
      expect(modState.canModerate, isTrue);
      expect(modState.isSubscriber, isTrue);
      expect(modState.isBroadcaster, isFalse);
      expect(modState.isVip, isFalse);
      expect(modState.subMonths, 18);
      expect(modState.colorHex, '#1E90FF');
      expect(modState.emoteSets, <String>['0', '300374282']);

      final vipState = UserStateInfo.fromTags(
        IrcParser.parseLine(
          '@badge-info=;badges=vip/1;color=;display-name=MyVip;mod=0 '
          ':tmi.twitch.tv USERSTATE #forsen',
        )!.tags,
      );
      expect(vipState.isVip, isTrue);
      expect(vipState.isModerator, isFalse);
      expect(vipState.canModerate, isFalse);

      final broadcasterState = UserStateInfo.fromTags(
        IrcParser.parseLine(
          '@badge-info=;badges=broadcaster/1,partner/1;mod=0 '
          ':tmi.twitch.tv USERSTATE #mychan',
        )!.tags,
      );
      expect(broadcasterState.isBroadcaster, isTrue);
      expect(broadcasterState.canModerate, isTrue);

      final globalState = UserStateInfo.fromTags(
        IrcParser.parseLine(
          '@badge-info=;badges=turbo/1,staff/1;color=#9146FF;'
          'display-name=GlobalUser;user-id=999 :tmi.twitch.tv GLOBALUSERSTATE',
        )!.tags,
      );
      expect(globalState.isStaff, isTrue);
      expect(globalState.badges.map((b) => b.key), <String>[
        'turbo/1',
        'staff/1',
      ]);
    });
  });

  group('EmoteRegistry badge set loading, fallback, disk cache & 3rd-party', () {
    test(
      'loads Helix global + channel badges with auth, selects DPR scale, caches on disk, and appends 3rd-party badges after Twitch',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('echo_badges_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });
        final diskCache = DiskCache(
          directory: tmpDir,
          legacyDirectories: const <Directory>[],
        );

        var helixGlobalCalls = 0;
        var helixChannelCalls = 0;
        final mockClient = MockClient((req) async {
          final url = req.url.toString();
          if (url == 'https://api.twitch.tv/helix/chat/badges/global') {
            helixGlobalCalls++;
            expect(req.headers['Authorization'], 'Bearer tok_1');
            expect(req.headers['Client-Id'], 'cid_test');
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, Object?>>[
                  <String, Object?>{
                    'set_id': 'moderator',
                    'versions': <Map<String, Object?>>[
                      <String, Object?>{
                        'id': '1',
                        'image_url_1x': 'https://cdn/mod/1',
                        'image_url_2x': 'https://cdn/mod/2',
                        'image_url_4x': 'https://cdn/mod/3',
                        'title': 'Moderator',
                        'description': 'Channel Moderator',
                      },
                    ],
                  },
                  <String, Object?>{
                    'set_id': 'bits',
                    'versions': <Map<String, Object?>>[
                      <String, Object?>{
                        'id': '1000',
                        'image_url_1x': 'https://cdn/bits1000/1',
                        'image_url_2x': 'https://cdn/bits1000/2',
                        'image_url_4x': 'https://cdn/bits1000/3',
                        'title': 'cheer 1000',
                        'description': 'cheer 1000',
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          if (url ==
              'https://api.twitch.tv/helix/chat/badges?broadcaster_id=777') {
            helixChannelCalls++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, Object?>>[
                  <String, Object?>{
                    'set_id': 'subscriber',
                    'versions': <Map<String, Object?>>[
                      <String, Object?>{
                        'id': '12',
                        'image_url_1x': 'https://cdn/sub12/1',
                        'image_url_2x': 'https://cdn/sub12/2',
                        'image_url_4x': 'https://cdn/sub12/3',
                        'title': '1-Year Subscriber',
                        'description': '1-Year Subscriber',
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          if (url == 'https://api.frankerfacez.com/v1/badges/ids') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'badges': <Map<String, Object?>>[
                  <String, Object?>{
                    'id': 3,
                    'name': 'supporter',
                    'title': 'FFZ Supporter',
                    'color': '#755000',
                    'urls': <String, String>{
                      '1': 'https://cdn.ffz/badge/3/1',
                      '2': 'https://cdn.ffz/badge/3/2',
                      '4': 'https://cdn.ffz/badge/3/4',
                    },
                  },
                ],
                'users': <String, List<int>>{
                  '3': <int>[555],
                },
              }),
              200,
            );
          }
          if (url == 'https://api.frankerfacez.com/v1/room/id/777') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'room': <String, Object?>{
                  'mod_urls': <String, String>{
                    '1': 'https://cdn.ffz/room-mod/1',
                    '2': 'https://cdn.ffz/room-mod/2',
                    '4': 'https://cdn.ffz/room-mod/4',
                  },
                },
                'sets': <String, Object?>{},
              }),
              200,
            );
          }
          if (url == 'https://api.betterttv.net/3/cached/badges/twitch') {
            return http.Response(
              jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'providerId': '555',
                  'badge': <String, Object?>{
                    'type': 1,
                    'description': 'NightDev Developer',
                    'svg': 'https://cdn.betterttv.net/badges/developer.svg',
                  },
                },
              ]),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final registry = EmoteRegistry(
          httpClient: mockClient,
          enableEventApi: false,
          diskCache: diskCache,
          currentAccountProvider: _testAccount,
          devicePixelRatioProvider: () => 2.0,
          retryBaseDelay: Duration.zero,
        );
        addTearDown(registry.dispose);

        await registry.loadTwitchChannel('forsen', roomId: '777');
        expect(helixGlobalCalls, 1);
        expect(helixChannelCalls, 1);

        final badges = registry.resolveMessageBadges(
          channel: 'forsen',
          badgeRefs: const <BadgeRef>[
            BadgeRef(id: 'moderator', version: '1'),
            BadgeRef(id: 'subscriber', version: '12'),
            BadgeRef(id: 'unknown-badge', version: '99'),
            BadgeRef(id: 'bits', version: '1000'),
          ],
          badgeInfo: const <String, String>{'subscriber': '18'},
          userId: '555',
        );

        // Order: Twitch badges (with FFZ custom mod icon, unknown skipped)
        // followed by third-party user badges (FFZ supporter -> BTTV dev).
        expect(badges.map((b) => b.key).toList(), <String>[
          'moderator/1',
          'subscriber/12',
          'bits/1000',
          'ffz:3',
          'bttv:1',
        ]);
        // DPR 2.0 selects 2x URLs and applies FFZ custom channel mod badge.
        expect(badges[0].url, 'https://cdn.ffz/room-mod/2');
        expect(badges[1].url, 'https://cdn/sub12/2');
        expect(badges[1].description, 'Subscribed for 18 months');
        expect(badges[2].url, 'https://cdn/bits1000/2');
        expect(badges[3].url, 'https://cdn.ffz/badge/3/2');
        expect(badges[4].title, 'NightDev Developer');

        // Verify disk cache warms a second registry with zero network hits!
        // Let disk writes flush.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        var secondNetCalls = 0;
        final offlineRegistry = EmoteRegistry(
          httpClient: MockClient((req) async {
            if (req.url.host == 'api.twitch.tv') secondNetCalls++;
            return http.Response('{}', 500);
          }),
          enableEventApi: false,
          diskCache: diskCache,
          currentAccountProvider: _testAccount,
          devicePixelRatioProvider: () => 3.0,
          retryBaseDelay: Duration.zero,
        );
        addTearDown(offlineRegistry.dispose);
        await offlineRegistry.loadTwitchChannel('forsen', roomId: '777');
        expect(secondNetCalls, 0);
        // DPR 3.0 picks 4x URL from the cached Helix metadata!
        final cachedSub = offlineRegistry.resolveTwitchBadge(
          'forsen',
          'subscriber/12',
        );
        expect(cachedSub, isNotNull);
        expect(cachedSub!.url, 'https://cdn/sub12/3');
      },
    );

    test(
      'falls back to unofficial legacy badges.twitch.tv when Helix fails or signed out',
      () async {
        var helixAttempts = 0;
        var legacyGlobalHits = 0;
        var legacyChannelHits = 0;

        final mockClient = MockClient((req) async {
          final url = req.url.toString();
          if (url.startsWith('https://api.twitch.tv/helix/chat/badges')) {
            helixAttempts++;
            return http.Response('{"error":"Service Unavailable"}', 503);
          }
          if (url == 'https://badges.twitch.tv/v1/badges/global/display') {
            legacyGlobalHits++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'badge_sets': <String, Object?>{
                  'broadcaster': <String, Object?>{
                    'versions': <String, Object?>{
                      '1': <String, Object?>{
                        'image_url_1x': 'https://legacy/bc/1',
                        'image_url_2x': 'https://legacy/bc/2',
                        'image_url_4x': 'https://legacy/bc/3',
                        'title': 'Broadcaster',
                        'description': 'Broadcaster',
                      },
                    },
                  },
                },
              }),
              200,
            );
          }
          if (url ==
              'https://badges.twitch.tv/v1/badges/channels/888/display') {
            legacyChannelHits++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'badge_sets': <String, Object?>{
                  'subscriber': <String, Object?>{
                    'versions': <String, Object?>{
                      '0': <String, Object?>{
                        'image_url_1x': 'https://legacy/sub0/1',
                        'image_url_2x': 'https://legacy/sub0/2',
                        'title': 'Subscriber',
                      },
                    },
                  },
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final registry = EmoteRegistry(
          httpClient: mockClient,
          enableEventApi: false,
          currentAccountProvider: _testAccount,
          devicePixelRatioProvider: () => 1.0,
          retryBaseDelay: Duration.zero,
        );
        addTearDown(registry.dispose);

        await registry.loadTwitchChannel('lirik', roomId: '888');
        // Retried Helix on 503, then fell back cleanly to legacy endpoints.
        expect(helixAttempts, greaterThanOrEqualTo(2));
        expect(legacyGlobalHits, 1);
        expect(legacyChannelHits, 1);

        final bc = registry.resolveTwitchBadge('lirik', 'broadcaster/1');
        final sub = registry.resolveTwitchBadge('lirik', 'subscriber/0');
        expect(bc?.url, 'https://legacy/bc/1');
        expect(sub?.url, 'https://legacy/sub0/1');
      },
    );
  });

  group('USERSTATE own-role detection & Chatter List grouping', () {
    test(
      'USERSTATE marks own account as moderator in tab, local echo, and chatter list',
      () async {
        final transport = _FakeIrcTransport();
        final account = _testAccount();

        final registry = EmoteRegistry(
          httpClient: MockClient((req) async {
            if (req.url.toString() ==
                'https://api.twitch.tv/helix/chat/badges/global') {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'data': <Map<String, Object?>>[
                    <String, Object?>{
                      'set_id': 'moderator',
                      'versions': <Map<String, Object?>>[
                        <String, Object?>{
                          'id': '1',
                          'image_url_1x': 'https://cdn/mod/1',
                          'image_url_2x': 'https://cdn/mod/2',
                          'title': 'Moderator',
                        },
                      ],
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
          currentAccountProvider: () => account,
          retryBaseDelay: Duration.zero,
        );

        final irc = TwitchIrcClient(
          authProvider: () =>
              (accessToken: account.accessToken, username: account.login),
          socketConnector: (_) async => transport,
        );

        final storage = AppStorage(tokenStorage: SecureTokenStorage.memory());
        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            emoteRegistryProvider.overrideWithValue(registry),
            twitchIrcClientProvider.overrideWithValue(irc),
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                loggerOverride: AuthEventLogger(),
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await irc.dispose();
          registry.dispose();
        });

        await container.read(authControllerProvider.notifier).setAccount(account);
        await registry.ensureGlobalsLoaded();
        await irc.connect();

        final notifier = container.read(chatSessionProvider.notifier);
        notifier.openChannel('forsen', persist: false);
        final tab = container.read(chatSessionProvider).activeTab!;

        expect(tab.isOwnModerator, isFalse);
        expect(tab.canModerateChannel, isFalse);

        // Simulate Twitch sending USERSTATE after joining #forsen.
        transport.pushLine(
          '@badge-info=subscriber/6;badges=moderator/1,subscriber/6;'
          'color=#00AD03;display-name=ModUser;mod=1;subscriber=1 '
          ':tmi.twitch.tv USERSTATE #forsen',
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(tab.isOwnModerator, isTrue);
        expect(tab.isOwnSubscriber, isTrue);
        expect(tab.canModerateChannel, isTrue);
        expect(tab.ownChatterRole, ChatterRole.moderator);

        // Own account is already listed as moderator in recentChatters & merged
        // Helix chatter list (even when Helix broadcaster-only mod list is empty!).
        final merged = mergeHelixChattersPages(
          pages: const <List<HelixChatterRaw>>[
            <HelixChatterRaw>[
              HelixChatterRaw(
                userId: '555',
                userLogin: 'mod_user',
                userName: 'ModUser',
              ),
              HelixChatterRaw(
                userId: '101',
                userLogin: 'vip_viewer',
                userName: 'VipViewer',
              ),
              HelixChatterRaw(
                userId: '102',
                userLogin: 'plain_viewer',
                userName: 'PlainViewer',
              ),
            ],
          ],
          channelLogin: 'forsen',
          recentIndex: tab.recentChatters,
        );
        final selfEntry = merged.firstWhere((e) => e.login == 'mod_user');
        expect(selfEntry.role, ChatterRole.moderator);

        // Derive another chatter's VIP role from chat badges even if badge
        // images are not loaded yet (via rawBadgeRefs).
        transport.pushLine(
          '@badge-info=;badges=vip/1;color=#FF375F;display-name=VipViewer;'
          'mod=0;user-id=101 :vip_viewer!vip_viewer@vip_viewer.tmi.twitch.tv '
          'PRIVMSG #forsen :hi mods',
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(tab.recentChatters.lookup('vip_viewer')?.role, ChatterRole.vip);

        // Local echo carries own moderator badge, color, and role!
        final sent = notifier.sendActiveMessage('hello chat');
        expect(sent, isTrue);
        for (var i = 0;
            i < 25 && tab.buffer.messageAtReverseIndex(0)?.rawText != 'hello chat';
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final lastMsg = tab.buffer.messageAtReverseIndex(0)!;
        expect(lastMsg.isMod, isTrue);
        expect(lastMsg.isSub, isTrue);
        expect(lastMsg.badges.any((b) => b.key == 'moderator/1'), isTrue);
      },
    );
  });

  group('ChatMessageRow badge rendering & order (golden-free widget test)', () {
    testWidgets(
      'renders badges in exact order, respects showBadges, and displays hover tooltip',
      (tester) async {
        final cache = EmoteCache();
        final clock = SharedEmoteClock();
        final buffer = MessageBuffer();
        addTearDown(() {
          buffer.dispose();
          cache.dispose();
          clock.dispose();
        });

        const modBadge = ChatBadge(
          key: 'moderator/1',
          title: 'Moderator',
          url: 'memory://mod',
          description: 'Channel Moderator',
        );
        const subBadge = ChatBadge(
          key: 'subscriber/12',
          title: '1-Year Subscriber',
          url: 'memory://sub12',
          description: 'Subscribed for 18 months',
        );
        const sevenTvBadge = ChatBadge(
          key: '7tv:abc',
          title: '7TV Supporter',
          url: 'memory://7tv_abc',
          description: '7TV',
          provider: BadgeProvider.sevenTv,
        );

        cache.putDecoded(
          modBadge.cacheKey,
          await _makeDecoded(tester, modBadge.cacheKey),
        );
        cache.putDecoded(
          subBadge.cacheKey,
          await _makeDecoded(tester, subBadge.cacheKey),
        );
        cache.putDecoded(
          sevenTvBadge.cacheKey,
          await _makeDecoded(tester, sevenTvBadge.cacheKey),
        );

        final msg = ChatMessage(
          id: 'm_badges',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '555',
          username: 'mod_user',
          displayName: 'ModUser',
          rawText: 'hello world',
          segments: const <MessageSegment>[TextSegment('hello world')],
          timestamp: DateTime(2026, 1, 1, 12),
          badges: const <ChatBadge>[modBadge, subBadge, sevenTvBadge],
          isMod: true,
          isSub: true,
        );
        buffer.addAllImmediate(<ChatMessage>[msg]);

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

        final badgeWidgets = tester
            .widgetList<AnimatedEmoteWidget>(find.byType(AnimatedEmoteWidget))
            .toList();
        expect(badgeWidgets.length, 3);
        expect(
          badgeWidgets.map((w) => (w.hoverData! as ChatBadge).key).toList(),
          <String>['moderator/1', 'subscriber/12', '7tv:abc'],
        );

        // Verify left-to-right visual order matches badge list order.
        final centers = <double>[
          for (var i = 0; i < 3; i++)
            tester.getCenter(find.byType(AnimatedEmoteWidget).at(i)).dx,
        ];
        expect(centers[0], lessThan(centers[1]));
        expect(centers[1], lessThan(centers[2]));

        // Hover second badge -> tooltip shows title + badge-info description!
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(
          tester.getCenter(find.byType(AnimatedEmoteWidget).at(1)),
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          find.byKey(const ValueKey<String>('badge-hover-tooltip-card')),
          findsOneWidget,
        );
        expect(find.text('1-Year Subscriber'), findsOneWidget);
        expect(find.text('Subscribed for 18 months'), findsOneWidget);

        await gesture.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 200));

        // Setting showBadges: false hides all badges.
        await tester.pumpWidget(
          _wrapApp(
            ChatMessageRow(
              message: msg,
              rowIndex: 0,
              emoteCache: cache,
              emoteClock: clock,
              showBadges: false,
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AnimatedEmoteWidget), findsNothing);
      },
    );
  });
}
