import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';
import 'twitch_helix_service.dart';

/// Live Twitch EventSub WebSocket client for real-time polls, predictions,
/// and moderation notifications without aggressive REST polling.
class TwitchEventSubClient {
  TwitchEventSubClient({
    required this.onPollUpdate,
    required this.onPredictionUpdate,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final void Function(String broadcasterId, ChannelPoll? poll) onPollUpdate;
  final void Function(String broadcasterId, ChannelPrediction? prediction)
  onPredictionUpdate;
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

  Future<void> configureAccount(AuthAccount? account) async {
    _account = account;
    _subscribedKeys.clear();
    if (account == null || account.clientId.isEmpty) {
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
    if (_account != null && _sessionId != null) {
      // ignore: unawaited_futures
      _subscribeForBroadcaster(broadcasterId);
    } else if (_account != null && _ws == null) {
      // ignore: unawaited_futures
      connect();
    }
  }

  Future<void> connect([String url = 'wss://eventsub.wss.twitch.tv/ws']) async {
    if (_disposed || _account == null || _account!.clientId.isEmpty) return;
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
    }
  }

  Future<void> _subscribeForBroadcaster(String broadcasterId) async {
    final account = _account;
    final sessionId = _sessionId;
    if (account == null || sessionId == null || account.clientId.isEmpty) {
      return;
    }

    const types = <String>[
      'channel.poll.begin',
      'channel.poll.progress',
      'channel.poll.end',
      'channel.prediction.begin',
      'channel.prediction.progress',
      'channel.prediction.lock',
      'channel.prediction.end',
    ];

    for (final type in types) {
      final key = '$broadcasterId:$type';
      if (!_subscribedKeys.add(key)) continue;
      try {
        await _http
            .post(
              Uri.parse('https://api.twitch.tv/helix/eventsub/subscriptions'),
              headers: <String, String>{
                'Authorization': 'Bearer ${account.accessToken}',
                'Client-Id': account.clientId,
                'Content-Type': 'application/json',
              },
              body: jsonEncode(<String, Object?>{
                'type': type,
                'version': '1',
                'condition': <String, String>{
                  'broadcaster_user_id': broadcasterId,
                },
                'transport': <String, String>{
                  'method': 'websocket',
                  'session_id': sessionId,
                },
              }),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  void _scheduleReconnect() {
    // ignore: unawaited_futures
    _closeSocket();
    if (_disposed || _account == null) return;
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
