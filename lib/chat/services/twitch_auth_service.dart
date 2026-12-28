import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';

/// Structured error categories for Twitch OAuth flows so the UI can show
/// localized user-friendly messages and safe diagnostic details.
enum TwitchAuthErrorCode {
  noInternet,
  transientError,
  codeExpired,
  accessDenied,
  invalidClientId,
  unexpectedResponse,
  refreshFailed,
  cancelled,
}

/// Exception thrown by [TwitchAuthService]. [debugDetails] never includes
/// OAuth access tokens, refresh tokens, or device codes.
@immutable
class TwitchAuthException implements Exception {
  const TwitchAuthException({
    required this.code,
    required this.debugDetails,
    this.httpStatus,
    this.oauthError,
  });

  final TwitchAuthErrorCode code;
  final String debugDetails;
  final int? httpStatus;
  final String? oauthError;

  /// True for transient connectivity, timeout, rate-limit, or Twitch 5xx
  /// errors where the user's session MUST be preserved and retried.
  bool get isTransient =>
      code == TwitchAuthErrorCode.noInternet ||
      code == TwitchAuthErrorCode.transientError ||
      (httpStatus != null && (httpStatus! >= 500 || httpStatus == 429));

  /// True only when Twitch definitively rejected the refresh token / client
  /// (e.g., HTTP 400/401 `invalid_grant` / `Invalid refresh token`).
  bool get isDefinitiveRefreshFailure {
    if (isTransient) return false;
    if (code == TwitchAuthErrorCode.invalidClientId) return true;
    if (code != TwitchAuthErrorCode.refreshFailed) return false;
    return httpStatus == null || httpStatus == 400 || httpStatus == 401;
  }

  @override
  String toString() => 'TwitchAuthException(${code.name}): $debugDetails';
}

/// Active Twitch Device Code Grant session returned by `POST /oauth2/device`.
@immutable
class DeviceCodeSession {
  const DeviceCodeSession({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresIn,
    required this.interval,
    required this.expiresAt,
  });

  final String deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Duration expiresIn;
  final Duration interval;
  final DateTime expiresAt;
}

/// Token payload returned by `POST /oauth2/token` (device code or refresh).
@immutable
class DeviceTokenResponse {
  const DeviceTokenResponse({
    required this.accessToken,
    this.refreshToken,
    this.expiresIn,
    this.scopes = const <String>[],
  });

  final String accessToken;
  final String? refreshToken;
  final Duration? expiresIn;
  final List<String> scopes;
}

/// Outcome of a single poll against `POST /oauth2/token`.
enum DevicePollStepStatus { pending, slowDown, authorized, denied, expired }

@immutable
class DevicePollStepResult {
  const DevicePollStepResult({
    required this.status,
    this.tokens,
    this.nextInterval,
  });

  final DevicePollStepStatus status;
  final DeviceTokenResponse? tokens;
  final Duration? nextInterval;
}

/// Twitch OAuth service using the public-client Device Code Grant flow,
/// automatic token refresh, and token validation.
class TwitchAuthService {
  TwitchAuthService({
    http.Client? httpClient,
    DateTime Function()? clock,
  }) : _http = httpClient ?? http.Client(),
       _clock = clock ?? (() => DateTime.now().toUtc());

  static const String _deviceEndpoint = 'https://id.twitch.tv/oauth2/device';
  static const String _tokenEndpoint = 'https://id.twitch.tv/oauth2/token';
  static const String _validateEndpoint =
      'https://id.twitch.tv/oauth2/validate';
  static const String _deviceGrantType =
      'urn:ietf:params:oauth:grant-type:device_code';

  /// Default built-in Twitch Public Client ID compiled into all builds
  /// (debug, release, installer) without requiring `--dart-define`.
  static const String defaultClientId = 'q6batx0epp608isickayubi39itsckt';

  /// Effective built-in Client ID. Optional compile-time override via
  /// `--dart-define=ECHOCHAT_TWITCH_CLIENT_ID=...` falls back to
  /// [defaultClientId] if unset or empty.
  static const String builtInClientId = String.fromEnvironment(
    'ECHOCHAT_TWITCH_CLIENT_ID',
    defaultValue: defaultClientId,
  );

  /// Resolves the active Client ID compiled into the app (defaulting to
  /// [defaultClientId] unless overridden at build time via
  /// `--dart-define=ECHOCHAT_TWITCH_CLIENT_ID=...`).
  static String resolveClientId() {
    final envId = builtInClientId.trim();
    return envId.isNotEmpty ? envId : defaultClientId;
  }

  /// Masks a Client ID for diagnostics (e.g. `q6ba…sckt`).
  static String maskClientId(String clientId) {
    final trimmed = clientId.trim();
    if (trimmed.isEmpty) return '(empty)';
    if (trimmed.length <= 8) return '****';
    return '${trimmed.substring(0, 4)}…${trimmed.substring(trimmed.length - 4)}';
  }

  /// Minimal set of Twitch OAuth scopes actually required by EchoChat features
  /// (chat, moderation, AutoMod, slash commands, blocked terms, polls/predictions).
  static const List<String> scopes = <String>[
    'chat:read',
    'chat:edit',
    'moderator:manage:banned_users',
    'moderator:manage:chat_messages',
    'moderator:manage:automod',
    'moderator:manage:chat_settings',
    'moderator:manage:announcements',
    'moderator:manage:shoutouts',
    'moderator:manage:blocked_terms',
    'moderator:read:chatters',
    'channel:manage:vips',
    'channel:manage:moderators',
    'channel:manage:raids',
    'channel:manage:broadcast',
    'channel:read:polls',
    'channel:read:predictions',
    'user:manage:blocked_users',
  ];

  /// Scopes checked for the core moderation experience.
  static const List<String> moderationScopes = <String>[
    'moderator:manage:banned_users',
    'moderator:manage:chat_messages',
    'moderator:manage:automod',
  ];

  final http.Client _http;
  final DateTime Function() _clock;

  /// Step 1 of Twitch Device Code Grant: requests a `device_code`, `user_code`,
  /// and `verification_uri` from `POST https://id.twitch.tv/oauth2/device`.
  Future<DeviceCodeSession> startDeviceCodeFlow({
    required String clientId,
  }) async {
    final trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.invalidClientId,
        debugDetails: 'Client ID is empty.',
      );
    }

    final http.Response resp;
    try {
      resp = await _http
          .post(
            Uri.parse(_deviceEndpoint),
            headers: const <String, String>{
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: <String, String>{
              'client_id': trimmedId,
              'scopes': scopes.join(' '),
            },
          )
          .timeout(const Duration(seconds: 12));
    } on SocketException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Network error contacting id.twitch.tv: ${e.message}',
      );
    } on TimeoutException {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Timed out contacting id.twitch.tv/oauth2/device.',
      );
    } on http.ClientException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'HTTP client error: ${e.message}',
      );
    }

    final payload = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode != 200) {
      final errMsg = _extractOAuthError(payload);
      if (_isClientIdError(resp.statusCode, errMsg)) {
        throw TwitchAuthException(
          code: TwitchAuthErrorCode.invalidClientId,
          httpStatus: resp.statusCode,
          debugDetails:
              'Twitch rejected Client ID (${maskClientId(trimmedId)}): HTTP ${resp.statusCode} $errMsg',
        );
      }
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        httpStatus: resp.statusCode,
        debugDetails:
            'POST /oauth2/device failed: HTTP ${resp.statusCode} ${errMsg.isNotEmpty ? errMsg : "(no details)"}',
      );
    }

    final deviceCode = (payload?['device_code'] as String?)?.trim() ?? '';
    final userCode = (payload?['user_code'] as String?)?.trim() ?? '';
    final uriRaw =
        (payload?['verification_uri'] as String?)?.trim() ??
        'https://www.twitch.tv/activate';
    final expiresInSec = ((payload?['expires_in'] as num?)?.toInt() ?? 1800)
        .clamp(30, 7200);
    final intervalSec = ((payload?['interval'] as num?)?.toInt() ?? 5).clamp(
      1,
      60,
    );

    final verificationUri = Uri.tryParse(uriRaw);
    if (deviceCode.isEmpty ||
        userCode.isEmpty ||
        verificationUri == null ||
        !verificationUri.hasScheme) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        httpStatus: 200,
        debugDetails:
            'POST /oauth2/device returned incomplete device_code or user_code.',
      );
    }

    final now = _clock();
    final expiresIn = Duration(seconds: expiresInSec);
    return DeviceCodeSession(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: verificationUri,
      expiresIn: expiresIn,
      interval: Duration(seconds: intervalSec),
      expiresAt: now.add(expiresIn),
    );
  }

  /// Performs a single poll against `POST https://id.twitch.tv/oauth2/token`.
  Future<DevicePollStepResult> pollDeviceCodeOnce({
    required String clientId,
    required String deviceCode,
    required Duration currentInterval,
  }) async {
    final trimmedId = clientId.trim();
    final http.Response resp;
    try {
      resp = await _http
          .post(
            Uri.parse(_tokenEndpoint),
            headers: const <String, String>{
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: <String, String>{
              'client_id': trimmedId,
              'scopes': scopes.join(' '),
              'device_code': deviceCode,
              'grant_type': _deviceGrantType,
            },
          )
          .timeout(const Duration(seconds: 12));
    } on SocketException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Network error polling token endpoint: ${e.message}',
      );
    } on TimeoutException {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Timed out polling id.twitch.tv/oauth2/token.',
      );
    } on http.ClientException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'HTTP client error polling token: ${e.message}',
      );
    }

    final payload = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode == 200) {
      final tokens = _parseTokenPayload(payload);
      if (tokens == null) {
        throw const TwitchAuthException(
          code: TwitchAuthErrorCode.unexpectedResponse,
          httpStatus: 200,
          debugDetails: 'Token endpoint returned 200 without access_token.',
        );
      }
      return DevicePollStepResult(
        status: DevicePollStepStatus.authorized,
        tokens: tokens,
      );
    }

    final errMsg = _extractOAuthError(payload);
    final normalized = errMsg.toLowerCase();

    if (normalized.contains('authorization_pending')) {
      return const DevicePollStepResult(status: DevicePollStepStatus.pending);
    }
    if (normalized.contains('slow_down')) {
      final bumped = currentInterval + const Duration(seconds: 5);
      return DevicePollStepResult(
        status: DevicePollStepStatus.slowDown,
        nextInterval: bumped,
      );
    }
    if (normalized.contains('access_denied')) {
      return const DevicePollStepResult(status: DevicePollStepStatus.denied);
    }
    if (normalized.contains('expired_token') ||
        normalized.contains('invalid device code')) {
      return const DevicePollStepResult(status: DevicePollStepStatus.expired);
    }
    if (_isClientIdError(resp.statusCode, errMsg)) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.invalidClientId,
        httpStatus: resp.statusCode,
        debugDetails:
            'Twitch rejected Client ID (${maskClientId(trimmedId)}): HTTP ${resp.statusCode} $errMsg',
      );
    }

    throw TwitchAuthException(
      code: TwitchAuthErrorCode.unexpectedResponse,
      httpStatus: resp.statusCode,
      debugDetails:
          'POST /oauth2/token failed: HTTP ${resp.statusCode} ${errMsg.isNotEmpty ? errMsg : "(no details)"}',
    );
  }

  /// Polls Twitch's token endpoint until the user authorizes the device code,
  /// denies it, the code expires, or [isCancelled] returns true.
  /// On success, validates the access token and returns the full [AuthAccount]
  /// including `refreshToken` and `expiresAt`.
  Future<AuthAccount> pollUntilAuthorized({
    required String clientId,
    required DeviceCodeSession session,
    bool Function()? isCancelled,
    void Function(Duration interval)? onIntervalChanged,
    Future<void> Function(Duration duration)? sleep,
  }) async {
    final waiter = sleep ?? Future<void>.delayed;
    var interval = session.interval;

    while (true) {
      if (isCancelled?.call() ?? false) {
        throw const TwitchAuthException(
          code: TwitchAuthErrorCode.cancelled,
          debugDetails: 'Sign-in cancelled by user.',
        );
      }

      final now = _clock();
      if (!now.isBefore(session.expiresAt)) {
        throw const TwitchAuthException(
          code: TwitchAuthErrorCode.codeExpired,
          debugDetails: 'Device authorization code expired before approval.',
        );
      }

      final remaining = session.expiresAt.difference(now);
      final waitDuration = interval < remaining ? interval : remaining;
      await waiter(waitDuration);

      if (isCancelled?.call() ?? false) {
        throw const TwitchAuthException(
          code: TwitchAuthErrorCode.cancelled,
          debugDetails: 'Sign-in cancelled by user.',
        );
      }

      if (!_clock().isBefore(session.expiresAt)) {
        throw const TwitchAuthException(
          code: TwitchAuthErrorCode.codeExpired,
          debugDetails: 'Device authorization code expired before approval.',
        );
      }

      final step = await pollDeviceCodeOnce(
        clientId: clientId,
        deviceCode: session.deviceCode,
        currentInterval: interval,
      );

      switch (step.status) {
        case DevicePollStepStatus.pending:
          continue;
        case DevicePollStepStatus.slowDown:
          interval = step.nextInterval ?? (interval + const Duration(seconds: 5));
          onIntervalChanged?.call(interval);
          continue;
        case DevicePollStepStatus.denied:
          throw const TwitchAuthException(
            code: TwitchAuthErrorCode.accessDenied,
            debugDetails: 'User denied authorization on Twitch.',
          );
        case DevicePollStepStatus.expired:
          throw const TwitchAuthException(
            code: TwitchAuthErrorCode.codeExpired,
            debugDetails: 'Twitch reported expired_token for device code.',
          );
        case DevicePollStepStatus.authorized:
          final tokens = step.tokens!;
          return validateToken(
            tokens.accessToken,
            refreshToken: tokens.refreshToken,
            expiresIn: tokens.expiresIn,
          );
      }
    }
  }

  /// Exchanges a stored `refresh_token` for a new access + refresh token pair
  /// (`POST https://id.twitch.tv/oauth2/token`) WITHOUT running validation yet.
  ///
  /// Callers MUST persist the returned `refreshToken` atomically BEFORE using
  /// the new `accessToken`, because Twitch rotates refresh tokens for public
  /// clients on every successful exchange.
  Future<DeviceTokenResponse> exchangeRefreshToken({
    required String clientId,
    required String refreshToken,
  }) async {
    final trimmedRefresh = refreshToken.trim();
    if (trimmedRefresh.isEmpty) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.refreshFailed,
        debugDetails: 'No refresh token is stored for this account.',
      );
    }

    final resolvedClientId = clientId.trim().isNotEmpty
        ? clientId.trim()
        : resolveClientId();

    final http.Response resp;
    try {
      resp = await _http
          .post(
            Uri.parse(_tokenEndpoint),
            headers: const <String, String>{
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: <String, String>{
              'client_id': resolvedClientId,
              'grant_type': 'refresh_token',
              'refresh_token': trimmedRefresh,
            },
          )
          .timeout(const Duration(seconds: 12));
    } on SocketException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Network error refreshing token: ${e.message}',
      );
    } on TimeoutException {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Timed out refreshing Twitch token.',
      );
    } on http.ClientException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'HTTP client error refreshing token: ${e.message}',
      );
    }

    final payload = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode != 200) {
      final errMsg = _extractOAuthError(payload);
      if (resp.statusCode >= 500 || resp.statusCode == 429) {
        throw TwitchAuthException(
          code: TwitchAuthErrorCode.transientError,
          httpStatus: resp.statusCode,
          oauthError: errMsg,
          debugDetails:
              'Transient Twitch refresh error: HTTP ${resp.statusCode} ${errMsg.isNotEmpty ? errMsg : "(no details)"}',
        );
      }
      if (_isClientIdError(resp.statusCode, errMsg)) {
        throw TwitchAuthException(
          code: TwitchAuthErrorCode.invalidClientId,
          httpStatus: resp.statusCode,
          oauthError: errMsg,
          debugDetails:
              'Twitch rejected Client ID (${maskClientId(resolvedClientId)}): HTTP ${resp.statusCode} $errMsg',
        );
      }
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.refreshFailed,
        httpStatus: resp.statusCode,
        oauthError: errMsg,
        debugDetails:
            'Token refresh rejected: HTTP ${resp.statusCode} ${errMsg.isNotEmpty ? errMsg : "(no details)"}',
      );
    }

    final tokens = _parseTokenPayload(payload);
    if (tokens == null) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.transientError,
        httpStatus: 200,
        debugDetails: 'Token refresh returned 200 without access_token.',
      );
    }
    return tokens;
  }

  /// Refreshes an expired or expiring access token using the stored
  /// `refresh_token` for a Public Twitch client (no client_secret required).
  Future<AuthAccount> refreshAccountToken(AuthAccount account) async {
    final refreshToken = account.refreshToken?.trim() ?? '';
    final tokens = await exchangeRefreshToken(
      clientId: account.clientId,
      refreshToken: refreshToken,
    );

    final nextRefresh =
        (tokens.refreshToken != null && tokens.refreshToken!.isNotEmpty)
        ? tokens.refreshToken
        : refreshToken;

    final validated = await validateToken(
      tokens.accessToken,
      refreshToken: nextRefresh,
      expiresIn: tokens.expiresIn,
    );

    return validated.copyWith(
      avatarUrl: validated.avatarUrl ?? account.avatarUrl,
      displayName: validated.displayName.isNotEmpty
          ? validated.displayName
          : account.displayName,
    );
  }

  /// Validates an OAuth token via Twitch's `/oauth2/validate` endpoint and
  /// enriches the account with display name and avatar.
  Future<AuthAccount> validateToken(
    String rawToken, {
    String? refreshToken,
    Duration? expiresIn,
  }) async {
    final token = rawToken.replaceFirst('oauth:', '').trim();
    if (token.isEmpty) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        debugDetails: 'OAuth token is empty.',
      );
    }

    final http.Response resp;
    try {
      resp = await _http
          .get(
            Uri.parse(_validateEndpoint),
            headers: <String, String>{'Authorization': 'OAuth $token'},
          )
          .timeout(const Duration(seconds: 10));
    } on SocketException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Network error validating token: ${e.message}',
      );
    } on TimeoutException {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'Timed out validating Twitch token.',
      );
    } on http.ClientException catch (e) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.noInternet,
        debugDetails: 'HTTP client error validating token: ${e.message}',
      );
    }

    if (resp.statusCode != 200) {
      throw TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        httpStatus: resp.statusCode,
        debugDetails: 'Token validation failed: HTTP ${resp.statusCode}.',
      );
    }

    final data = _tryDecodeJsonMap(resp.body);
    if (data == null) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        httpStatus: 200,
        debugDetails: 'Token validation returned invalid JSON.',
      );
    }

    final login = (data['login'] as String?)?.toLowerCase() ?? '';
    final userId = (data['user_id'] as String?) ?? '';
    final clientId = (data['client_id'] as String?) ?? '';
    final rawScopes = data['scopes'] as List<dynamic>?;
    final grantedScopes =
        rawScopes?.whereType<String>().toList(growable: false) ??
        const <String>[];
    final validateExpiresSec = (data['expires_in'] as num?)?.toInt();

    if (login.isEmpty) {
      throw const TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        httpStatus: 200,
        debugDetails: 'Token validation did not return a Twitch username.',
      );
    }

    final effectiveExpiresIn =
        expiresIn ??
        (validateExpiresSec != null && validateExpiresSec > 0
            ? Duration(seconds: validateExpiresSec)
            : null);
    final expiresAt = effectiveExpiresIn != null
        ? _clock().add(effectiveExpiresIn)
        : null;

    var displayName = login;
    String? avatarUrl;

    // Enrich with real displayName & avatar via Helix (fallback to IVR).
    if (userId.isNotEmpty && clientId.isNotEmpty) {
      try {
        final userResp = await _http
            .get(
              Uri.parse('https://api.twitch.tv/helix/users?id=$userId'),
              headers: <String, String>{
                'Authorization': 'Bearer $token',
                'Client-Id': clientId,
              },
            )
            .timeout(const Duration(seconds: 6));
        if (userResp.statusCode == 200) {
          final users =
              (jsonDecode(userResp.body) as Map<String, dynamic>)['data']
                  as List<dynamic>?;
          if (users != null && users.isNotEmpty && users.first is Map) {
            final u = users.first as Map<String, dynamic>;
            final dn = u['display_name']?.toString();
            if (dn != null && dn.isNotEmpty) displayName = dn;
            avatarUrl = u['profile_image_url']?.toString();
          }
        }
      } catch (_) {}
    }

    if (avatarUrl == null || avatarUrl.isEmpty) {
      try {
        final ivrResp = await _http
            .get(
              Uri.parse('https://api.ivr.fi/v2/twitch/user?login=$login'),
              headers: const <String, String>{'User-Agent': 'EchoChat/0.2'},
            )
            .timeout(const Duration(seconds: 6));
        if (ivrResp.statusCode == 200) {
          final list = jsonDecode(ivrResp.body);
          if (list is List && list.isNotEmpty && list.first is Map) {
            final u = list.first as Map<String, dynamic>;
            final dn = u['displayName']?.toString();
            if (dn != null && dn.isNotEmpty) displayName = dn;
            avatarUrl = u['logo']?.toString();
          }
        }
      } catch (_) {}
    }

    return AuthAccount(
      accessToken: token,
      clientId: clientId,
      userId: userId,
      login: login,
      displayName: displayName,
      avatarUrl: avatarUrl,
      scopes: grantedScopes,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
  }

  static Map<String, dynamic>? _tryDecodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static String _extractOAuthError(Map<String, dynamic>? payload) {
    if (payload == null) return '';
    final msg = payload['message']?.toString().trim();
    if (msg != null && msg.isNotEmpty) return msg;
    final err = payload['error']?.toString().trim();
    if (err != null && err.isNotEmpty) return err;
    final desc = payload['error_description']?.toString().trim();
    if (desc != null && desc.isNotEmpty) return desc;
    return '';
  }

  static bool _isClientIdError(int statusCode, String errMsg) {
    final lower = errMsg.toLowerCase();
    return lower.contains('invalid client') ||
        lower.contains('invalid_client') ||
        lower.contains('client_id') ||
        lower.contains('public client') ||
        (statusCode == 400 && lower.contains('client'));
  }

  static DeviceTokenResponse? _parseTokenPayload(Map<String, dynamic>? payload) {
    if (payload == null) return null;
    final access = (payload['access_token'] as String?)?.trim() ?? '';
    if (access.isEmpty) return null;
    final refresh = (payload['refresh_token'] as String?)?.trim();
    final expiresInSec = (payload['expires_in'] as num?)?.toInt();
    final rawScope = payload['scope'];
    final scopes = switch (rawScope) {
      final List<dynamic> list => list.whereType<String>().toList(),
      final String s => s.split(' ').where((e) => e.isNotEmpty).toList(),
      _ => const <String>[],
    };
    return DeviceTokenResponse(
      accessToken: access,
      refreshToken: (refresh == null || refresh.isEmpty) ? null : refresh,
      expiresIn: (expiresInSec != null && expiresInSec > 0)
          ? Duration(seconds: expiresInSec)
          : null,
      scopes: scopes,
    );
  }

  void dispose() {
    _http.close();
  }
}
