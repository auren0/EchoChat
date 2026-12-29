import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/services/twitch_auth_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/channel_tab_bar.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/chat/widgets/twitch_device_login_dialog.dart';
import 'package:echochat/core/logging/auth_event_logger.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/core/storage/secure_token_storage.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryAppStorage extends AppStorage {
  _MemoryAppStorage() : super(tokenStorage: SecureTokenStorage.memory());

  @override
  Future<AppSettings> load() async => const AppSettings();

  @override
  Future<void> saveSettingsOnly(AppSettings settings) async {}

  @override
  Future<void> saveAccount(AuthAccount account) async {}

  @override
  Future<void> setActiveAccountId(
    String? activeAccountId, {
    required List<AuthAccount> allAccounts,
  }) async {}

  @override
  Future<void> removeAccount(
    String accountId, {
    required List<AuthAccount> remainingAccounts,
    String? nextActiveAccountId,
  }) async {}

  @override
  Future<void> clearAccount() async {}
}

class _FakeIrcTransport implements IrcSocketTransport {
  final StreamController<dynamic> incoming =
      StreamController<dynamic>.broadcast();
  final List<String> sentLines = <String>[];
  bool closed = false;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  void add(String data) => sentLines.add(data.trim());

  void pushLine(String line) {
    if (!incoming.isClosed) incoming.add('$line\r\n');
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) await incoming.close();
  }
}

AuthAccount _makeAccount({
  required String id,
  required String login,
  required String displayName,
  required String accessToken,
  required String refreshToken,
  DateTime? expiresAt,
}) {
  return AuthAccount(
    accessToken: accessToken,
    refreshToken: refreshToken,
    clientId: 'cid_multi',
    userId: id,
    login: login,
    displayName: displayName,
    scopes: TwitchAuthService.scopes,
    expiresAt: expiresAt ?? DateTime.now().toUtc().add(const Duration(hours: 2)),
  );
}

void main() {
  group('Multi-account storage & legacy single-account migration', () {
    test(
      'migrates legacy single-account JSON + v1 SecureTokenStorage to per-account storage',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('echo_multi_mig_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });

        final stateFile = File('${tmpDir.path}/echochat_state.json');
        final tokenFile = File('${tmpDir.path}/echochat_tokens.dat');

        // Legacy v1 state JSON (single `account`, no `accounts` array).
        await stateFile.writeAsString(
          jsonEncode(<String, Object?>{
            'account': <String, Object?>{
              'clientId': 'cid_legacy',
              'userId': '1001',
              'login': 'legacy_user',
              'displayName': 'LegacyUser',
              'scopes': <String>['chat:read', 'chat:edit'],
            },
          }),
        );
        // Legacy v1 token file (plain single SecureTokens JSON, no `accounts`).
        await tokenFile.writeAsString(
          jsonEncode(<String, Object?>{
            'accessToken': 'legacy_secret_access',
            'refreshToken': 'legacy_secret_refresh',
          }),
        );

        final storage = AppStorage(
          file: stateFile,
          legacyFiles: const <File>[],
          tokenStorage: SecureTokenStorage(file: tokenFile, useDpapi: false),
        );

        final loaded = await storage.load();
        expect(loaded.effectiveAccounts.length, 1);
        expect(loaded.activeAccountId, '1001');
        expect(loaded.account?.login, 'legacy_user');
        expect(loaded.account?.accessToken, 'legacy_secret_access');
        expect(loaded.account?.refreshToken, 'legacy_secret_refresh');

        // Verify v2 per-account token map was persisted on disk & secrets are
        // NOT in echochat_state.json.
        final stateRaw = await stateFile.readAsString();
        expect(stateRaw.contains('legacy_secret_access'), isFalse);
        expect(stateRaw.contains('legacy_secret_refresh'), isFalse);
        final tokenMap = await storage.tokenStorage.readAllAccounts();
        expect(tokenMap.keys, <String>['1001']);
        expect(tokenMap['1001']!.accessToken, 'legacy_secret_access');

        // Add a second account and verify neither account's tokens leak or collide.
        final acc2 = _makeAccount(
          id: '2002',
          login: 'alt_user',
          displayName: 'AltUser',
          accessToken: 'alt_secret_access',
          refreshToken: 'alt_secret_refresh',
        );
        await storage.saveAccount(acc2);
        final reloaded = await storage.load();
        expect(reloaded.effectiveAccounts.length, 2);
        final byId = <String, AuthAccount>{
          for (final a in reloaded.effectiveAccounts) a.accountKey: a,
        };
        expect(byId['1001']!.accessToken, 'legacy_secret_access');
        expect(byId['2002']!.accessToken, 'alt_secret_access');
      },
    );
  });

  group('Multi-account controller: add, switch, remove, per-account refresh & redaction', () {
    test(
      'add/switch/remove accounts without mixing tokens; removing active falls back cleanly',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('echo_multi_ops_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });

        final logger = AuthEventLogger();
        final storage = AppStorage(
          file: File('${tmpDir.path}/state.json'),
          legacyFiles: const <File>[],
          tokenStorage: SecureTokenStorage.memory(),
        );
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                loggerOverride: logger,
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        final accA = _makeAccount(
          id: '111',
          login: 'alice',
          displayName: 'Alice',
          accessToken: 'SECRET_ACCESS_ALICE_999',
          refreshToken: 'SECRET_REFRESH_ALICE_999',
        );
        final accB = _makeAccount(
          id: '222',
          login: 'bob',
          displayName: 'Bob',
          accessToken: 'SECRET_ACCESS_BOB_888',
          refreshToken: 'SECRET_REFRESH_BOB_888',
        );
        final accC = _makeAccount(
          id: '333',
          login: 'carol',
          displayName: 'Carol',
          accessToken: 'SECRET_ACCESS_CAROL_777',
          refreshToken: 'SECRET_REFRESH_CAROL_777',
        );

        await ctrl.addOrUpdateAccount(accA);
        await ctrl.addOrUpdateAccount(accB);
        await ctrl.addOrUpdateAccount(accC, makeActive: false);

        var st = container.read(authControllerProvider);
        expect(st.accounts.length, 3);
        expect(st.activeAccountId, '222');
        expect(st.account?.accessToken, 'SECRET_ACCESS_BOB_888');

        // Switch to Alice.
        expect(await ctrl.switchAccount('111'), isTrue);
        st = container.read(authControllerProvider);
        expect(st.activeAccountId, '111');
        expect(st.account?.accessToken, 'SECRET_ACCESS_ALICE_999');

        // Signing out inactive Carol does not affect Alice or Bob.
        await ctrl.signOutAccount('333');
        st = container.read(authControllerProvider);
        expect(st.accounts.map((a) => a.accountKey), <String>['111', '222']);
        expect(st.activeAccountId, '111');
        expect(
          (await storage.readTokensForAccount('111'))?.accessToken,
          'SECRET_ACCESS_ALICE_999',
        );
        expect(
          (await storage.readTokensForAccount('222'))?.accessToken,
          'SECRET_ACCESS_BOB_888',
        );
        expect(await storage.readTokensForAccount('333'), isNull);

        // Removing active Alice switches to remaining Bob.
        await ctrl.signOutAccount('111');
        st = container.read(authControllerProvider);
        expect(st.accounts.map((a) => a.accountKey), <String>['222']);
        expect(st.activeAccountId, '222');
        expect(st.account?.accessToken, 'SECRET_ACCESS_BOB_888');

        // Removing last account Bob switches to anonymous (read-only).
        await ctrl.signOutAccount('222');
        st = container.read(authControllerProvider);
        expect(st.accounts, isEmpty);
        expect(st.account, isNull);
        expect(st.isSignedIn, isFalse);
        expect(st.status, AuthStatus.signedOut);

        // Verify NO token was ever logged.
        final report = await ctrl.buildDiagnosticLog();
        for (final secret in const <String>[
          'SECRET_ACCESS_ALICE_999',
          'SECRET_REFRESH_ALICE_999',
          'SECRET_ACCESS_BOB_888',
          'SECRET_REFRESH_BOB_888',
          'SECRET_ACCESS_CAROL_777',
          'SECRET_REFRESH_CAROL_777',
        ]) {
          expect(report.contains(secret), isFalse);
        }
      },
    );

    test(
      'per-account single-flight refresh: concurrent refreshes for 2 accounts issue exactly 1 HTTP request each',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('echo_multi_sf_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });

        final refreshHitsByToken = <String, int>{};
        final gateA = Completer<void>();
        final gateB = Completer<void>();
        var aStarted = false;
        var bStarted = false;

        final authService = TwitchAuthService(
          httpClient: MockClient((req) async {
            if (req.url.path == '/oauth2/token') {
              final form = Uri.splitQueryString(req.body);
              final rt = form['refresh_token'] ?? '';
              refreshHitsByToken[rt] = (refreshHitsByToken[rt] ?? 0) + 1;
              if (rt == 'ref_A_v1') {
                aStarted = true;
                if (aStarted && bStarted) {
                  if (!gateA.isCompleted) gateA.complete();
                  if (!gateB.isCompleted) gateB.complete();
                }
                await gateA.future;
                return http.Response(
                  jsonEncode(<String, Object?>{
                    'access_token': 'acc_A_v2',
                    'refresh_token': 'ref_A_v2',
                    'expires_in': 14400,
                    'scope': <String>['chat:read', 'chat:edit'],
                  }),
                  200,
                );
              }
              if (rt == 'ref_B_v1') {
                bStarted = true;
                if (aStarted && bStarted) {
                  if (!gateA.isCompleted) gateA.complete();
                  if (!gateB.isCompleted) gateB.complete();
                }
                await gateB.future;
                return http.Response(
                  jsonEncode(<String, Object?>{
                    'access_token': 'acc_B_v2',
                    'refresh_token': 'ref_B_v2',
                    'expires_in': 14400,
                    'scope': <String>['chat:read', 'chat:edit'],
                  }),
                  200,
                );
              }
            }
            if (req.url.path == '/oauth2/validate') {
              return http.Response('{}', 500);
            }
            return http.Response('{}', 404);
          }),
        );
        addTearDown(authService.dispose);

        final logger = AuthEventLogger();
        final storage = AppStorage(
          file: File('${tmpDir.path}/state.json'),
          legacyFiles: const <File>[],
          tokenStorage: SecureTokenStorage.memory(),
        );
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: authService,
                loggerOverride: logger,
                clock: () => DateTime.utc(2026, 12, 29, 12),
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.addOrUpdateAccount(
          _makeAccount(
            id: 'A',
            login: 'user_a',
            displayName: 'UserA',
            accessToken: 'acc_A_v1',
            refreshToken: 'ref_A_v1',
          ),
        );
        await ctrl.addOrUpdateAccount(
          _makeAccount(
            id: 'B',
            login: 'user_b',
            displayName: 'UserB',
            accessToken: 'acc_B_v1',
            refreshToken: 'ref_B_v1',
          ),
          makeActive: false,
        );

        // Fire 4 concurrent refreshes for Account A and 4 for Account B.
        final results = await Future.wait<AuthAccount?>(<Future<AuthAccount?>>[
          ctrl.refreshToken(accountId: 'A', force: true, reason: 'a1'),
          ctrl.refreshToken(accountId: 'A', force: true, reason: 'a2'),
          ctrl.refreshToken(accountId: 'A', force: true, reason: 'a3'),
          ctrl.refreshToken(accountId: 'A', force: true, reason: 'a4'),
          ctrl.refreshToken(accountId: 'B', force: true, reason: 'b1'),
          ctrl.refreshToken(accountId: 'B', force: true, reason: 'b2'),
          ctrl.refreshToken(accountId: 'B', force: true, reason: 'b3'),
          ctrl.refreshToken(accountId: 'B', force: true, reason: 'b4'),
        ]);

        // Exactly ONE refresh request per account!
        expect(refreshHitsByToken['ref_A_v1'], 1);
        expect(refreshHitsByToken['ref_B_v1'], 1);

        for (var i = 0; i < 4; i++) {
          expect(results[i]?.accessToken, 'acc_A_v2');
          expect(results[i]?.refreshToken, 'ref_A_v2');
        }
        for (var i = 4; i < 8; i++) {
          expect(results[i]?.accessToken, 'acc_B_v2');
          expect(results[i]?.refreshToken, 'ref_B_v2');
        }

        // Active account stays A; storage holds separate rotated tokens.
        final st = container.read(authControllerProvider);
        expect(st.activeAccountId, 'A');
        expect((await storage.readTokensForAccount('A'))?.accessToken, 'acc_A_v2');
        expect((await storage.readTokensForAccount('B'))?.accessToken, 'acc_B_v2');

        // Never log any raw token.
        final logText = await ctrl.buildDiagnosticLog();
        for (final tok in const <String>[
          'acc_A_v1',
          'ref_A_v1',
          'acc_A_v2',
          'ref_A_v2',
          'acc_B_v1',
          'ref_B_v1',
          'acc_B_v2',
          'ref_B_v2',
        ]) {
          expect(logText.contains(tok), isFalse);
        }
      },
    );

    test(
      'switching accounts reconnects IRC with right token, keeps tabs & history, re-evaluates roles, and supports per-tab account memory',
      () async {
        final transports = <_FakeIrcTransport>[];
        late TwitchIrcClient irc;
        final storage = _MemoryAppStorage();
        final registry = EmoteRegistry(enableNetwork: false);

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            emoteRegistryProvider.overrideWithValue(registry),
            twitchIrcClientProvider.overrideWith((ref) {
              irc = TwitchIrcClient(
                authProvider: () {
                  final acc = ref.read(authControllerProvider).account;
                  if (acc == null) return null;
                  return (accessToken: acc.accessToken, username: acc.login);
                },
                socketConnector: (_) async {
                  final t = _FakeIrcTransport();
                  transports.add(t);
                  return t;
                },
              );
              ref.onDispose(irc.dispose);
              return irc;
            }),
          ],
        );
        addTearDown(() {
          container.dispose();
          registry.dispose();
        });

        final acc1 = _makeAccount(
          id: '10',
          login: 'mod_acc',
          displayName: 'ModAcc',
          accessToken: 'tok_mod_10',
          refreshToken: 'ref_mod_10',
        );
        final acc2 = _makeAccount(
          id: '20',
          login: 'viewer_acc',
          displayName: 'ViewerAcc',
          accessToken: 'tok_viewer_20',
          refreshToken: 'ref_viewer_20',
        );

        final authCtrl = container.read(authControllerProvider.notifier);
        final sessionCtrl = container.read(chatSessionProvider.notifier);
        await authCtrl.addOrUpdateAccount(acc1);
        await authCtrl.addOrUpdateAccount(acc2, makeActive: false);

        sessionCtrl.openChannel('forsen', persist: false);
        sessionCtrl.openChannel('lirik', persist: false);
        sessionCtrl.selectTab(0, persist: false);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Add chat history & USERSTATE mod role on #forsen.
        final tab0 = container.read(chatSessionProvider).tabs[0];
        transports.last.pushLine(
          '@badges=moderator/1;mod=1;display-name=ModAcc '
          ':tmi.twitch.tv USERSTATE #forsen',
        );
        transports.last.pushLine(
          '@id=msg_keep_1;display-name=Chatter1;user-id=99 '
          ':chatter1!chatter1@chatter1.tmi.twitch.tv PRIVMSG #forsen :keep me',
        );
        for (var i = 0; i < 25 && tab0.buffer.storedLength < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(tab0.isOwnModerator, isTrue);
        expect(tab0.buffer.storedLength, greaterThanOrEqualTo(2));

        // Switch to ViewerAcc -> IRC reconnects with tok_viewer_20, tabs &
        // history remain intact, and old mod role resets cleanly!
        await authCtrl.switchAccount('20');
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final latestTransport = transports.last;
        expect(latestTransport.sentLines, contains('PASS oauth:tok_viewer_20'));
        expect(latestTransport.sentLines, contains('NICK viewer_acc'));
        expect(container.read(chatSessionProvider).tabs.length, 2);
        expect(
          tab0.buffer.searchMessages('keep me').length,
          1,
          reason: 'Chat history must be preserved across account switches',
        );
        expect(
          tab0.isOwnModerator,
          isFalse,
          reason: 'Old mod role must clear until fresh USERSTATE arrives',
        );

        // Per-tab remembered account setting: ON -> remember acc1 on #forsen,
        // acc2 on #lirik, switching tabs switches active account automatically!
        container
            .read(settingsProvider.notifier)
            .setRememberAccountPerChannel(true);
        container.read(chatSessionProvider).tabs[0].rememberedAccountId = '10';
        container.read(chatSessionProvider).tabs[1].rememberedAccountId = '20';

        sessionCtrl.selectTab(0, persist: false);
        for (var i = 0;
            i < 25 && container.read(authControllerProvider).activeAccountId != '10';
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(container.read(authControllerProvider).activeAccountId, '10');
        expect(transports.last.sentLines, contains('PASS oauth:tok_mod_10'));

        sessionCtrl.selectTab(1, persist: false);
        for (var i = 0;
            i < 25 && container.read(authControllerProvider).activeAccountId != '20';
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(container.read(authControllerProvider).activeAccountId, '20');
        expect(transports.last.sentLines, contains('PASS oauth:tok_viewer_20'));
      },
    );
  });

  group('Multi-account UI widgets', () {
    testWidgets(
      'Header account menu lists all accounts, marks active, switches, signs out, and triggers Add account',
      (tester) async {
        final accA = _makeAccount(
          id: '1',
          login: 'alice',
          displayName: 'Alice',
          accessToken: 'tok_a',
          refreshToken: 'ref_a',
        );
        final accB = _makeAccount(
          id: '2',
          login: 'bob',
          displayName: 'Bob',
          accessToken: 'tok_b',
          refreshToken: 'ref_b',
        );
        String? switchedTo;
        String? signedOutId;
        var addClicked = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: EchoChatTheme.build(brightness: Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ChannelTabBar(
                tabs: const <ChannelTabSession>[],
                activeIndex: 0,
                twitchStatus: ConnectionStatus.connected,
                loggedInUser: accA.displayName,
                accounts: <AuthAccount>[accA, accB],
                activeAccount: accA,
                onSelectTab: (_) {},
                onCloseTab: (_) {},
                onAddChannel: () {},
                onOpenSettings: () {},
                onSwitchAccount: (id) => switchedTo = id,
                onAddAccount: () => addClicked = true,
                onSignOutAccount: (id) => signedOutId = id,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('header-account-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('account-switcher-menu')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('account-menu-item-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('account-menu-item-2')),
          findsOneWidget,
        );

        // Tap Bob to switch.
        await tester.tap(
          find.byKey(const ValueKey<String>('account-menu-item-2')),
        );
        await tester.pumpAndSettle();
        expect(switchedTo, '2');

        // Re-open menu and sign out Bob.
        await tester.tap(
          find.byKey(const ValueKey<String>('header-account-button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('account-menu-signout-2')),
        );
        await tester.pumpAndSettle();
        expect(signedOutId, '2');

        // Re-open menu and tap Add account.
        await tester.tap(
          find.byKey(const ValueKey<String>('header-account-button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('account-menu-add')),
        );
        await tester.pumpAndSettle();
        expect(addClicked, isTrue);
      },
    );

    testWidgets(
      'Settings -> Account renders account cards, Add account button, and per-tab toggle (default OFF)',
      (tester) async {
        final storage = _MemoryAppStorage();
        final accA = _makeAccount(
          id: '1',
          login: 'alice',
          displayName: 'Alice',
          accessToken: 'tok_a',
          refreshToken: 'ref_a',
        );
        final accB = _makeAccount(
          id: '2',
          login: 'bob',
          displayName: 'Bob',
          accessToken: 'tok_b',
          refreshToken: 'ref_b',
        );

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                loggerOverride: AuthEventLogger(),
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authControllerProvider.notifier)
            .addOrUpdateAccount(accA);
        await container
            .read(authControllerProvider.notifier)
            .addOrUpdateAccount(accB, makeActive: false);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: EchoChatTheme.build(brightness: Brightness.dark),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: SettingsDialog()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('settings-account-card-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('settings-account-card-2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('settings-add-account-btn')),
          findsOneWidget,
        );
        expect(
          find.text('Remember which account each channel uses'),
          findsOneWidget,
        );
        expect(
          container.read(settingsProvider).rememberAccountPerChannel,
          isFalse,
        );
      },
    );

    testWidgets(
      'Device login dialog shows browser-account note and Copy link button',
      (tester) async {
        final authService = TwitchAuthService(
          httpClient: MockClient((req) async {
            if (req.url.path == '/oauth2/device') {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'device_code': 'dev_123',
                  'user_code': 'ABCD-EFGH',
                  'verification_uri': 'https://www.twitch.tv/activate',
                  'expires_in': 1800,
                  'interval': 5,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode(<String, Object?>{'message': 'authorization_pending'}),
              400,
            );
          }),
        );
        addTearDown(authService.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              twitchAuthServiceProvider.overrideWithValue(authService),
            ],
            child: MaterialApp(
              theme: EchoChatTheme.build(brightness: Brightness.dark),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: TwitchDeviceLoginDialog(clientId: 'cid_test'),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const ValueKey<String>('device-login-copy-link')),
          findsOneWidget,
        );
        expect(find.textContaining('private window'), findsOneWidget);

        // Unmount dialog (disposing it sets _cancelled = true) and advance past
        // the 5s poll delay so no pending timers remain.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
      },
    );
  });
}
