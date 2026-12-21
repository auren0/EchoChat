import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/storage/app_storage.dart';

/// Twitch OAuth login via localhost:3000 redirect + token validation.
class TwitchAuthService {
  TwitchAuthService({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  /// Built-in Twitch OAuth Client ID so regular users can sign in with one click.
  /// Can be overridden at compile time via `--dart-define=ECHOCHAT_TWITCH_CLIENT_ID=...`
  /// or at runtime in Settings -> Account -> Advanced.
  static const String builtInClientId = String.fromEnvironment(
    'ECHOCHAT_TWITCH_CLIENT_ID',
    defaultValue: 'q6batx0epp608isickayubi39itsckt',
  );

  static String resolveClientId(String customOverride) {
    final trimmed = customOverride.trim();
    return trimmed.isNotEmpty ? trimmed : builtInClientId;
  }

  static const String redirectUri = 'http://localhost:3000';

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
  HttpServer? _server;

  Uri buildAuthorizeUrl(String clientId) {
    return Uri.https('id.twitch.tv', '/oauth2/authorize', <String, String>{
      'client_id': clientId.trim(),
      'redirect_uri': redirectUri,
      'response_type': 'token',
      'scope': scopes.join(' '),
      'force_verify': 'true',
    });
  }

  /// Starts a temporary localhost:3000 HTTP server, opens the Twitch OAuth page
  /// in the system browser, captures the `#access_token`, and validates it.
  Future<AuthAccount> loginWithBrowser({
    required String clientId,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw StateError('Please provide a Twitch Client ID first.');
    }

    await cancelPendingLogin();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 3000);
    _server = server;

    final tokenCompleter = Completer<String>();
    final authUrl = buildAuthorizeUrl(trimmedId);

    // Serve tiny HTML bridge that reads window.location.hash and posts token back.
    // ignore: unawaited_futures
    _serveCallback(server, tokenCompleter);

    final launched = await launchUrl(
      authUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      await cancelPendingLogin();
      throw StateError('Could not open browser for Twitch login.');
    }

    try {
      final token = await tokenCompleter.future.timeout(timeout);
      return await validateToken(token);
    } finally {
      await cancelPendingLogin();
    }
  }

  Future<void> _serveCallback(
    HttpServer server,
    Completer<String> completer,
  ) async {
    try {
      await for (final req in server) {
        final uri = req.uri;
        if (uri.path == '/token') {
          final token = uri.queryParameters['access_token'];
          final err = uri.queryParameters['error'];
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(
              token != null && token.isNotEmpty
                  ? '<!doctype html><html><body style="font-family:system-ui;background:#101116;color:#eee;display:flex;align-items:center;justify-content:center;height:100vh"><div><h2>EchoChat connected to Twitch!</h2><p>You can close this tab and return to EchoChat.</p></div></body></html>'
                  : '<!doctype html><html><body style="font-family:system-ui;background:#101116;color:#f88;display:flex;align-items:center;justify-content:center;height:100vh"><div><h2>Login failed</h2><p>${err ?? 'Missing token'}</p></div></body></html>',
            );
          await req.response.close();
          if (!completer.isCompleted) {
            if (token != null && token.isNotEmpty) {
              completer.complete(token);
            } else {
              completer.completeError(
                StateError('Twitch OAuth error: ${err ?? 'cancelled'}'),
              );
            }
          }
          break;
        } else {
          // Initial redirect from Twitch carries #access_token in the URL fragment.
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write('''
<!doctype html>
<html>
<head><meta charset="utf-8"><title>EchoChat Twitch Login</title></head>
<body style="font-family:system-ui;background:#101116;color:#eee;display:flex;align-items:center;justify-content:center;height:100vh">
  <p>Completing EchoChat sign-in…</p>
  <script>
    const params = new URLSearchParams(window.location.hash.substring(1));
    const token = params.get('access_token');
    const err = params.get('error') || params.get('error_description');
    if (token) {
      window.location.replace('/token?access_token=' + encodeURIComponent(token));
    } else {
      window.location.replace('/token?error=' + encodeURIComponent(err || 'no_token'));
    }
  </script>
</body>
</html>''');
          await req.response.close();
        }
      }
    } catch (e) {
      if (!completer.isCompleted) completer.completeError(e);
    }
  }

  /// Validates an OAuth token via Twitch's `/oauth2/validate` endpoint.
  Future<AuthAccount> validateToken(String rawToken) async {
    final token = rawToken.replaceFirst('oauth:', '').trim();
    if (token.isEmpty) {
      throw ArgumentError('OAuth token cannot be empty.');
    }
    final resp = await _http
        .get(
          Uri.parse('https://id.twitch.tv/oauth2/validate'),
          headers: <String, String>{'Authorization': 'OAuth $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) {
      throw StateError('Invalid Twitch OAuth token (HTTP ${resp.statusCode}).');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final login = (data['login'] as String?)?.toLowerCase() ?? '';
    final userId = (data['user_id'] as String?) ?? '';
    final clientId = (data['client_id'] as String?) ?? '';
    final rawScopes = data['scopes'] as List<dynamic>?;
    final grantedScopes =
        rawScopes?.whereType<String>().toList(growable: false) ??
        const <String>[];
    if (login.isEmpty) {
      throw StateError('Token validation did not return a Twitch username.');
    }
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
              headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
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
    );
  }

  Future<void> cancelPendingLogin() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  void dispose() {
    // ignore: unawaited_futures
    cancelPendingLogin();
    _http.close();
  }
}
