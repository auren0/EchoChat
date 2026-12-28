import 'dart:convert';
import 'dart:io';

import 'package:echochat/chat/services/twitch_auth_service.dart';
import 'package:echochat/chat/services/twitch_helix_service.dart';
import 'package:echochat/chat/widgets/twitch_device_login_dialog.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/core/storage/secure_token_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Built-in Client ID configuration', () {
    test('release configuration always contains a non-empty built-in Client ID', () {
      expect(TwitchAuthService.defaultClientId.trim(), isNotEmpty);
      expect(TwitchAuthService.builtInClientId.trim(), isNotEmpty);
      expect(
        TwitchAuthService.resolveClientId(''),
        equals(TwitchAuthService.defaultClientId),
      );
      expect(
        TwitchAuthService.resolveClientId('   '),
        equals(TwitchAuthService.defaultClientId),
      );
      expect(
        TwitchAuthService.resolveClientId('custom_client_id_123'),
        equals('custom_client_id_123'),
      );
    });

    test('maskClientId obscures middle characters', () {
      expect(
        TwitchAuthService.maskClientId('q6batx0epp608isickayubi39itsckt'),
        equals('q6ba…sckt'),
      );
      expect(TwitchAuthService.maskClientId('short'), equals('****'));
      expect(TwitchAuthService.maskClientId(''), equals('(empty)'));
    });
  });

  group('Device Code Grant polling state machine', () {
    test('handles pending -> slow_down -> success and validates token', () async {
      var now = DateTime.utc(2026, 12, 28, 12);
      var tokenAttempts = 0;
      final sleptDurations = <Duration>[];
      final observedIntervals = <Duration>[];

      final client = MockClient((req) async {
        if (req.url.toString() == 'https://id.twitch.tv/oauth2/device') {
          expect(req.bodyFields['client_id'], equals('test_client_id'));
          expect(
            req.bodyFields['scopes'],
            equals(TwitchAuthService.scopes.join(' ')),
          );
          return http.Response(
            jsonEncode(<String, Object?>{
              'device_code': 'dev_code_abc',
              'user_code': 'ABCD-EFGH',
              'verification_uri': 'https://www.twitch.tv/activate',
              'expires_in': 1800,
              'interval': 5,
            }),
            200,
          );
        }

        if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
          expect(
            req.bodyFields['grant_type'],
            equals('urn:ietf:params:oauth:grant-type:device_code'),
          );
          expect(req.bodyFields['device_code'], equals('dev_code_abc'));
          tokenAttempts++;
          if (tokenAttempts == 1) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'status': 400,
                'message': 'authorization_pending',
              }),
              400,
            );
          }
          if (tokenAttempts == 2) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'status': 400,
                'message': 'slow_down',
              }),
              400,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'access_token': 'fresh_access_tok',
              'refresh_token': 'fresh_refresh_tok',
              'expires_in': 14400,
              'scope': TwitchAuthService.scopes,
              'token_type': 'bearer',
            }),
            200,
          );
        }

        if (req.url.toString() == 'https://id.twitch.tv/oauth2/validate') {
          expect(req.headers['Authorization'], equals('OAuth fresh_access_tok'));
          return http.Response(
            jsonEncode(<String, Object?>{
              'client_id': 'test_client_id',
              'login': 'echo_user',
              'user_id': '123456',
              'scopes': TwitchAuthService.scopes,
              'expires_in': 14400,
            }),
            200,
          );
        }

        if (req.url.toString() == 'https://api.twitch.tv/helix/users?id=123456') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'id': '123456',
                  'login': 'echo_user',
                  'display_name': 'EchoUser',
                  'profile_image_url': 'https://example.com/avatar.png',
                },
              ],
            }),
            200,
          );
        }

        return http.Response('Not found', 404);
      });

      final service = TwitchAuthService(
        httpClient: client,
        clock: () => now,
      );

      final session = await service.startDeviceCodeFlow(
        clientId: 'test_client_id',
      );
      expect(session.userCode, equals('ABCD-EFGH'));
      expect(session.interval, equals(const Duration(seconds: 5)));

      final account = await service.pollUntilAuthorized(
        clientId: 'test_client_id',
        session: session,
        onIntervalChanged: observedIntervals.add,
        sleep: (d) async {
          sleptDurations.add(d);
          now = now.add(d);
        },
      );

      expect(tokenAttempts, equals(3));
      expect(
        sleptDurations,
        equals(const <Duration>[
          Duration(seconds: 5),
          Duration(seconds: 5),
          Duration(seconds: 10), // bumped after slow_down
        ]),
      );
      expect(observedIntervals, equals(const <Duration>[Duration(seconds: 10)]));
      expect(account.accessToken, equals('fresh_access_tok'));
      expect(account.refreshToken, equals('fresh_refresh_tok'));
      expect(account.login, equals('echo_user'));
      expect(account.displayName, equals('EchoUser'));
      expect(account.avatarUrl, equals('https://example.com/avatar.png'));
      expect(account.expiresAt, isNotNull);
    });

    test('throws accessDenied when user denies authorization', () async {
      var now = DateTime.utc(2026, 12, 28, 12);
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 400,
            'message': 'access_denied',
          }),
          400,
        );
      });

      final service = TwitchAuthService(httpClient: client, clock: () => now);
      final session = DeviceCodeSession(
        deviceCode: 'dev_1',
        userCode: 'CODE-1',
        verificationUri: Uri.parse('https://www.twitch.tv/activate'),
        expiresIn: const Duration(minutes: 10),
        interval: const Duration(seconds: 5),
        expiresAt: now.add(const Duration(minutes: 10)),
      );

      await expectLater(
        service.pollUntilAuthorized(
          clientId: 'test_client_id',
          session: session,
          sleep: (d) async => now = now.add(d),
        ),
        throwsA(
          isA<TwitchAuthException>().having(
            (e) => e.code,
            'code',
            TwitchAuthErrorCode.accessDenied,
          ),
        ),
      );
    });

    test('throws codeExpired when Twitch reports expired_token', () async {
      var now = DateTime.utc(2026, 12, 28, 12);
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 400,
            'message': 'expired_token',
          }),
          400,
        );
      });

      final service = TwitchAuthService(httpClient: client, clock: () => now);
      final session = DeviceCodeSession(
        deviceCode: 'dev_1',
        userCode: 'CODE-1',
        verificationUri: Uri.parse('https://www.twitch.tv/activate'),
        expiresIn: const Duration(minutes: 10),
        interval: const Duration(seconds: 5),
        expiresAt: now.add(const Duration(minutes: 10)),
      );

      await expectLater(
        service.pollUntilAuthorized(
          clientId: 'test_client_id',
          session: session,
          sleep: (d) async => now = now.add(d),
        ),
        throwsA(
          isA<TwitchAuthException>().having(
            (e) => e.code,
            'code',
            TwitchAuthErrorCode.codeExpired,
          ),
        ),
      );
    });

    test('maps invalid client ID and network errors cleanly without leaking tokens', () async {
      final badClient = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 400,
            'message': 'invalid client',
          }),
          400,
        );
      });
      final serviceBad = TwitchAuthService(httpClient: badClient);
      try {
        await serviceBad.startDeviceCodeFlow(clientId: 'bad_client_id_9999');
        fail('Expected TwitchAuthException');
      } on TwitchAuthException catch (e) {
        expect(e.code, equals(TwitchAuthErrorCode.invalidClientId));
        final diag = formatAuthDiagnosticDetails(
          clientId: 'bad_client_id_9999',
          error: e,
        );
        expect(diag, isNot(contains('bad_client_id_9999')));
        expect(diag, contains('bad_…9999'));
      }

      final offlineClient = MockClient((req) async {
        throw const SocketException('No route to host');
      });
      final serviceOffline = TwitchAuthService(httpClient: offlineClient);
      await expectLater(
        serviceOffline.startDeviceCodeFlow(clientId: 'test_client_id'),
        throwsA(
          isA<TwitchAuthException>().having(
            (e) => e.code,
            'code',
            TwitchAuthErrorCode.noInternet,
          ),
        ),
      );
    });
  });

  group('Token refresh & 401 auto-retry', () {
    test('refreshAccountToken exchanges refresh_token and updates account', () async {
      final now = DateTime.utc(2026, 12, 28, 12);
      final client = MockClient((req) async {
        if (req.url.toString() == 'https://id.twitch.tv/oauth2/token') {
          expect(req.bodyFields['grant_type'], equals('refresh_token'));
          expect(req.bodyFields['refresh_token'], equals('old_refresh_tok'));
          expect(req.bodyFields['client_id'], equals('test_client_id'));
          return http.Response(
            jsonEncode(<String, Object?>{
              'access_token': 'new_access_tok',
              'refresh_token': 'new_refresh_tok',
              'expires_in': 7200,
            }),
            200,
          );
        }
        if (req.url.toString() == 'https://id.twitch.tv/oauth2/validate') {
          expect(req.headers['Authorization'], equals('OAuth new_access_tok'));
          return http.Response(
            jsonEncode(<String, Object?>{
              'client_id': 'test_client_id',
              'login': 'echo_user',
              'user_id': '123456',
              'scopes': TwitchAuthService.scopes,
              'expires_in': 7200,
            }),
            200,
          );
        }
        if (req.url.toString() == 'https://api.twitch.tv/helix/users?id=123456') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'id': '123456',
                  'login': 'echo_user',
                  'display_name': 'EchoUser',
                  'profile_image_url': 'https://example.com/a.png',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final service = TwitchAuthService(httpClient: client, clock: () => now);
      const stale = AuthAccount(
        accessToken: 'old_access_tok',
        refreshToken: 'old_refresh_tok',
        clientId: 'test_client_id',
        userId: '123456',
        login: 'echo_user',
        displayName: 'EchoUser',
      );

      final refreshed = await service.refreshAccountToken(stale);
      expect(refreshed.accessToken, equals('new_access_tok'));
      expect(refreshed.refreshToken, equals('new_refresh_tok'));
      expect(refreshed.expiresAt, equals(now.add(const Duration(seconds: 7200))));
    });

    test('refreshAccountToken throws refreshFailed when Twitch rejects refresh token', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 400,
            'message': 'Invalid refresh token',
          }),
          400,
        );
      });

      final service = TwitchAuthService(httpClient: client);
      const stale = AuthAccount(
        accessToken: 'old_access_tok',
        refreshToken: 'revoked_refresh_tok',
        clientId: 'test_client_id',
        userId: '123456',
        login: 'echo_user',
        displayName: 'EchoUser',
      );

      await expectLater(
        service.refreshAccountToken(stale),
        throwsA(
          isA<TwitchAuthException>().having(
            (e) => e.code,
            'code',
            TwitchAuthErrorCode.refreshFailed,
          ),
        ),
      );
    });

    test('TwitchHelixService retries once on 401 after refreshing token', () async {
      var callCount = 0;
      var refreshCalls = 0;

      final mockHttp = MockClient((req) async {
        callCount++;
        if (callCount == 1) {
          expect(req.headers['Authorization'], equals('Bearer expired_tok'));
          return http.Response('{"error":"Unauthorized"}', 401);
        }
        expect(req.headers['Authorization'], equals('Bearer refreshed_tok'));
        return http.Response(
          jsonEncode(<String, Object?>{
            'data': <Map<String, Object?>>[
              <String, Object?>{'id': '999', 'login': 'forsen'},
            ],
          }),
          200,
        );
      });

      const oldAccount = AuthAccount(
        accessToken: 'expired_tok',
        refreshToken: 'ref_tok',
        clientId: 'test_client_id',
        userId: '123',
        login: 'echo_user',
        displayName: 'EchoUser',
      );

      final helix = TwitchHelixService(
        httpClient: mockHttp,
        onUnauthorized: () async {
          refreshCalls++;
          return oldAccount.copyWith(accessToken: 'refreshed_tok');
        },
      );

      final userId = await helix.resolveUserId(
        login: 'forsen',
        account: oldAccount,
      );
      expect(userId, equals('999'));
      expect(refreshCalls, equals(1));
      expect(callCount, equals(2));
    });

    test('AppStorage persists tokens in SecureTokenStorage, not plaintext settings JSON', () async {
      final tmpDir = await Directory.systemTemp.createTemp('echochat_auth_test_');
      try {
        final settingsFile = File('${tmpDir.path}${Platform.pathSeparator}state.json');
        final tokenFile = File('${tmpDir.path}${Platform.pathSeparator}tokens.dat');
        final tokenStorage = SecureTokenStorage(file: tokenFile);
        final storage = AppStorage(
          file: settingsFile,
          tokenStorage: tokenStorage,
        );

        final account = AuthAccount(
          accessToken: 'super_secret_access_123',
          refreshToken: 'super_secret_refresh_456',
          clientId: 'test_client_id',
          userId: '123',
          login: 'echo_user',
          displayName: 'EchoUser',
          expiresAt: DateTime.utc(2026, 12, 28, 16),
        );

        await storage.save(AppSettings(account: account));

        final plainJson = await settingsFile.readAsString();
        expect(plainJson, isNot(contains('super_secret_access_123')));
        expect(plainJson, isNot(contains('super_secret_refresh_456')));

        final loaded = await storage.load();
        expect(loaded.account, isNotNull);
        expect(loaded.account!.accessToken, equals('super_secret_access_123'));
        expect(loaded.account!.refreshToken, equals('super_secret_refresh_456'));
        expect(
          loaded.account!.expiresAt,
          equals(DateTime.utc(2026, 12, 28, 16)),
        );
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });
  });
}
