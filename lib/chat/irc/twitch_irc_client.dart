import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'irc_parser.dart';

enum ConnectionStatus { disconnected, connecting, connected, reconnecting }

/// Credentials snapshot used by [TwitchIrcClient] when authenticating a socket.
typedef IrcAuthCredentials = ({String accessToken, String username});

/// Minimal transport interface so [TwitchIrcClient] can be unit-tested with a
/// fake socket without real network I/O.
abstract interface class IrcSocketTransport {
  Stream<dynamic> get stream;
  void add(String data);
  Future<void> close();
}

class _WebSocketIrcTransport implements IrcSocketTransport {
  _WebSocketIrcTransport(this._ws);

  final WebSocket _ws;

  @override
  Stream<dynamic> get stream => _ws;

  @override
  void add(String data) => _ws.add(data);

  @override
  Future<void> close() => _ws.close();
}

/// Persistent Twitch IRCv3 WebSocket client.
///
/// - Works anonymously (`justinfan<id>`) for instant read-only chat.
/// - Upgrades to authenticated OAuth (`PASS oauth:<token>`, `NICK <login>`)
///   using the CURRENT token from [authProvider] on every connect/reconnect.
/// - On `:tmi.twitch.tv NOTICE * :Login authentication failed`, triggers ONE
///   single-flight refresh via [onAuthFailed] and reconnects with the fresh
///   token.
/// - Automatic exponential backoff reconnect (1s -> 30s), PING/PONG keepalive,
///   RECONNECT handling, and channel re-joining.
class TwitchIrcClient {
  TwitchIrcClient({
    Uri? endpoint,
    this._authProvider,
    this._onAuthFailed,
    this._onLog,
    Future<IrcSocketTransport> Function(Uri endpoint)? socketConnector,
  }) : _endpoint = endpoint ?? Uri.parse('wss://irc-ws.chat.twitch.tv:443'),
       _socketConnector = socketConnector ?? _defaultConnectSocket;

  static Future<IrcSocketTransport> _defaultConnectSocket(Uri uri) async {
    // ignore: close_sinks
    final ws = await WebSocket.connect(
      uri.toString(),
    ).timeout(const Duration(seconds: 12));
    return _WebSocketIrcTransport(ws);
  }

  final Uri _endpoint;
  final IrcAuthCredentials? Function()? _authProvider;
  final Future<IrcAuthCredentials?> Function(String? failedToken)?
  _onAuthFailed;
  final void Function(String event, String? details)? _onLog;
  final Future<IrcSocketTransport> Function(Uri endpoint) _socketConnector;

  IrcSocketTransport? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  final StreamController<ParsedIrcMessage> _messages =
      StreamController<ParsedIrcMessage>.broadcast();
  final StreamController<ConnectionStatus> _status =
      StreamController<ConnectionStatus>.broadcast();

  final Set<String> _channels = <String>{};
  ConnectionStatus _currentStatus = ConnectionStatus.disconnected;
  int _backoffSeconds = 1;
  bool _disposed = false;
  bool _intentionalClose = false;
  int _connectionGen = 0;

  String? _oauthToken;
  String? _username;
  String? _sentTokenForConnection;
  bool _authRefreshInProgress = false;
  String? _lastAuthFailedToken;
  String _activeNick = 'justinfan${10000 + math.Random().nextInt(89999)}';

  Stream<ParsedIrcMessage> get messages => _messages.stream;
  Stream<ConnectionStatus> get statusStream => _status.stream;
  ConnectionStatus get status => _currentStatus;

  IrcAuthCredentials? _resolveCurrentAuth() {
    final provided = _authProvider?.call();
    if (provided != null) {
      final tok = _normalizeToken(provided.accessToken);
      final user = _normalizeUser(provided.username);
      if (tok != null && user != null) {
        _oauthToken = tok;
        _username = user;
        return (accessToken: tok, username: user);
      }
      _oauthToken = null;
      _username = null;
      return null;
    }
    if (_oauthToken != null &&
        _oauthToken!.isNotEmpty &&
        _username != null &&
        _username!.isNotEmpty) {
      return (accessToken: _oauthToken!, username: _username!);
    }
    return null;
  }

  static String? _normalizeToken(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceFirst(RegExp(r'^oauth:', caseSensitive: false), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _normalizeUser(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().toLowerCase();
    return cleaned.isEmpty ? null : cleaned;
  }

  bool get isAuthenticated => _resolveCurrentAuth() != null;
  String? get authenticatedLogin => _resolveCurrentAuth()?.username;
  Set<String> get joinedChannels => Set<String>.unmodifiable(_channels);

  void _setStatus(ConnectionStatus next) {
    if (_currentStatus == next || _disposed) return;
    _currentStatus = next;
    _status.add(next);
  }

  /// Configures OAuth credentials (or null for anonymous) and reconnects if
  /// active or channels are tracked.
  Future<void> configureAuth({String? oauthToken, String? username}) async {
    final normalizedToken = _normalizeToken(oauthToken);
    final normalizedUser = _normalizeUser(username);
    final changed =
        _oauthToken != normalizedToken ||
        _username != normalizedUser ||
        _sentTokenForConnection != normalizedToken;
    _oauthToken = normalizedToken;
    _username = normalizedUser;
    if (normalizedToken != _lastAuthFailedToken) {
      _lastAuthFailedToken = null;
    }
    if (!changed) return;

    if (_socket != null ||
        _currentStatus == ConnectionStatus.connecting ||
        _currentStatus == ConnectionStatus.reconnecting ||
        _channels.isNotEmpty) {
      await disconnect(keepChannels: true);
      await connect();
    }
  }

  Future<void> connect() async {
    if (_disposed) return;
    if (_socket != null &&
        (_currentStatus == ConnectionStatus.connected ||
            _currentStatus == ConnectionStatus.connecting)) {
      return;
    }

    final gen = ++_connectionGen;
    _intentionalClose = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _setStatus(ConnectionStatus.connecting);

    try {
      // Always pull the latest credentials right before connecting.
      final creds = _resolveCurrentAuth();
      final ws = await _socketConnector(_endpoint);
      if (_disposed || _intentionalClose || gen != _connectionGen) {
        await ws.close();
        return;
      }

      // Re-read credentials after async connect in case a token refresh
      // completed while the TCP/TLS handshake was in progress.
      final latestCreds = _resolveCurrentAuth() ?? creds;

      _socket = ws;
      _backoffSeconds = 1;

      _sub = ws.stream.listen(
        _onData,
        onError: (_) => _handleDisconnect(gen),
        onDone: () => _handleDisconnect(gen),
        cancelOnError: true,
      );

      // Authenticate (OAuth or anonymous justinfan)
      _sendRaw(
        'CAP REQ :twitch.tv/tags twitch.tv/commands twitch.tv/membership',
      );
      if (latestCreds != null) {
        _activeNick = latestCreds.username;
        _sentTokenForConnection = latestCreds.accessToken;
        _sendRaw('PASS oauth:${latestCreds.accessToken}');
        _sendRaw('NICK $_activeNick');
      } else {
        _activeNick = 'justinfan${10000 + math.Random().nextInt(89999)}';
        _sentTokenForConnection = null;
        _sendRaw('PASS SCHMOOPIIE');
        _sendRaw('NICK $_activeNick');
      }

      _setStatus(ConnectionStatus.connected);

      // Re-join all tracked channels
      for (final ch in _channels) {
        _sendRaw('JOIN #$ch');
      }

      // Periodic keepalive ping every 4 minutes
      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(minutes: 4), (_) {
        _sendRaw('PING :echochat');
      });
    } catch (_) {
      _handleDisconnect(gen);
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String || _disposed) return;
    var start = 0;
    final len = raw.length;
    while (start < len) {
      var end = raw.indexOf('\n', start);
      if (end < 0) end = len;
      var lineEnd = end;
      if (lineEnd > start && raw.codeUnitAt(lineEnd - 1) == 0x0D /* \r */ ) {
        lineEnd--;
      }
      if (lineEnd > start) {
        final line = raw.substring(start, lineEnd);
        final parsed = IrcParser.parseLine(line);
        if (parsed != null) {
          if (parsed.command == 'PING') {
            _sendRaw('PONG :${parsed.trailing}');
          } else if (parsed.command == 'RECONNECT') {
            _handleDisconnect(_connectionGen);
            return;
          } else if (_isAuthFailureNotice(parsed)) {
            _onLog?.call(
              'irc_auth_failed_notice',
              'Twitch IRC rejected credentials (${parsed.trailing}).',
            );
            // ignore: unawaited_futures
            _handleIrcAuthFailure();
            return;
          } else {
            _messages.add(parsed);
          }
        }
      }
      start = end + 1;
    }
  }

  static bool _isAuthFailureNotice(ParsedIrcMessage parsed) {
    if (parsed.command != 'NOTICE') return false;
    final lower = parsed.trailing.toLowerCase();
    return lower.contains('login authentication failed') ||
        lower.contains('login unsuccessful') ||
        lower.contains('improperly formatted auth');
  }

  Future<void> _handleIrcAuthFailure() async {
    if (_disposed || _authRefreshInProgress) return;
    final failedToken = _sentTokenForConnection;
    if (failedToken == null || failedToken.isEmpty) return;

    // Avoid infinite refresh loops if the same token already failed once.
    if (_lastAuthFailedToken == failedToken) {
      _onLog?.call(
        'irc_auth_failed_retry_skipped',
        'Already attempted refresh for this token.',
      );
      return;
    }
    _lastAuthFailedToken = failedToken;

    final refresher = _onAuthFailed;
    if (refresher == null) return;

    _authRefreshInProgress = true;
    try {
      final refreshed = await refresher(failedToken);
      if (_disposed) return;
      if (refreshed != null) {
        final nextTok = _normalizeToken(refreshed.accessToken);
        final nextUser = _normalizeUser(refreshed.username);
        if (nextTok != null && nextUser != null && nextTok != failedToken) {
          _oauthToken = nextTok;
          _username = nextUser;
          _lastAuthFailedToken = null;
          _onLog?.call(
            'irc_auth_refreshed_reconnecting',
            'Reconnecting IRC with refreshed token.',
          );
          await disconnect(keepChannels: true);
          await connect();
        }
      }
    } finally {
      _authRefreshInProgress = false;
    }
  }

  void _handleDisconnect(int gen) {
    if (gen != _connectionGen) return;
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      // ignore: unawaited_futures
      sub.cancel();
    }
    final ws = _socket;
    _socket = null;
    if (ws != null) {
      // ignore: unawaited_futures
      ws.close();
    }

    if (_disposed || _intentionalClose) {
      _setStatus(ConnectionStatus.disconnected);
      return;
    }

    _setStatus(ConnectionStatus.reconnecting);
    final delay = Duration(seconds: _backoffSeconds);
    _backoffSeconds = math.min(_backoffSeconds * 2, 30);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  void joinChannel(String channel) {
    final normalized = channel.trim().toLowerCase().replaceFirst('#', '');
    if (normalized.isEmpty) return;
    final added = _channels.add(normalized);
    if (_socket != null && _currentStatus == ConnectionStatus.connected) {
      if (added) _sendRaw('JOIN #$normalized');
    } else if (_currentStatus == ConnectionStatus.disconnected) {
      // ignore: unawaited_futures
      connect();
    }
  }

  void partChannel(String channel) {
    final normalized = channel.trim().toLowerCase().replaceFirst('#', '');
    if (_channels.remove(normalized) &&
        _socket != null &&
        _currentStatus == ConnectionStatus.connected) {
      _sendRaw('PART #$normalized');
    }
  }

  /// Sends a chat message to [channel]. Requires authenticated OAuth login.
  bool sendMessage(
    String channel,
    String text, {
    String? replyParentMsgId,
  }) {
    if (!isAuthenticated ||
        _socket == null ||
        _currentStatus != ConnectionStatus.connected) {
      return false;
    }
    final cleaned = text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (cleaned.isEmpty) return false;
    final normalized = channel.trim().toLowerCase().replaceFirst('#', '');
    if (replyParentMsgId != null && replyParentMsgId.isNotEmpty) {
      _sendRaw(
        '@reply-parent-msg-id=$replyParentMsgId PRIVMSG #$normalized :$cleaned',
      );
    } else {
      _sendRaw('PRIVMSG #$normalized :$cleaned');
    }
    return true;
  }

  void _sendRaw(String line) {
    final ws = _socket;
    if (ws == null) return;
    try {
      ws.add('$line\r\n');
    } catch (_) {
      _handleDisconnect(_connectionGen);
    }
  }

  Future<void> disconnect({bool keepChannels = false}) async {
    _connectionGen++;
    _intentionalClose = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    if (!keepChannels) _channels.clear();
    await _sub?.cancel();
    _sub = null;
    await _socket?.close();
    _socket = null;
    _sentTokenForConnection = null;
    _setStatus(ConnectionStatus.disconnected);
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _messages.close();
    await _status.close();
  }
}
