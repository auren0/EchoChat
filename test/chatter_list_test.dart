import 'dart:async';
import 'dart:convert';

import 'package:echochat/chat/models/badge.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/chatter_list.dart';
import 'package:echochat/chat/screens/home_screen.dart';
import 'package:echochat/chat/services/slash_command_service.dart';
import 'package:echochat/chat/services/twitch_auth_service.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/chat/widgets/chatter_list_panel.dart';
import 'package:echochat/core/motion/echochat_motion.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

ChatMessage _msg({
  required String username,
  String? displayName,
  String userId = '',
  List<ChatBadge> badges = const <ChatBadge>[],
  bool isMod = false,
  bool isSystem = false,
  Color? userColor,
}) {
  return ChatMessage(
    id: 'm_$username',
    platform: ChatPlatform.twitch,
    channel: 'forsen',
    userId: userId,
    username: username,
    displayName: displayName ?? username,
    rawText: 'hello',
    segments: const <MessageSegment>[TextSegment('hello')],
    timestamp: DateTime(2026, 1, 1, 12),
    badges: badges,
    isMod: isMod,
    isSystem: isSystem,
    userColor: userColor,
  );
}

void main() {
  group('ChatterList grouping, sorting, and search filtering', () {
    test('groups by role in priority order and sorts alphabetically', () {
      final entries = <ChatterEntry>[
        const ChatterEntry(
          login: 'zoe',
          displayName: 'Zoe',
        ),
        const ChatterEntry(
          login: 'mod_b',
          displayName: 'ModBeta',
          role: ChatterRole.moderator,
        ),
        const ChatterEntry(
          login: 'vip1',
          displayName: 'VipOne',
          role: ChatterRole.vip,
        ),
        const ChatterEntry(
          login: 'forsen',
          displayName: 'forsen',
          role: ChatterRole.broadcaster,
        ),
        const ChatterEntry(
          login: 'alpha',
          displayName: 'alpha',
        ),
        const ChatterEntry(
          login: 'mod_a',
          displayName: 'modAlpha',
          role: ChatterRole.moderator,
        ),
        const ChatterEntry(
          login: 'staff_x',
          displayName: 'StaffX',
          role: ChatterRole.staff,
        ),
      ];

      final items = buildChatterListItems(entries);
      // Expected order: Broadcaster(1), Staff(1), Moderators(2), VIPs(1), Chatters(2)
      final headers = items.whereType<ChatterSectionHeaderItem>().toList();
      expect(headers.map((h) => h.role).toList(), <ChatterRole>[
        ChatterRole.broadcaster,
        ChatterRole.staff,
        ChatterRole.moderator,
        ChatterRole.vip,
        ChatterRole.chatter,
      ]);
      expect(headers.map((h) => h.count).toList(), <int>[1, 1, 2, 1, 2]);

      final users = items
          .whereType<ChatterUserItem>()
          .map((u) => u.entry.login)
          .toList();
      expect(users, <String>[
        'forsen',
        'staff_x',
        'mod_a',
        'mod_b',
        'vip1',
        'alpha',
        'zoe',
      ]);
    });

    test('omits empty sections (e.g. no staff present)', () {
      final items = buildChatterListItems(const <ChatterEntry>[
        ChatterEntry(
          login: 'viewer1',
          displayName: 'Viewer1',
        ),
      ]);
      expect(items.length, 2);
      expect((items.first as ChatterSectionHeaderItem).role, ChatterRole.chatter);
    });

    test('filters case-insensitively on displayName and login', () {
      const entries = <ChatterEntry>[
        ChatterEntry(
          login: 'xqc',
          displayName: 'xQc',
          role: ChatterRole.broadcaster,
        ),
        ChatterEntry(
          login: 'nightbot',
          displayName: 'Nightbot',
          role: ChatterRole.moderator,
        ),
        ChatterEntry(
          login: 'kanji_user',
          displayName: '日本語ユーザー',
        ),
      ];

      final byDisplay = buildChatterListItems(entries, query: 'NIGHT');
      final users1 = byDisplay.whereType<ChatterUserItem>().toList();
      expect(users1.length, 1);
      expect(users1.first.entry.login, 'nightbot');

      final byLogin = buildChatterListItems(entries, query: 'KANJI');
      final users2 = byLogin.whereType<ChatterUserItem>().toList();
      expect(users2.length, 1);
      expect(users2.first.entry.login, 'kanji_user');

      final none = buildChatterListItems(entries, query: 'doesnotexist');
      expect(none, isEmpty);
    });
  });

  group('RecentChattersIndex', () {
    test('deduplicates by login, derives roles from badges, and upgrades role', () {
      final index = RecentChattersIndex(capacity: 100);
      index.recordMessage(
        _msg(username: 'system', isSystem: true),
        channelLogin: 'forsen',
      );
      expect(index.length, 0);

      index.recordMessage(
        _msg(username: 'Alice', displayName: 'Alice', userId: '1'),
        channelLogin: 'forsen',
      );
      expect(index.lookup('alice')?.role, ChatterRole.chatter);

      // Same user later seen with VIP badge upgrades role without duplicating.
      index.recordMessage(
        _msg(
          username: 'alice',
          displayName: 'Alice',
          userId: '1',
          badges: const <ChatBadge>[
            ChatBadge(key: 'vip/1', title: 'VIP', url: ''),
          ],
        ),
        channelLogin: 'forsen',
      );
      expect(index.length, 1);
      expect(index.lookup('alice')?.role, ChatterRole.vip);

      // Broadcaster, staff, moderator badges.
      index.recordMessage(
        _msg(username: 'forsen', displayName: 'forsen', userId: '10'),
        channelLogin: 'forsen',
      );
      index.recordMessage(
        _msg(
          username: 'admin1',
          badges: const <ChatBadge>[
            ChatBadge(key: 'staff/1', title: 'Staff', url: ''),
          ],
        ),
        channelLogin: 'forsen',
      );
      index.recordMessage(
        _msg(username: 'mod1', isMod: true),
        channelLogin: 'forsen',
      );

      expect(index.lookup('forsen')?.role, ChatterRole.broadcaster);
      expect(index.lookup('admin1')?.role, ChatterRole.staff);
      expect(index.lookup('mod1')?.role, ChatterRole.moderator);
    });
  });

  group('Pagination merge & Helix fallback', () {
    test('mergeHelixChattersPages deduplicates across pages and applies roles', () {
      final recent = RecentChattersIndex()
        ..recordMessage(
          _msg(
            username: 'staff_bob',
            displayName: 'StaffBob',
            userColor: const Color(0xFF112233),
            badges: const <ChatBadge>[
              ChatBadge(key: 'staff/1', title: 'Staff', url: ''),
            ],
          ),
          channelLogin: 'forsen',
        );

      final merged = mergeHelixChattersPages(
        pages: const <List<HelixChatterRaw>>[
          <HelixChatterRaw>[
            HelixChatterRaw(
              userId: '1',
              userLogin: 'forsen',
              userName: 'forsen',
            ),
            HelixChatterRaw(
              userId: '2',
              userLogin: 'moduser',
              userName: 'ModUser',
            ),
            HelixChatterRaw(
              userId: '3',
              userLogin: 'vipuser',
              userName: 'VipUser',
            ),
          ],
          <HelixChatterRaw>[
            // Duplicate across pages should be deduplicated.
            HelixChatterRaw(
              userId: '2',
              userLogin: 'moduser',
              userName: 'ModUser',
            ),
            HelixChatterRaw(
              userId: '4',
              userLogin: 'staff_bob',
              userName: 'StaffBob',
            ),
            HelixChatterRaw(
              userId: '5',
              userLogin: 'regular',
              userName: 'Regular',
            ),
          ],
        ],
        channelLogin: 'forsen',
        broadcasterId: '1',
        moderatorIds: const <String>{'2'},
        vipIds: const <String>{'3'},
        recentIndex: recent,
      );

      final byLogin = <String, ChatterEntry>{
        for (final e in merged) e.login: e,
      };
      expect(byLogin.length, 5);
      expect(byLogin['forsen']?.role, ChatterRole.broadcaster);
      expect(byLogin['moduser']?.role, ChatterRole.moderator);
      expect(byLogin['vipuser']?.role, ChatterRole.vip);
      expect(byLogin['staff_bob']?.role, ChatterRole.staff);
      expect(byLogin['staff_bob']?.userColor, const Color(0xFF112233));
      expect(byLogin['regular']?.role, ChatterRole.chatter);
    });

    test('Helix paginates chatters + roles and respects total cap', () async {
      final requests = <Uri>[];
      final mockClient = MockClient((req) async {
        requests.add(req.url);
        if (req.url.path == '/helix/chat/chatters') {
          final after = req.url.queryParameters['after'];
          if (after == null) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, String>>[
                  <String, String>{
                    'user_id': '100',
                    'user_login': 'broadcaster1',
                    'user_name': 'Broadcaster1',
                  },
                  <String, String>{
                    'user_id': '200',
                    'user_login': 'mod_one',
                    'user_name': 'ModOne',
                  },
                ],
                'pagination': <String, String>{'cursor': 'page2'},
                'total': 5,
              }),
              200,
              headers: const <String, String>{'ratelimit-remaining': '700'},
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, String>>[
                <String, String>{
                  'user_id': '300',
                  'user_login': 'vip_one',
                  'user_name': 'VipOne',
                },
                <String, String>{
                  'user_id': '400',
                  'user_login': 'viewer_one',
                  'user_name': 'ViewerOne',
                },
              ],
              'pagination': const <String, Object?>{},
              'total': 5,
            }),
            200,
          );
        }
        if (req.url.path == '/helix/moderation/moderators') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, String>>[
                <String, String>{'user_id': '200', 'user_login': 'mod_one'},
              ],
              'pagination': const <String, Object?>{},
            }),
            200,
          );
        }
        if (req.url.path == '/helix/channels/vips') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, String>>[
                <String, String>{'user_id': '300', 'user_login': 'vip_one'},
              ],
              'pagination': const <String, Object?>{},
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final helix = TwitchHelixService(httpClient: mockClient);
      addTearDown(helix.dispose);

      const broadcasterAccount = AuthAccount(
        accessToken: 'tok',
        clientId: 'cid',
        userId: '100',
        login: 'broadcaster1',
        displayName: 'Broadcaster1',
        scopes: <String>[
          'moderator:read:chatters',
          'channel:manage:moderators',
          'channel:manage:vips',
        ],
      );

      final snap = await helix.fetchChatterListSnapshot(
        platform: ChatPlatform.twitch,
        channelLogin: 'broadcaster1',
        broadcasterId: '100',
        account: broadcasterAccount,
        recentIndex: RecentChattersIndex(),
        pageDelay: Duration.zero,
      );

      expect(snap.source, ChatterListSource.helix);
      expect(snap.entries.length, 4);
      expect(snap.totalReported, 5);
      final roles = <String, ChatterRole>{
        for (final e in snap.entries) e.login: e.role,
      };
      expect(roles['broadcaster1'], ChatterRole.broadcaster);
      expect(roles['mod_one'], ChatterRole.moderator);
      expect(roles['vip_one'], ChatterRole.vip);
      expect(roles['viewer_one'], ChatterRole.chatter);
      expect(
        requests.where((u) => u.path == '/helix/chat/chatters').length,
        2,
      );
    });

    test('falls back to recent chatters on 403, missing scope, and Kick', () async {
      final recent = RecentChattersIndex()
        ..recordMessage(
          _msg(username: 'lurker1', displayName: 'Lurker1'),
          channelLogin: 'forsen',
        );

      final mock403 = MockClient(
        (_) async => http.Response('{"message":"not a moderator"}', 403),
      );
      final helix = TwitchHelixService(httpClient: mock403);
      addTearDown(helix.dispose);

      // 1. Kick fallback
      final kickSnap = await helix.fetchChatterListSnapshot(
        platform: ChatPlatform.kick,
        channelLogin: 'xqc',
        recentIndex: recent,
      );
      expect(kickSnap.source, ChatterListSource.recentFallback);
      expect(kickSnap.fallbackReason, ChatterFallbackReason.kickPlatform);
      expect(kickSnap.entries.length, 1);

      // 2. Missing scope fallback
      const missingScopeAcc = AuthAccount(
        accessToken: 'tok',
        clientId: 'cid',
        userId: '999',
        login: 'viewer',
        displayName: 'Viewer',
        scopes: <String>['chat:read'],
      );
      final scopeSnap = await helix.fetchChatterListSnapshot(
        platform: ChatPlatform.twitch,
        channelLogin: 'forsen',
        broadcasterId: '100',
        account: missingScopeAcc,
        recentIndex: recent,
      );
      expect(scopeSnap.source, ChatterListSource.recentFallback);
      expect(scopeSnap.fallbackReason, ChatterFallbackReason.missingScope);

      // 3. 403 Not Moderator fallback
      const viewerAcc = AuthAccount(
        accessToken: 'tok',
        clientId: 'cid',
        userId: '999',
        login: 'viewer',
        displayName: 'Viewer',
        scopes: <String>['moderator:read:chatters'],
      );
      final modSnap = await helix.fetchChatterListSnapshot(
        platform: ChatPlatform.twitch,
        channelLogin: 'forsen',
        broadcasterId: '100',
        account: viewerAcc,
        recentIndex: recent,
        pageDelay: Duration.zero,
      );
      expect(modSnap.source, ChatterListSource.recentFallback);
      expect(modSnap.fallbackReason, ChatterFallbackReason.notModerator);
      expect(modSnap.entries.single.login, 'lurker1');
    });

    test('auth scopes include moderator:read:chatters and /chatters command is registered', () {
      expect(TwitchAuthService.scopes, contains('moderator:read:chatters'));
      expect(SlashCommandService.find('chatters'), isNotNull);
    });
  });

  group('ChatterListPanel widget', () {
    testWidgets('renders sections, filters live, and triggers user selection', (
      tester,
    ) async {
      final tab = ChannelTabSession(
        platform: ChatPlatform.twitch,
        channel: 'forsen',
      );
      addTearDown(tab.buffer.dispose);

      ChatterEntry? tapped;
      final snap = ChatterListSnapshot(
        entries: const <ChatterEntry>[
          ChatterEntry(
            login: 'forsen',
            displayName: 'forsen',
            role: ChatterRole.broadcaster,
          ),
          ChatterEntry(
            login: 'pajbot',
            displayName: 'pajbot',
            role: ChatterRole.moderator,
          ),
          ChatterEntry(
            login: 'baj123',
            displayName: 'Baj123',
          ),
        ],
        source: ChatterListSource.recentFallback,
        fallbackReason: ChatterFallbackReason.notModerator,
        updatedAt: DateTime(2026, 1, 1, 14, 30, 5),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: EchoChatTheme.build(brightness: Brightness.dark),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 600,
                child: ChatterListPanel(
                  tab: tab,
                  initialSnapshot: snap,
                  onClose: () {},
                  onSelectUser: (e) => tapped = e,
                  onMentionUser: (_) {},
                  onCopyUsername: (_) {},
                  onOpenAccountSettings: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chatters - forsen'), findsOneWidget);
      expect(find.text('pajbot'), findsOneWidget);
      expect(find.text('Baj123'), findsOneWidget);
      expect(find.textContaining('recent chatters'), findsOneWidget);

      // Filter live by search query
      await tester.enterText(find.byType(TextField), 'paj');
      await tester.pumpAndSettle();
      expect(find.text('pajbot'), findsOneWidget);
      expect(find.text('Baj123'), findsNothing);

      // Tap chatter row -> triggers user card callback
      await tester.tap(find.text('pajbot'));
      await tester.pump();
      expect(tapped?.login, 'pajbot');
    });

    testWidgets(
      'loading shows only skeleton (no empty text or Loading list text), then transitions cleanly to loaded, empty, or error',
      (tester) async {
        final tab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
        );
        addTearDown(tab.buffer.dispose);

        final completer = Completer<ChatterListSnapshot>();
        await tester.pumpWidget(
          ProviderScope(
            child: EchoChatMotionScope(
              level: AnimationLevel.off,
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: EchoChatTheme.build(brightness: Brightness.dark),
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 600,
                    child: ChatterListPanel(
                      tab: tab,
                      customLoader: () => completer.future,
                      onClose: () {},
                      onSelectUser: (_) {},
                      onMentionUser: (_) {},
                      onCopyUsername: (_) {},
                      onOpenAccountSettings: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Loading state: skeleton only, NO empty text, NO extra "Loading chatters…"
        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsOneWidget);
        expect(find.byType(EchoChatShimmerBox), findsWidgets);
        expect(find.text('No chatters seen yet.'), findsNothing);
        expect(find.text('Loading chatters…'), findsNothing);
        expect(find.textContaining('Loading'), findsNothing);

        final dividerTopWhileLoading = tester.getTopLeft(find.byType(Divider)).dy;

        // Complete with loaded chatters -> skeleton disappears, users appear
        completer.complete(
          ChatterListSnapshot(
            entries: const <ChatterEntry>[
              ChatterEntry(
                login: 'forsen',
                displayName: 'forsen',
                role: ChatterRole.broadcaster,
              ),
            ],
            source: ChatterListSource.helix,
            updatedAt: DateTime(2026, 1, 1, 12),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsNothing);
        expect(find.text('forsen'), findsOneWidget);
        expect(find.text('No chatters seen yet.'), findsNothing);
        // Header + search + meta heights remain constant -> Divider did not jump!
        expect(
          tester.getTopLeft(find.byType(Divider)).dy,
          closeTo(dividerTopWhileLoading, 0.5),
        );
      },
    );

    testWidgets(
      'transitions cleanly from loading to empty state with zero simultaneous states',
      (tester) async {
        final tab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'quietchannel',
        );
        addTearDown(tab.buffer.dispose);

        final completer = Completer<ChatterListSnapshot>();
        await tester.pumpWidget(
          ProviderScope(
            child: EchoChatMotionScope(
              level: AnimationLevel.off,
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: EchoChatTheme.build(brightness: Brightness.dark),
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 600,
                    child: ChatterListPanel(
                      tab: tab,
                      customLoader: () => completer.future,
                      onClose: () {},
                      onSelectUser: (_) {},
                      onMentionUser: (_) {},
                      onCopyUsername: (_) {},
                      onOpenAccountSettings: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('chatters-empty')), findsNothing);

        completer.complete(
          ChatterListSnapshot(
            entries: const <ChatterEntry>[],
            source: ChatterListSource.helix,
            updatedAt: DateTime(2026, 1, 1, 12),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsNothing);
        expect(find.byKey(const ValueKey<String>('chatters-empty')), findsOneWidget);
        expect(find.text('No chatters seen yet.'), findsOneWidget);
      },
    );

    testWidgets(
      'fallback banner reserves space from first paint so list does not jump after loading',
      (tester) async {
        final tab = ChannelTabSession(
          platform: ChatPlatform.kick,
          channel: 'xqc',
        );
        addTearDown(tab.buffer.dispose);

        // Signed-out / Kick fallback is predicted synchronously before first paint.
        await tester.pumpWidget(
          ProviderScope(
            child: EchoChatMotionScope(
              level: AnimationLevel.off,
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: EchoChatTheme.build(brightness: Brightness.dark),
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 600,
                    child: ChatterListPanel(
                      tab: tab,
                      onClose: () {},
                      onSelectUser: (_) {},
                      onMentionUser: (_) {},
                      onCopyUsername: (_) {},
                      onOpenAccountSettings: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // First frame (while loading): Kick fallback banner is ALREADY rendered.
        final dividerTopFrame0 = tester.getTopLeft(find.byType(Divider)).dy;
        expect(find.textContaining('Kick'), findsOneWidget);

        await tester.pumpAndSettle();

        // After loading completes: Divider Y-position did not jump at all!
        final dividerTopSettled = tester.getTopLeft(find.byType(Divider)).dy;
        expect(dividerTopSettled, closeTo(dividerTopFrame0, 0.5));
      },
    );

    testWidgets(
      'closed chatter panel adds zero widgets or listeners to HomeScreen tree',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
        );
        tab.recentChatters.recordMessage(
          _msg(username: 'forsen', displayName: 'forsen'),
          channelLogin: 'forsen',
        );
        addTearDown(tab.buffer.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <dynamic>[
              settingsProvider.overrideWith(_TestSettingsNotifier.new),
              chatSessionProvider.overrideWith(
                () => _TestSessionNotifier(tab),
              ),
            ].cast(),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: EchoChatTheme.build(brightness: Brightness.dark),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Closed panel must mount zero drawer/panel/clip/overflow widgets.
        expect(find.byType(ChatterListPanel), findsNothing);
        expect(find.byType(ChatterListDrawer), findsNothing);
        expect(find.byType(OverflowBox), findsNothing);

        // ChatView must be isolated inside a RepaintBoundary.
        expect(
          find.ancestor(
            of: find.byType(ChatView),
            matching: find.byType(RepaintBoundary),
          ),
          findsWidgets,
        );

        // The Row hosting ChatView must contain ONLY the chat view when closed.
        final chatRow = tester.widget<Row>(
          find
              .ancestor(
                of: find.byType(ChatView),
                matching: find.byType(Row),
              )
              .first,
        );
        expect(chatRow.children.length, 1);

        // Snapshot widget/element count when closed.
        final closedElementCount = tester.allElements.length;

        // 2. Open the chatter list panel via header button.
        await tester.tap(find.byIcon(FluentIcons.people_20_regular));
        await tester.pumpAndSettle();

        expect(find.byType(ChatterListDrawer), findsOneWidget);
        expect(find.byType(ChatterListPanel), findsOneWidget);

        // Settled open drawer must be isolated in a RepaintBoundary with no
        // permanent Opacity or ClipRect layer wrapper.
        expect(
          find.descendant(
            of: find.byType(ChatterListDrawer),
            matching: find.byType(RepaintBoundary),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: find.byType(ChatterListDrawer),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        // 3. Close the panel and settle -> completely unmounted, zero leftover
        // widgets or listeners.
        await tester.tap(find.byIcon(FluentIcons.people_20_regular).first);
        await tester.pumpAndSettle();

        expect(find.byType(ChatterListPanel), findsNothing);
        expect(find.byType(ChatterListDrawer), findsNothing);
        expect(find.byType(OverflowBox), findsNothing);
        final reopenedRow = tester.widget<Row>(
          find
              .ancestor(
                of: find.byType(ChatView),
                matching: find.byType(Row),
              )
              .first,
        );
        expect(reopenedRow.children.length, 1);
        expect(tester.allElements.length, closedElementCount);
      },
    );

    test(
      'TwitchHelixService deduplicates in-flight chatter fetches and serves short cache unless forceRefresh',
      () async {
        var chattersRequests = 0;
        final gate = Completer<void>();
        final mockClient = MockClient((req) async {
          if (req.url.path == '/helix/chat/chatters') {
            chattersRequests++;
            if (chattersRequests == 1) {
              await gate.future;
            }
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, String>>[
                  <String, String>{
                    'user_id': '200',
                    'user_login': 'pajbot',
                    'user_name': 'pajbot',
                  },
                ],
                'pagination': const <String, Object?>{},
                'total': 1,
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': const <Object?>[],
              'pagination': const <String, Object?>{},
            }),
            200,
          );
        });

        final helix = TwitchHelixService(httpClient: mockClient);
        addTearDown(helix.dispose);

        const modAccount = AuthAccount(
          accessToken: 'tok1',
          clientId: 'cid',
          userId: '999',
          login: 'moduser',
          displayName: 'ModUser',
          scopes: <String>['moderator:read:chatters'],
        );
        final recent = RecentChattersIndex();

        // Two concurrent calls share the exact same in-flight request.
        final f1 = helix.fetchChatterListSnapshot(
          platform: ChatPlatform.twitch,
          channelLogin: 'forsen',
          broadcasterId: '100',
          account: modAccount,
          recentIndex: recent,
          pageDelay: Duration.zero,
        );
        final f2 = helix.fetchChatterListSnapshot(
          platform: ChatPlatform.twitch,
          channelLogin: 'forsen',
          broadcasterId: '100',
          account: modAccount,
          recentIndex: recent,
          pageDelay: Duration.zero,
        );
        gate.complete();
        final results = await Future.wait<ChatterListSnapshot>(<Future<ChatterListSnapshot>>[f1, f2]);
        expect(chattersRequests, 1);
        expect(results[0].entries.single.login, 'pajbot');
        expect(results[1].entries.single.login, 'pajbot');

        // Immediate follow-up hits short cache (still 1 request).
        await helix.fetchChatterListSnapshot(
          platform: ChatPlatform.twitch,
          channelLogin: 'forsen',
          broadcasterId: '100',
          account: modAccount,
          recentIndex: recent,
          pageDelay: Duration.zero,
        );
        expect(chattersRequests, 1);

        // Explicit forceRefresh triggers exactly one more request.
        await helix.fetchChatterListSnapshot(
          platform: ChatPlatform.twitch,
          channelLogin: 'forsen',
          broadcasterId: '100',
          account: modAccount,
          recentIndex: recent,
          pageDelay: Duration.zero,
          forceRefresh: true,
        );
        expect(chattersRequests, 2);
      },
    );

    testWidgets(
      'opening animated drawer triggers exactly one Helix request across auth refreshes, chat messages, rebuilds, and close; manual refresh triggers one more without re-animating unchanged rows',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var helixChattersRequests = 0;
        final mockClient = MockClient((req) async {
          if (req.url.path == '/helix/chat/chatters') {
            helixChattersRequests++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, String>>[
                  <String, String>{
                    'user_id': '100',
                    'user_login': 'forsen',
                    'user_name': 'forsen',
                  },
                  <String, String>{
                    'user_id': '200',
                    'user_login': 'pajbot',
                    'user_name': 'pajbot',
                  },
                ],
                'pagination': const <String, Object?>{},
                'total': 2,
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': const <Object?>[],
              'pagination': const <String, Object?>{},
            }),
            200,
          );
        });

        final helix = TwitchHelixService(httpClient: mockClient);
        addTearDown(helix.dispose);

        final tab = ChannelTabSession(
          platform: ChatPlatform.twitch,
          channel: 'forsen',
        )..roomId = '100';
        addTearDown(tab.buffer.dispose);

        const initialAccount = AuthAccount(
          accessToken: 'token_v1',
          clientId: 'cid',
          userId: '999',
          login: 'modviewer',
          displayName: 'ModViewer',
          scopes: <String>['moderator:read:chatters'],
        );

        late _TestAuthNotifier authNotifier;
        late _TestSessionNotifier sessionNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: <dynamic>[
              settingsProvider.overrideWith(_TestSettingsNotifier.new),
              twitchHelixServiceProvider.overrideWithValue(helix),
              authControllerProvider.overrideWith(() {
                authNotifier = _TestAuthNotifier(initialAccount);
                return authNotifier;
              }),
              chatSessionProvider.overrideWith(() {
                sessionNotifier = _TestSessionNotifier(tab);
                return sessionNotifier;
              }),
            ].cast(),
            child: EchoChatMotionScope(
              // Use full animations so ChatterListDrawer actually runs its
              // open/close controller and disposes it on settle!
              level: AnimationLevel.full,
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: EchoChatTheme.build(brightness: Brightness.dark),
                home: const HomeScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(helixChattersRequests, 0);

        // 1. Open chatter list panel via header button (runs full drawer open animation).
        await tester.tap(find.byIcon(FluentIcons.people_20_regular));
        await tester.pumpAndSettle();

        // Must have fired EXACTLY ONE Helix chatters request (drawer settle
        // must NOT remount ChatterListPanel or re-trigger fetch).
        expect(helixChattersRequests, 1);
        expect(find.byKey(const ValueKey<String>('chatter-user-pajbot')), findsOneWidget);

        final pajbotElementBefore = tester.element(
          find.byKey(const ValueKey<String>('chatter-user-pajbot')),
        );
        final updatedLabelFinder = find.textContaining('Updated ');
        expect(updatedLabelFinder, findsOneWidget);
        final initialUpdatedText = tester.widget<Text>(updatedLabelFinder).data;

        // 2. Simulate auth token refresh, incoming chat messages, and parent rebuilds.
        authNotifier.emitRefresh(
          const AuthAccount(
            accessToken: 'token_v2',
            clientId: 'cid',
            userId: '999',
            login: 'modviewer',
            displayName: 'ModViewer',
            scopes: <String>['moderator:read:chatters'],
          ),
        );
        for (var i = 0; i < 5; i++) {
          final m = _msg(username: 'chatter_$i', displayName: 'Chatter$i');
          tab.buffer.enqueue(m);
          tab.recentChatters.recordMessage(m, channelLogin: 'forsen');
        }
        sessionNotifier.bumpRevision();
        await tester.pumpAndSettle();

        // Still EXACTLY ONE Helix request, unchanged Updated-at label, and
        // unchanged chatter row keeps its exact Element identity.
        expect(helixChattersRequests, 1);
        expect(tester.widget<Text>(updatedLabelFinder).data, initialUpdatedText);
        final pajbotElementAfterNoise = tester.element(
          find.byKey(const ValueKey<String>('chatter-user-pajbot')),
        );
        expect(identical(pajbotElementBefore, pajbotElementAfterNoise), isTrue);

        // 3. Tap manual Refresh button -> triggers EXACTLY ONE additional request.
        await tester.tap(find.byIcon(FluentIcons.arrow_clockwise_20_regular));
        await tester.pumpAndSettle();

        expect(helixChattersRequests, 2);
        final pajbotElementAfterRefresh = tester.element(
          find.byKey(const ValueKey<String>('chatter-user-pajbot')),
        );
        expect(identical(pajbotElementBefore, pajbotElementAfterRefresh), isTrue);

        // 4. Close animated drawer -> must NOT remount or fire any extra request.
        await tester.tap(find.byIcon(FluentIcons.people_20_regular).first);
        await tester.pumpAndSettle();

        expect(helixChattersRequests, 2);
        expect(find.byType(ChatterListPanel), findsNothing);
      },
    );

    testWidgets(
      'recent-chatters fallback updates quietly in batches without skeleton re-entry or changing Updated at',
      (tester) async {
        final tab = ChannelTabSession(
          platform: ChatPlatform.kick,
          channel: 'xqc',
        );
        tab.recentChatters.recordMessage(
          _msg(username: 'initial_user', displayName: 'InitialUser'),
          channelLogin: 'xqc',
        );
        addTearDown(tab.buffer.dispose);

        await tester.pumpWidget(
          ProviderScope(
            child: EchoChatMotionScope(
              level: AnimationLevel.off,
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: EchoChatTheme.build(brightness: Brightness.dark),
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 600,
                    child: ChatterListPanel(
                      tab: tab,
                      onClose: () {},
                      onSelectUser: (_) {},
                      onMentionUser: (_) {},
                      onCopyUsername: (_) {},
                      onOpenAccountSettings: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('chatter-user-initial_user')), findsOneWidget);
        final initialEl = tester.element(
          find.byKey(const ValueKey<String>('chatter-user-initial_user')),
        );
        final updatedBefore = tester
            .widget<Text>(find.textContaining('Updated '))
            .data;

        // Burst incoming chatters into RecentChattersIndex.
        tab.recentChatters.recordMessage(
          _msg(username: 'new_viewer_1', displayName: 'NewViewer1'),
          channelLogin: 'xqc',
        );
        tab.recentChatters.recordMessage(
          _msg(username: 'new_viewer_2', displayName: 'NewViewer2'),
          channelLogin: 'xqc',
        );

        // Immediately after burst (inside batch window): no skeleton re-entry.
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsNothing);

        // After batch window completes: new users appear quietly, Updated-at
        // stays unchanged, and existing row element is preserved.
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const ValueKey<String>('chatters-loading')), findsNothing);
        expect(find.text('NewViewer1'), findsOneWidget);
        expect(find.text('NewViewer2'), findsOneWidget);
        expect(
          tester.widget<Text>(find.textContaining('Updated ')).data,
          updatedBefore,
        );
        expect(
          identical(
            initialEl,
            tester.element(find.byKey(const ValueKey<String>('chatter-user-initial_user'))),
          ),
          isTrue,
        );
      },
    );
  });
}

class _TestSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _TestAuthNotifier extends AuthController {
  _TestAuthNotifier(this._initial);

  final AuthAccount _initial;

  @override
  AuthState build() => AuthState(account: _initial);

  void emitRefresh(AuthAccount updated) {
    state = state.copyWith(account: updated);
  }
}

class _TestSessionNotifier extends ChatSessionNotifier {
  _TestSessionNotifier(this._tab);

  final ChannelTabSession _tab;

  @override
  ChatSessionState build() =>
      ChatSessionState(tabs: <ChannelTabSession>[_tab]);

  void bumpRevision() {
    state = state.copyWith(revision: state.revision + 1);
  }
}
