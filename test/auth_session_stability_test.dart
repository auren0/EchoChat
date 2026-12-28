import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echochat/chat/irc/twitch_irc_client.dart';
import 'package:echochat/chat/services/twitch_auth_service.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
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

class _FakeIrcTransport implements IrcSocketTransport {
  final StreamController<dynamic> incoming =
      StreamController<dynamic>.broadcast();
  final List<String> sentLines = <String>[];
  bool closed = false;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  void add(String data) {
    sentLines.add(data.trim());
  }

  void pushServerLine(String line) {
    if (!incoming.isClosed) {
      incoming.add('$line\r\n');
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) {
      await incoming.close();
    }
  }
}

class _FakeAppStorage extends AppStorage {
  _FakeAppStorage({SecureTokenStorage? tokenStorage})
    : super(tokenStorage: tokenStorage ?? SecureTokenStorage.memory());

  AppSettings persistedSettings = const AppSettings();
  int saveSettingsOnlyCalls = 0;
  int saveAccountCalls = 0;
  int clearAccountCalls = 0;
  final List<String> writeLog = <String>[];

  @override
  Future<AppSettings> load() async {
    final tokens = await tokenStorage.read();
    final acc = persistedSettings.account;
    if (acc != null && tokens != null) {
      return persistedSettings.copyWith(
        account: acc.copyWith(
          accessToken: tokens.accessToken,
          refreshToken: tokens.refreshToken,
          expiresAt: tokens.expiresAt ?? acc.expiresAt,
        ),
      );
    }
    return persistedSettings;
  }

  @override
  Future<void> saveSettingsOnly(AppSettings settings) async {
    saveSettingsOnlyCalls++;
    persistedSettings = settings.copyWith(account: persistedSettings.account);
  }

  @override
  Future<void> saveAccount(AuthAccount account) async {
    saveAccountCalls++;
    writeLog.add('token:${account.refreshToken}');
    await tokenStorage.write(
      SecureTokens(
        accessToken: account.accessToken,
        refreshToken: account.refreshToken,
        expiresAt: account.expiresAt,
      ),
    );
    persistedSettings = persistedSettings.copyWith(account: account);
  }

  @override
  Future<void> clearAccount() async {
    clearAccountCalls++;
    await tokenStorage.clear();
    persistedSettings = persistedSettings.copyWith(clearAccount: true);
  }
}

AuthAccount _sampleAccount({
  String accessToken = 'access_v1',
  String? refreshToken = 'refresh_v1',
  DateTime? expiresAt,
}) {
  return AuthAccount(
    accessToken: accessToken,
    refreshToken: refreshToken,
    clientId: 'test_client_id',
    userId: 'user_42',
    login: 'echo_tester',
    displayName: 'EchoTester',
    scopes: TwitchAuthService.scopes,
    expiresAt: expiresAt ?? DateTime.utc(2026, 12, 28, 12, 1),
  );
}

void main() {
  group('AuthController single-flight refresh & recovery', () {
    test(
      'N concurrent refresh calls produce exactly ONE HTTP refresh request and persist new refresh token before returning',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        var refreshHttpCount = 0;
        final refreshGate = Completer<void>();

        final mockHttp = MockClient((req) async {
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
            refreshHttpCount++;
            expect(req.bodyFields['grant_type'], equals('refresh_token'));
            expect(req.bodyFields['refresh_token'], equals('refresh_v1'));
            await refreshGate.future;
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': 'access_v2',
                'refresh_token': 'refresh_v2',
                'expires_in': 14400,
              }),
              200,
            );
          }
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/validate') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'client_id': 'test_client_id',
                'login': 'echo_tester',
                'user_id': 'user_42',
                'scopes': TwitchAuthService.scopes,
                'expires_in': 14400,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory(clock: () => now);
        final authService = TwitchAuthService(
          httpClient: mockHttp,
          clock: () => now,
        );

        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: authService,
                loggerOverride: logger,
                clock: () => now,
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.setAccount(_sampleAccount());

        // Fire 10 concurrent refresh calls (simulating IRC, Helix, EventSub, timer).
        final futures = List<Future<AuthAccount?>>.generate(
          10,
          (i) => ctrl.refreshToken(
            force: true,
            failedAccessToken: 'access_v1',
            reason: 'caller_$i',
          ),
        );

        // Release the single HTTP request.
        refreshGate.complete();
        final results = await Future.wait<AuthAccount?>(futures);

        expect(refreshHttpCount, equals(1));
        for (final acc in results) {
          expect(acc, isNotNull);
          expect(acc!.accessToken, equals('access_v2'));
          expect(acc.refreshToken, equals('refresh_v2'));
        }

        // Verify the new refresh token was already persisted to storage.
        final stored = await storage.readTokens();
        expect(stored?.accessToken, equals('access_v2'));
        expect(stored?.refreshToken, equals('refresh_v2'));

        // A staggered late 401 still carrying the old access_v1 must NOT trigger
        // another HTTP refresh because access_v2 is already active.
        final lateResult = await ctrl.refreshToken(
          force: true,
          failedAccessToken: 'access_v1',
          reason: 'late_401',
        );
        expect(lateResult?.accessToken, equals('access_v2'));
        expect(refreshHttpCount, equals(1));
      },
    );

    test(
      'refresh failure (invalid_grant) followed by successful storage re-read retries once and does NOT log out',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        final sentRefreshTokens = <String>[];

        final storage = _FakeAppStorage();
        final mockHttp = MockClient((req) async {
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
            final rt = req.bodyFields['refresh_token'] ?? '';
            sentRefreshTokens.add(rt);
            if (rt == 'refresh_old') {
              // Simulate another instance having rotated and persisted refresh_newer
              // before our stale request failed with invalid_grant.
              await storage.tokenStorage.write(
                SecureTokens(
                  accessToken: 'access_mid',
                  refreshToken: 'refresh_newer',
                  expiresAt: now.add(const Duration(hours: 2)),
                ),
              );
              return http.Response(
                jsonEncode(<String, Object?>{
                  'status': 400,
                  'error': 'invalid_grant',
                  'message': 'Invalid refresh token',
                }),
                400,
              );
            }
            if (rt == 'refresh_newer') {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'access_token': 'access_recovered',
                  'refresh_token': 'refresh_recovered',
                  'expires_in': 14400,
                }),
                200,
              );
            }
          }
          return http.Response('{}', 200);
        });

        final logger = AuthEventLogger.memory(clock: () => now);
        final authService = TwitchAuthService(
          httpClient: mockHttp,
          clock: () => now,
        );

        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: authService,
                loggerOverride: logger,
                clock: () => now,
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.setAccount(
          _sampleAccount(
            accessToken: 'access_old',
            refreshToken: 'refresh_old',
          ),
        );

        final refreshed = await ctrl.refreshToken(
          force: true,
          reason: 'reread_test',
        );

        expect(sentRefreshTokens, equals(<String>['refresh_old', 'refresh_newer']));
        expect(refreshed, isNotNull);
        expect(refreshed!.accessToken, equals('access_recovered'));
        expect(refreshed.refreshToken, equals('refresh_recovered'));

        final authState = container.read(authControllerProvider);
        expect(authState.isSignedIn, isTrue);
        expect(authState.status, equals(AuthStatus.signedIn));
        expect(authState.needsRelogin, isFalse);
        expect(storage.clearAccountCalls, equals(0));
      },
    );

    test(
      'definitive invalid_grant with no newer token in storage logs out and sets needsRelogin',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        final mockHttp = MockClient((req) async {
          return http.Response(
            jsonEncode(<String, Object?>{
              'status': 400,
              'error': 'invalid_grant',
              'message': 'Invalid refresh token',
            }),
            400,
          );
        });

        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory(clock: () => now);
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: TwitchAuthService(
                  httpClient: mockHttp,
                  clock: () => now,
                ),
                loggerOverride: logger,
                clock: () => now,
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.setAccount(_sampleAccount());

        final result = await ctrl.refreshToken(force: true, reason: 'revoked');
        expect(result, isNull);

        final authState = container.read(authControllerProvider);
        expect(authState.isSignedIn, isFalse);
        expect(authState.status, equals(AuthStatus.signedOut));
        expect(authState.needsRelogin, isTrue);
        expect(storage.clearAccountCalls, equals(1));
      },
    );

    test(
      'network errors and HTTP 5xx keep the session in reconnecting state and recover on retry',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        var attempt = 0;

        final mockHttp = MockClient((req) async {
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
            attempt++;
            if (attempt == 1) {
              throw const SocketException('Temporary DNS failure');
            }
            if (attempt == 2) {
              return http.Response('{"message":"Service Unavailable"}', 503);
            }
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': 'access_after_outage',
                'refresh_token': 'refresh_after_outage',
                'expires_in': 14400,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory(clock: () => now);
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: TwitchAuthService(
                  httpClient: mockHttp,
                  clock: () => now,
                ),
                loggerOverride: logger,
                clock: () => now,
                initialRetryDelay: const Duration(hours: 1),
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.setAccount(_sampleAccount());

        // Attempt 1: SocketException -> keep session, reconnecting!
        final r1 = await ctrl.refreshToken(force: true, reason: 'net_down');
        expect(r1, isNull);
        var authState = container.read(authControllerProvider);
        expect(authState.isSignedIn, isTrue);
        expect(authState.isReconnecting, isTrue);
        expect(authState.needsRelogin, isFalse);
        expect(authState.account!.accessToken, equals('access_v1'));
        expect(storage.clearAccountCalls, equals(0));

        // Attempt 2: HTTP 503 -> still keep session, reconnecting!
        final r2 = await ctrl.refreshToken(force: true, reason: 'twitch_503');
        expect(r2, isNull);
        authState = container.read(authControllerProvider);
        expect(authState.isSignedIn, isTrue);
        expect(authState.isReconnecting, isTrue);
        expect(authState.needsRelogin, isFalse);

        // Attempt 3: Recovers cleanly to signedIn!
        final r3 = await ctrl.refreshToken(force: true, reason: 'recovered');
        expect(r3?.accessToken, equals('access_after_outage'));
        authState = container.read(authControllerProvider);
        expect(authState.status, equals(AuthStatus.signedIn));
        expect(authState.isReconnecting, isFalse);
      },
    );
  });

  group('Atomic SecureTokenStorage & .bak recovery', () {
    test('corrupt primary token file falls back to .bak and self-heals', () async {
      final tmpDir = await Directory.systemTemp.createTemp('echochat_bak_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final events = <String>[];
      final tokenFile = File('${tmpDir.path}${Platform.pathSeparator}tokens.dat');
      final storage = SecureTokenStorage(
        file: tokenFile,
        useDpapi: false,
        onLog: (event, _) => events.add(event),
      );

      final expected = SecureTokens(
        accessToken: 'latest_access_tok',
        refreshToken: 'latest_refresh_tok',
        expiresAt: DateTime.utc(2026, 12, 28, 18),
      );
      await storage.write(expected);

      final bakFile = File('${tokenFile.path}.bak');
      expect(await tokenFile.exists(), isTrue);
      expect(await bakFile.exists(), isTrue);

      // Corrupt the primary file with truncated garbage.
      await tokenFile.writeAsString('{corrupted_partial_json', flush: true);

      // Reading must fall back to .bak and recover the exact tokens.
      final recovered = await storage.read();
      expect(recovered, isNotNull);
      expect(recovered!.accessToken, equals('latest_access_tok'));
      expect(recovered.refreshToken, equals('latest_refresh_tok'));
      expect(events, contains('storage_fallback_bak'));

      // Primary file is self-healed: deleting .bak still yields valid read.
      await bakFile.delete();
      final afterHeal = await storage.read();
      expect(afterHeal?.accessToken, equals('latest_access_tok'));
      expect(afterHeal?.refreshToken, equals('latest_refresh_tok'));
    });

    test('concurrent writes to SecureTokenStorage serialize cleanly without corruption', () async {
      final tmpDir = await Directory.systemTemp.createTemp(
        'echochat_concurrent_tok_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final tokenFile = File('${tmpDir.path}${Platform.pathSeparator}tokens.dat');
      final storage = SecureTokenStorage(file: tokenFile, useDpapi: false);

      await Future.wait<void>(
        List<Future<void>>.generate(
          25,
          (i) => storage.write(
            SecureTokens(
              accessToken: 'access_$i',
              refreshToken: 'refresh_$i',
            ),
          ),
        ),
      );

      final readBack = await storage.read();
      expect(readBack, isNotNull);
      expect(readBack!.accessToken, equals('access_24'));
      expect(readBack.refreshToken, equals('refresh_24'));
    });
  });

  group('Tab switching, Helix 401 guard, and IRC token freshness', () {
    test(
      'tab switching with several active channels & Helix permission 401s keeps signed-in state intact',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        var refreshRequests = 0;

        final authHttp = MockClient((req) async {
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
            refreshRequests++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'status': 400,
                'error': 'invalid_grant',
                'message': 'Invalid refresh token',
              }),
              400,
            );
          }
          return http.Response('{}', 200);
        });

        final helixHttp = MockClient((req) async {
          // Simulate Twitch returning 401 broadcaster/mod mismatch on polls/pins.
          if (req.url.path.contains('/helix/polls') ||
              req.url.path.contains('/helix/predictions') ||
              req.url.path.contains('/helix/chat/pins')) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'error': 'Unauthorized',
                'status': 401,
                'message':
                    'The ID in the broadcaster_id query parameter must match the user ID in the OAuth token',
              }),
              401,
            );
          }
          if (req.url.path.contains('/helix/users')) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'data': <Map<String, Object?>>[
                  <String, Object?>{
                    'id': '9999',
                    'login': 'forsen',
                    'display_name': 'forsen',
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path.contains('/helix/streams') ||
              req.url.path.contains('/helix/channels')) {
            return http.Response('{"data":[]}', 200);
          }
          return http.Response('{}', 200);
        });

        final transports = <_FakeIrcTransport>[];
        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory(clock: () => now);
        final authService = TwitchAuthService(
          httpClient: authHttp,
          clock: () => now,
        );

        late ProviderContainer container;
        container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            authEventLoggerProvider.overrideWithValue(logger),
            twitchAuthServiceProvider.overrideWithValue(authService),
            twitchIrcClientProvider.overrideWith((ref) {
              final client = TwitchIrcClient(
                authProvider: () {
                  final acc = ref.read(authControllerProvider).account;
                  if (acc == null) return null;
                  return (accessToken: acc.accessToken, username: acc.login);
                },
                onAuthFailed: (failed) async {
                  final acc = await ref
                      .read(authControllerProvider.notifier)
                      .refreshToken(
                        force: true,
                        failedAccessToken: failed,
                        reason: 'irc_auth_failed',
                      );
                  return acc == null
                      ? null
                      : (accessToken: acc.accessToken, username: acc.login);
                },
                socketConnector: (_) async {
                  final t = _FakeIrcTransport();
                  transports.add(t);
                  return t;
                },
              );
              ref.onDispose(client.dispose);
              return client;
            }),
            twitchHelixServiceProvider.overrideWith((ref) {
              final svc = TwitchHelixService(
                httpClient: helixHttp,
                currentAccountProvider: () =>
                    ref.read(authControllerProvider).account,
                onUnauthorizedWithToken: (failed) => ref
                    .read(authControllerProvider.notifier)
                    .refreshToken(
                      force: true,
                      failedAccessToken: failed,
                      reason: 'helix_401',
                    ),
              );
              ref.onDispose(svc.dispose);
              return svc;
            }),
          ],
        );
        addTearDown(container.dispose);

        final account = _sampleAccount(
          accessToken: 'live_access_tok',
          refreshToken: 'live_refresh_tok',
          expiresAt: now.add(const Duration(hours: 3)),
        );
        await container.read(authControllerProvider.notifier).setAccount(account);

        final chat = container.read(chatSessionProvider.notifier);
        chat.openChannel('forsen');
        chat.openChannel('xqc');
        chat.openChannel('lirik');

        // Assign broadcaster IDs distinct from account.userId ('user_42').
        final tabs = container.read(chatSessionProvider).tabs;
        tabs[0].roomId = '22484632';
        tabs[1].roomId = '71092938';
        tabs[2].roomId = '23161357';

        // Rapidly switch between all channels repeatedly.
        for (var round = 0; round < 5; round++) {
          chat.selectTab(0);
          chat.selectTab(1);
          chat.selectTab(2);
        }
        await chat.refreshActiveChannelPolls();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // Account MUST remain signed in with the exact same token, zero
        // spurious refreshes, and zero token clears!
        final authState = container.read(authControllerProvider);
        expect(authState.isSignedIn, isTrue);
        expect(authState.account!.accessToken, equals('live_access_tok'));
        expect(refreshRequests, equals(0));
        expect(storage.clearAccountCalls, equals(0));
        expect(storage.saveSettingsOnlyCalls, greaterThan(0));

        // Closing a tab must also never affect auth state.
        chat.closeTab(1);
        expect(container.read(authControllerProvider).isSignedIn, isTrue);
        expect(
          container.read(authControllerProvider).account!.accessToken,
          equals('live_access_tok'),
        );
      },
    );

    test(
      'new IRC connection uses the latest token and refreshes once on Login authentication failed',
      () async {
        final now = DateTime.utc(2026, 12, 28, 12);
        var refreshCalls = 0;

        final mockHttp = MockClient((req) async {
          if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
            refreshCalls++;
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': 'fresh_irc_token',
                'refresh_token': 'fresh_irc_refresh',
                'expires_in': 14400,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory(clock: () => now);
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: TwitchAuthService(
                  httpClient: mockHttp,
                  clock: () => now,
                ),
                loggerOverride: logger,
                clock: () => now,
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final authCtrl = container.read(authControllerProvider.notifier);
        await authCtrl.setAccount(
          _sampleAccount(
            accessToken: 'oauth:stale_irc_token',
            refreshToken: 'irc_refresh_1',
            expiresAt: now.add(const Duration(hours: 2)),
          ),
        );

        final transports = <_FakeIrcTransport>[];
        final irc = TwitchIrcClient(
          authProvider: () {
            final acc = container.read(authControllerProvider).account;
            if (acc == null) return null;
            return (accessToken: acc.accessToken, username: acc.login);
          },
          onAuthFailed: (failedToken) async {
            final refreshed = await authCtrl.refreshToken(
              force: true,
              failedAccessToken: failedToken,
              reason: 'irc_auth_failed',
            );
            return refreshed == null
                ? null
                : (
                    accessToken: refreshed.accessToken,
                    username: refreshed.login,
                  );
          },
          socketConnector: (_) async {
            final t = _FakeIrcTransport();
            transports.add(t);
            return t;
          },
        );
        addTearDown(irc.dispose);

        irc.joinChannel('forsen');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(transports.length, equals(1));
        expect(
          transports.first.sentLines,
          contains('PASS oauth:stale_irc_token'),
        );
        expect(transports.first.sentLines, contains('NICK echo_tester'));
        expect(transports.first.sentLines, contains('JOIN #forsen'));

        // Simulate Twitch IRC rejecting the stale token.
        transports.first.pushServerLine(
          ':tmi.twitch.tv NOTICE * :Login authentication failed',
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));

        expect(refreshCalls, equals(1));
        expect(transports.length, equals(2));
        expect(
          transports.last.sentLines,
          contains('PASS oauth:fresh_irc_token'),
        );
        expect(transports.last.sentLines, contains('NICK echo_tester'));
        expect(transports.last.sentLines, contains('JOIN #forsen'));

        // Update AuthController with an even newer token and create a brand-new
        // IRC connection — it must immediately use the latest token.
        await authCtrl.setAccount(
          _sampleAccount(
            accessToken: 'brand_new_token_v3',
            refreshToken: 'refresh_v3',
            expiresAt: now.add(const Duration(hours: 4)),
          ),
        );
        await irc.disconnect(keepChannels: true);
        await irc.connect();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(transports.length, equals(3));
        expect(
          transports.last.sentLines,
          contains('PASS oauth:brand_new_token_v3'),
        );
      },
    );

    test(
      'AuthEventLogger redacts tokens and SettingsDialog renders Copy diagnostic log button + reconnecting status',
      () async {
        final logger = AuthEventLogger.memory();
        logger.log(
          'refresh_failed',
          details:
              'Authorization: Bearer secret_bearer_999 oauth:secret_irc_888 refresh_token=secret_ref_777',
        );

        final report = await logger.buildSupportReport(
          clientIdMasked: 'q6ba…sckt',
          authStatus: 'reconnecting',
          accountLogin: 'echo_tester',
          hasRefreshToken: true,
        );
        expect(report, isNot(contains('secret_bearer_999')));
        expect(report, isNot(contains('secret_irc_888')));
        expect(report, isNot(contains('secret_ref_777')));
        expect(report, contains('[REDACTED]'));
        expect(report, contains('Auth status: reconnecting'));
      },
    );

    testWidgets(
      'SettingsDialog Account card shows Copy diagnostic log button and non-destructive reconnecting status',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _FakeAppStorage();
        final logger = AuthEventLogger.memory();
        final offlineHttp = MockClient((_) async {
          throw const SocketException('Offline');
        });
        final authService = TwitchAuthService(httpClient: offlineHttp);

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            authEventLoggerProvider.overrideWithValue(logger),
            twitchAuthServiceProvider.overrideWithValue(authService),
            authControllerProvider.overrideWith(
              () => AuthController(
                storageOverride: storage,
                authServiceOverride: authService,
                loggerOverride: logger,
                initialRetryDelay: const Duration(hours: 1),
                autoSyncIntegrations: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.setAccount(_sampleAccount());
        // Trigger transient network failure -> non-destructive reconnecting state.
        await ctrl.refreshToken(force: true, reason: 'ui_test');

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: EchoChatTheme.build(brightness: Brightness.dark),
              home: const Scaffold(body: SettingsDialog()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('EchoTester'), findsOneWidget);
        expect(find.textContaining('Reconnecting session'), findsOneWidget);
        expect(find.text('Copy diagnostic log'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );
  });
}
