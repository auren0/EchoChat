import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'irc_parser.dart';

enum ConnectionStatus { disconnected, connecting, connected, reconnecting }

/// Persistent Twitch IRCv3 WebSocket client.
///
/// - Works anonymously (`justinfan<id>`) for instant read-only chat.
/// - Upgrades to authenticated OAuth (`PASS oauth:<token>`, `NICK <login>`)
///   for sending messages and receiving user-specific tags.
/// - Automatic exponential backoff reconnect (1s -> 30s), PING/PONG keepalive,
///   RECONNECT handling, and channel re-joining.
class TwitchIrcClient {
  TwitchIrcClient({
    Uri? endpoint,
  }) : _endpoint = endpoint ?? Uri.parse('wss://irc-ws.chat.twitch.tv:443');

  final Uri _endpoint;

  WebSocket? _socket;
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

  String? _oauthToken;
  String? _username;
  String _activeNick = 'justinfan${10000 + math.Random().nextInt(89999)}';

  Stream<ParsedIrcMessage> get messages => _messages.stream;
  Stream<ConnectionStatus> get statusStream => _status.stream;
  ConnectionStatus get status => _currentStatus;
  bool get isAuthenticated =>
      _oauthToken != null &&
      _oauthToken!.isNotEmpty &&
      _username != null &&
      _username!.isNotEmpty;
  String? get authenticatedLogin => _username;
  Set<String> get joinedChannels => Set<String>.unmodifiable(_channels);

  void _setStatus(ConnectionStatus next) {
    if (_currentStatus == next || _disposed) return;
    _currentStatus = next;
    _status.add(next);
  }

  /// Configures OAuth credentials (or null for anonymous) and reconnects if active.
  Future<void> configureAuth({String? oauthToken, String? username}) async {
    final normalizedToken = oauthToken?.replaceFirst('oauth:', '').trim();
    final normalizedUser = username?.trim().toLowerCase();
    final changed =
        _oauthToken != normalizedToken || _username != normalizedUser;
    _oauthToken = normalizedToken;
    _username = normalizedUser;
    if (!changed) return;

    if (_socket != null || _channels.isNotEmpty) {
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

    _intentionalClose = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _setStatus(ConnectionStatus.connecting);

    try {
      final ws = await WebSocket.connect(
        _endpoint.toString(),
      ).timeout(const Duration(seconds: 12));
      if (_disposed || _intentionalClose) {
        await ws.close();
        return;
      }

      _socket = ws;
      _backoffSeconds = 1;

      _sub = ws.listen(
        _onData,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );

      // Authenticate (OAuth or anonymous justinfan)
      _sendRaw(
        'CAP REQ :twitch.tv/tags twitch.tv/commands twitch.tv/membership',
      );
      if (isAuthenticated) {
        _activeNick = _username!;
        _sendRaw('PASS oauth:$_oauthToken');
        _sendRaw('NICK $_activeNick');
      } else {
        _activeNick = 'justinfan${10000 + math.Random().nextInt(89999)}';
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
      _handleDisconnect();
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
            _handleDisconnect();
            return;
          } else {
            _messages.add(parsed);
          }
        }
      }
      start = end + 1;
    }
  }

  void _handleDisconnect() {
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
      _handleDisconnect();
    }
  }

  Future<void> disconnect({bool keepChannels = false}) async {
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
    _setStatus(ConnectionStatus.disconnected);
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _messages.close();
    await _status.close();
  }
}
