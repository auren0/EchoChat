import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';
import '../models/moderation.dart';
import 'twitch_helix_service.dart';

/// Live Twitch EventSub WebSocket client for real-time polls, predictions,
/// and AutoMod held-message notifications without aggressive REST polling.
class TwitchEventSubClient {
  TwitchEventSubClient({
    required this.onPollUpdate,
    required this.onPredictionUpdate,
    this.onAutoModHold,
    this.onAutoModResolved,
    this._currentAccountProvider,
    this._onUnauthorized,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final void Function(String broadcasterId, ChannelPoll? poll) onPollUpdate;
  final void Function(String broadcasterId, ChannelPrediction? prediction)
  onPredictionUpdate;
  final void Function(String broadcasterId, AutoModHeldMessage held)?
  onAutoModHold;
  final void Function(String broadcasterId, String messageId)?
  onAutoModResolved;
  final AuthAccount? Function()? _currentAccountProvider;
  final Future<AuthAccount?> Function(String? failedAccessToken)?
  _onUnauthorized;
  final http.Client _http;

  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  int _backoff = 1;
  bool _disposed = false;

  String? _sessionId;
  AuthAccount? _account;
  final Set<String> _watchedBroadcasterIds = <String>{};
  final Set<String> _subscribedKeys = <String>{};

  AuthAccount? get _activeAccount => _currentAccountProvider?.call() ?? _account;

  Future<void> configureAccount(AuthAccount? account) async {
    _account = account;
    _subscribedKeys.clear();
    final active = _activeAccount;
    if (active == null || active.clientId.isEmpty) {
      await _closeSocket();
      return;
    }
    if (_ws == null) {
      await connect();
    } else if (_sessionId != null) {
      for (final id in _watchedBroadcasterIds) {
        // ignore: unawaited_futures
        _subscribeForBroadcaster(id);
      }
    }
  }

  void watchBroadcaster(String broadcasterId) {
    if (broadcasterId.isEmpty) return;
    _watchedBroadcasterIds.add(broadcasterId);
    final active = _activeAccount;
    if (active != null && _sessionId != null) {
      // ignore: unawaited_futures
      _subscribeForBroadcaster(broadcasterId);
    } else if (active != null && _ws == null) {
      // ignore: unawaited_futures
      connect();
    }
  }

  Future<void> connect([String url = 'wss://eventsub.wss.twitch.tv/ws']) async {
    final active = _activeAccount;
    if (_disposed || active == null || active.clientId.isEmpty) return;
    await _closeSocket();
    try {
      final ws = await WebSocket.connect(url).timeout(
        const Duration(seconds: 12),
      );
      if (_disposed) {
        await ws.close();
        return;
      }
      _ws = ws;
      _backoff = 1;
      _sub = ws.listen(
        _onMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onMessage(dynamic raw) {
    if (raw is! String || _disposed) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final meta = decoded['metadata'] as Map<String, dynamic>?;
      final payload = decoded['payload'] as Map<String, dynamic>?;
      final msgType = meta?['message_type']?.toString();
      if (msgType == null || payload == null) return;

      switch (msgType) {
        case 'session_welcome':
          final session = payload['session'] as Map<String, dynamic>?;
          _sessionId = session?['id']?.toString();
          _subscribedKeys.clear();
          if (_sessionId != null) {
            for (final id in _watchedBroadcasterIds) {
              // ignore: unawaited_futures
              _subscribeForBroadcaster(id);
            }
          }
        case 'session_reconnect':
          final reconnectUrl =
              (payload['session'] as Map<String, dynamic>?)?['reconnect_url']
                  ?.toString();
          if (reconnectUrl != null && reconnectUrl.isNotEmpty) {
            // ignore: unawaited_futures
            connect(reconnectUrl);
          }
        case 'notification':
          final sub = payload['subscription'] as Map<String, dynamic>?;
          final subType = sub?['type']?.toString() ?? '';
          final event = payload['event'] as Map<String, dynamic>?;
          if (event != null) _handleNotification(subType, event);
      }
    } catch (_) {}
  }

  void _handleNotification(String type, Map<String, dynamic> event) {
    final broadcasterId = event['broadcaster_user_id']?.toString() ?? '';
    if (broadcasterId.isEmpty) return;

    if (type.startsWith('channel.poll.')) {
      final status = type == 'channel.poll.end'
          ? (event['status']?.toString().toUpperCase() ?? 'COMPLETED')
          : 'ACTIVE';
      final rawChoices = event['choices'] as List<dynamic>? ?? const <dynamic>[];
      final choices = rawChoices
          .whereType<Map<String, dynamic>>()
          .map(
            (c) => ChannelPollChoice(
              id: c['id']?.toString() ?? '',
              title: c['title']?.toString() ?? '',
              votes: (c['votes'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList(growable: false);
      final poll = ChannelPoll(
        id: event['id']?.toString() ?? '',
        title: event['title']?.toString() ?? '',
        status: status,
        choices: choices,
        endsAt: DateTime.tryParse(event['ends_at']?.toString() ?? ''),
      );
      onPollUpdate(broadcasterId, status == 'ACTIVE' ? poll : null);
    } else if (type.startsWith('channel.prediction.')) {
      final status = switch (type) {
        'channel.prediction.lock' => 'LOCKED',
        'channel.prediction.end' =>
          event['status']?.toString().toUpperCase() ?? 'RESOLVED',
        _ => 'ACTIVE',
      };
      final rawOutcomes =
          event['outcomes'] as List<dynamic>? ?? const <dynamic>[];
      final outcomes = rawOutcomes
          .whereType<Map<String, dynamic>>()
          .map(
            (o) => PredictionOutcome(
              id: o['id']?.toString() ?? '',
              title: o['title']?.toString() ?? '',
              users: (o['users'] as num?)?.toInt() ?? 0,
              channelPoints: (o['channel_points'] as num?)?.toInt() ?? 0,
              color: (o['color']?.toString() ?? 'BLUE').toUpperCase(),
            ),
          )
          .toList(growable: false);
      final pred = ChannelPrediction(
        id: event['id']?.toString() ?? '',
        title: event['title']?.toString() ?? '',
        status: status,
        outcomes: outcomes,
        winningOutcomeId: event['winning_outcome_id']?.toString(),
        locksAt: DateTime.tryParse(event['locks_at']?.toString() ?? ''),
      );
      onPredictionUpdate(
        broadcasterId,
        (status == 'ACTIVE' || status == 'LOCKED') ? pred : null,
      );
    } else if (type == 'automod.message.hold') {
      final held = parseAutoModHoldEvent(event);
      if (held != null) {
        onAutoModHold?.call(broadcasterId, held);
      }
    } else if (type == 'automod.message.update') {
      final msgId = event['message_id']?.toString() ?? '';
      if (msgId.isNotEmpty) {
        onAutoModResolved?.call(broadcasterId, msgId);
      }
    }
  }

  /// Pure parser for EventSub `automod.message.hold` event payload.
  static AutoModHeldMessage? parseAutoModHoldEvent(Map<String, dynamic> event) {
    final msgId = event['message_id']?.toString() ?? '';
    final broadcasterId = event['broadcaster_user_id']?.toString() ?? '';
    if (msgId.isEmpty || broadcasterId.isEmpty) return null;
    final msgObj = event['message'] as Map<String, dynamic>?;
    final text = msgObj?['text']?.toString() ?? '';
    final login = event['user_login']?.toString().toLowerCase() ?? '';
    final display = event['user_name']?.toString();
    final reason = event['reason']?.toString() ?? 'automod';
    final automod = event['automod'] as Map<String, dynamic>?;
    return AutoModHeldMessage(
      messageId: msgId,
      broadcasterId: broadcasterId,
      userId: event['user_id']?.toString() ?? '',
      username: login,
      displayName: (display != null && display.isNotEmpty) ? display : login,
      text: text,
      reason: reason,
      category: automod?['category']?.toString(),
      level: (automod?['level'] as num?)?.toInt(),
      heldAt:
          DateTime.tryParse(event['held_at']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }

  Future<void> _subscribeForBroadcaster(String broadcasterId) async {
    final account = _activeAccount;
    final sessionId = _sessionId;
    if (account == null || sessionId == null || account.clientId.isEmpty) {
      return;
    }

    final specs = <({String type, String version, Map<String, String> cond})>[
      if (account.userId == broadcasterId &&
          (account.scopes.isEmpty ||
              account.hasScope('channel:read:polls'))) ...[
        (
          type: 'channel.poll.begin',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
        (
          type: 'channel.poll.progress',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
        (
          type: 'channel.poll.end',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
      ],
      if (account.userId == broadcasterId &&
          (account.scopes.isEmpty ||
              account.hasScope('channel:read:predictions'))) ...[
        (
          type: 'channel.prediction.begin',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
        (
          type: 'channel.prediction.progress',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
        (
          type: 'channel.prediction.lock',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
        (
          type: 'channel.prediction.end',
          version: '1',
          cond: <String, String>{'broadcaster_user_id': broadcasterId},
        ),
      ],
      if (account.userId.isNotEmpty &&
          (account.scopes.isEmpty ||
              account.hasScope('moderator:manage:automod'))) ...[
        (
          type: 'automod.message.hold',
          version: '2',
          cond: <String, String>{
            'broadcaster_user_id': broadcasterId,
            'moderator_user_id': account.userId,
          },
        ),
        (
          type: 'automod.message.update',
          version: '2',
          cond: <String, String>{
            'broadcaster_user_id': broadcasterId,
            'moderator_user_id': account.userId,
          },
        ),
      ],
    ];

    for (final spec in specs) {
      final key = '$broadcasterId:${spec.type}';
      if (!_subscribedKeys.add(key)) continue;
      final current = _activeAccount;
      if (current == null || current.clientId.isEmpty) return;
      final payload = jsonEncode(<String, Object?>{
        'type': spec.type,
        'version': spec.version,
        'condition': spec.cond,
        'transport': <String, String>{
          'method': 'websocket',
          'session_id': sessionId,
        },
      });
      try {
        final resp = await _http
            .post(
              Uri.parse('https://api.twitch.tv/helix/eventsub/subscriptions'),
              headers: <String, String>{
                'Authorization': 'Bearer ${current.accessToken}',
                'Client-Id': current.clientId,
                'Content-Type': 'application/json',
              },
              body: payload,
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 401 && _onUnauthorized != null) {
          final lower = resp.body.toLowerCase();
          final isPerm =
              lower.contains('must match') ||
              lower.contains('missing scope') ||
              lower.contains('not a moderator') ||
              lower.contains('subscription missing proper authorization');
          if (!isPerm) {
            final refreshed = await _onUnauthorized(current.accessToken);
            if (refreshed != null && refreshed.accessToken.isNotEmpty) {
              _account = refreshed;
              await _http
                  .post(
                    Uri.parse(
                      'https://api.twitch.tv/helix/eventsub/subscriptions',
                    ),
                    headers: <String, String>{
                      'Authorization': 'Bearer ${refreshed.accessToken}',
                      'Client-Id': refreshed.clientId.isNotEmpty
                          ? refreshed.clientId
                          : current.clientId,
                      'Content-Type': 'application/json',
                    },
                    body: payload,
                  )
                  .timeout(const Duration(seconds: 8));
            }
          }
        }
      } catch (_) {}
    }
  }

  void _scheduleReconnect() {
    // ignore: unawaited_futures
    _closeSocket();
    if (_disposed || _activeAccount == null) return;
    final delay = Duration(seconds: _backoff);
    _backoff = math.min(_backoff * 2, 30);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  Future<void> _closeSocket() async {
    _sessionId = null;
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
    final ws = _ws;
    _ws = null;
    await ws?.close();
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _closeSocket();
    _http.close();
  }
}
