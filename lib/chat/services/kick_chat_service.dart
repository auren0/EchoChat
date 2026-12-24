import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../models/chat_message.dart';
import '../models/emote.dart';
import 'emote_registry.dart';
import 'message_tokenizer.dart';
import 'twitch_helix_service.dart';

/// Kick live chat service using Kick's Pusher WebSocket protocol.
///
/// - Resolves channel slug -> `chatroom.id` (also accepts numeric chatroom IDs
///   directly if Kick API is rate-limited).
/// - Connects to Pusher WS, subscribes to `chatrooms.<id>.v2`, handles
///   `pusher:ping` / `pusher:pong`, and reconnects with exponential backoff.
/// - Parses `App\Events\ChatMessageEvent` (including `[emote:id:name]` + 7TV/BTTV/FFZ
///   global emotes), `MessageDeletedEvent`, and `UserBannedEvent`.
class KickChatService {
  KickChatService({
    required this.emoteRegistry,
    required this.onMessage,
    required this.onSystemNotice,
    required this.onDeleteMessage,
    required this.onUserBanned,
    this.onChannelInfo,
    this.onPinnedMessage,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  static const String _pusherUrl =
      'wss://ws-us2.pusher.com/app/32cbd69e4b950bf97679'
      '?protocol=7&client=js&version=8.4.0-rc2&flash=false';

  final EmoteRegistry emoteRegistry;
  final void Function(ChatMessage message) onMessage;
  final void Function(String channel, String text) onSystemNotice;
  final void Function(String channel, String messageId) onDeleteMessage;
  final void Function(String channel, String username) onUserBanned;
  final void Function(String channel, ChannelStreamInfo info)? onChannelInfo;
  final void Function(String channel, PinnedMessage? pinned)? onPinnedMessage;
  final http.Client _http;

  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _backoff = 1;
  bool _disposed = false;

  // channelSlug -> chatroomId
  final Map<String, int> _channelToRoomId = <String, int>{};
  final Map<int, String> _roomIdToChannel = <int, String>{};

  Future<void> joinChannel(String rawSlug) async {
    final slug = rawSlug.trim().toLowerCase();
    if (slug.isEmpty || _disposed) return;

    await emoteRegistry.ensureGlobalsLoaded();

    int? chatroomId = _channelToRoomId[slug];
    if (chatroomId == null) {
      // Allow direct numeric chatroom ID as an instant fallback.
      chatroomId = int.tryParse(slug);
      chatroomId ??= await _resolveChatroomId(slug);
    }

    if (chatroomId == null) {
      onSystemNotice(
        slug,
        'Could not resolve Kick chatroom for "$slug". '
        'Kick may be rate-limiting; you can also join by numeric chatroom ID.',
      );
      return;
    }

    _channelToRoomId[slug] = chatroomId;
    _roomIdToChannel[chatroomId] = slug;

    if (_ws == null) {
      await _connect();
    } else {
      _subscribeRoom(chatroomId);
    }
    onSystemNotice(slug, 'Connected to Kick chatroom #$chatroomId ($slug).');
  }

  void leaveChannel(String rawSlug) {
    final slug = rawSlug.trim().toLowerCase();
    final roomId = _channelToRoomId.remove(slug);
    if (roomId != null) {
      _roomIdToChannel.remove(roomId);
      _sendJson(<String, Object?>{
        'event': 'pusher:unsubscribe',
        'data': <String, Object?>{'channel': 'chatrooms.$roomId.v2'},
      });
    }
  }

  Future<int?> _resolveChatroomId(String slug) async {
    for (final endpoint in <String>[
      'https://kick.com/api/v2/channels/$slug',
      'https://kick.com/api/v1/channels/$slug',
    ]) {
      try {
        final resp = await _http
            .get(
              Uri.parse(endpoint),
              headers: const <String, String>{
                'Accept': 'application/json',
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) EchoChat/0.1',
              },
            )
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode != 200) continue;
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final chatroom = data['chatroom'] as Map<String, dynamic>?;
        final id = (chatroom?['id'] as num?)?.toInt();

        // Emit Kick channel header info (avatar, live status, title, viewers).
        if (onChannelInfo != null) {
          final user = data['user'] as Map<String, dynamic>?;
          final livestream = data['livestream'] as Map<String, dynamic>?;
          final categories = livestream?['categories'] as List<dynamic>?;
          final firstCat = categories != null && categories.isNotEmpty
              ? categories.first as Map<String, dynamic>?
              : null;
          onChannelInfo!(
            slug,
            ChannelStreamInfo(
              login: slug,
              displayName: user?['username']?.toString() ?? slug,
              avatarUrl: user?['profile_pic']?.toString(),
              isLive: livestream != null && livestream['is_live'] == true,
              viewerCount: (livestream?['viewer_count'] as num?)?.toInt() ?? 0,
              startedAt: DateTime.tryParse(
                livestream?['start_time']?.toString() ?? '',
              ),
              title: livestream?['session_title']?.toString() ?? '',
              categoryName: firstCat?['name']?.toString() ?? '',
              fetchedAt: DateTime.now(),
            ),
          );
        }

        // Register channel-specific Kick emotes if present.
        final rawEmotes = data['emotes'] as List<dynamic>?;
        if (rawEmotes != null && rawEmotes.isNotEmpty) {
          final parsed = <ChatEmote>[];
          for (final item in rawEmotes) {
            if (item is! Map<String, dynamic>) continue;
            final eId = item['id']?.toString();
            final name = item['name']?.toString();
            if (eId != null && name != null) {
              parsed.add(
                ChatEmote(
                  id: eId,
                  code: name,
                  url: 'https://files.kick.com/emotes/$eId/fullsize',
                  provider: EmoteProvider.kick,
                  animated: true,
                  author: slug,
                ),
              );
            }
          }
          if (parsed.isNotEmpty) {
            emoteRegistry.registerKickChannelEmotes(slug, parsed);
          }
        }

        // Emit initial pinned message if included in channel API response.
        if (onPinnedMessage != null) {
          final rawPinned =
              (chatroom?['pinned_message'] ?? data['pinned_message']);
          if (rawPinned is Map<String, dynamic>) {
            final parsedPin = _parseKickPinnedPayload(
              rawPinned,
              slug,
              emoteRegistry,
            );
            if (parsedPin != null) {
              onPinnedMessage!(slug, parsedPin);
            }
          }
        }

        if (id != null) return id;
      } catch (_) {}
    }
    return null;
  }

  Future<void> _connect() async {
    if (_disposed || _ws != null) return;
    try {
      final ws = await WebSocket.connect(_pusherUrl).timeout(
        const Duration(seconds: 12),
      );
      if (_disposed) {
        await ws.close();
        return;
      }
      _ws = ws;
      _backoff = 1;
      _sub = ws.listen(
        _onData,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      for (final roomId in _roomIdToChannel.keys) {
        _subscribeRoom(roomId);
      }

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        _sendJson(const <String, Object?>{
          'event': 'pusher:ping',
          'data': <String, Object?>{},
        });
      });
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _subscribeRoom(int roomId) {
    _sendJson(<String, Object?>{
      'event': 'pusher:subscribe',
      'data': <String, Object?>{
        'auth': '',
        'channel': 'chatrooms.$roomId.v2',
      },
    });
  }

  void _sendJson(Map<String, Object?> payload) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(payload));
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String || _disposed) return;
    final parsed = parsePusherFrame(
      raw: raw,
      roomIdToChannel: _roomIdToChannel,
      emoteRegistry: emoteRegistry,
    );
    if (parsed == null) return;

    switch (parsed) {
      case _KickPing():
        _sendJson(const <String, Object?>{
          'event': 'pusher:pong',
          'data': <String, Object?>{},
        });
      case _KickChatMsg(:final message):
        onMessage(message);
      case _KickDeleted(:final channel, :final messageId):
        onDeleteMessage(channel, messageId);
      case _KickBanned(:final channel, :final username):
        onUserBanned(channel, username);
      case _KickPinned(:final channel, :final pinned):
        onPinnedMessage?.call(channel, pinned);
    }
  }

  /// Pure parser exposed for unit tests.
  static KickParsedEvent? parsePusherFrame({
    required String raw,
    required Map<int, String> roomIdToChannel,
    required EmoteRegistry emoteRegistry,
  }) {
    try {
      final frame = jsonDecode(raw) as Map<String, dynamic>;
      final event = frame['event']?.toString() ?? '';
      if (event == 'pusher:ping') return const _KickPing();

      final channelName = frame['channel']?.toString() ?? '';
      final roomId = _extractRoomId(channelName);
      if (roomId == null) return null;
      final channelSlug = roomIdToChannel[roomId];
      if (channelSlug == null) return null;

      final rawData = frame['data'];
      final Map<String, dynamic> data;
      if (rawData is String) {
        data = jsonDecode(rawData) as Map<String, dynamic>;
      } else if (rawData is Map<String, dynamic>) {
        data = rawData;
      } else {
        return null;
      }

      if (event == r'App\Events\ChatMessageEvent') {
        final id =
            data['id']?.toString() ??
            'kick_${DateTime.now().microsecondsSinceEpoch}';
        final content = data['content']?.toString() ?? '';
        final sender = data['sender'] as Map<String, dynamic>? ?? <String, dynamic>{};
        final senderId = sender['id']?.toString() ?? '';
        final username = (sender['slug'] ?? sender['username'] ?? 'kick_user')
            .toString()
            .toLowerCase();
        final displayName =
            sender['username']?.toString() ?? username;
        final identity = sender['identity'] as Map<String, dynamic>?;
        final colorHex = identity?['color']?.toString();
        final createdAt = DateTime.tryParse(
          data['created_at']?.toString() ?? '',
        );

        final tokenized = MessageTokenizer.tokenize(
          text: content,
          resolveEmote: (w) => emoteRegistry.resolveEmote(channelSlug, w),
          parseKickEmotes: true,
        );

        ReplyContext? reply;
        final metadata = data['metadata'] as Map<String, dynamic>?;
        final origMsg = metadata?['original_message'] as Map<String, dynamic>?;
        final origSender =
            metadata?['original_sender'] as Map<String, dynamic>?;
        if (origMsg != null) {
          reply = ReplyContext(
            parentMsgId: origMsg['id']?.toString() ?? '',
            parentUserLogin:
                origSender?['username']?.toString().toLowerCase() ?? '',
            parentDisplayName: origSender?['username']?.toString() ?? '',
            parentMsgBody: origMsg['content']?.toString() ?? '',
          );
        }

        return _KickChatMsg(
          ChatMessage(
            id: id,
            platform: ChatPlatform.kick,
            channel: channelSlug,
            userId: senderId,
            username: username,
            displayName: displayName,
            rawText: content,
            segments: tokenized.segments,
            timestamp: createdAt?.toLocal() ?? DateTime.now(),
            userColor: _parseHex(colorHex),
            reply: reply,
          ),
        );
      }

      if (event == r'App\Events\MessageDeletedEvent') {
        final msg = data['message'] as Map<String, dynamic>?;
        final msgId = msg?['id']?.toString();
        if (msgId != null && msgId.isNotEmpty) {
          return _KickDeleted(channelSlug, msgId);
        }
      }

      if (event == r'App\Events\UserBannedEvent') {
        final user = data['user'] as Map<String, dynamic>?;
        final username = user?['username']?.toString();
        if (username != null && username.isNotEmpty) {
          return _KickBanned(channelSlug, username);
        }
      }

      if (event == r'App\Events\PinnedMessageCreatedEvent') {
        final pinned = _parseKickPinnedPayload(data, channelSlug, emoteRegistry);
        if (pinned != null) {
          return _KickPinned(channelSlug, pinned);
        }
      }

      if (event == r'App\Events\PinnedMessageDeletedEvent') {
        return _KickPinned(channelSlug, null);
      }
    } catch (_) {}
    return null;
  }

  static PinnedMessage? _parseKickPinnedPayload(
    Map<String, dynamic> data,
    String channelSlug,
    EmoteRegistry emoteRegistry,
  ) {
    final msg = data['message'] is Map<String, dynamic>
        ? data['message'] as Map<String, dynamic>
        : data;
    final content = msg['content']?.toString() ?? '';
    if (content.isEmpty) return null;
    final id =
        msg['id']?.toString() ??
        'kick_pin_${DateTime.now().microsecondsSinceEpoch}';
    final sender =
        msg['sender'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final login = (sender['slug'] ?? sender['username'] ?? 'kick_user')
        .toString()
        .toLowerCase();
    final displayName = sender['username']?.toString() ?? login;
    final identity = sender['identity'] as Map<String, dynamic>?;
    final colorHex = identity?['color']?.toString();
    final pinnedBy =
        (data['pinned_by'] as Map<String, dynamic>?)?['username']?.toString();
    final createdAt = DateTime.tryParse(msg['created_at']?.toString() ?? '');
    final tokenized = MessageTokenizer.tokenize(
      text: content,
      resolveEmote: (w) => emoteRegistry.resolveEmote(channelSlug, w),
      parseKickEmotes: true,
    );
    return PinnedMessage(
      id: id,
      senderLogin: login,
      senderDisplayName: displayName,
      rawText: content,
      segments: tokenized.segments,
      senderColor: _parseHex(colorHex),
      pinnedBy: pinnedBy,
      pinnedAt: createdAt?.toLocal(),
    );
  }

  static int? _extractRoomId(String pusherChannel) {
    // Format: chatrooms.<id>.v2
    if (!pusherChannel.startsWith('chatrooms.')) return null;
    final parts = pusherChannel.split('.');
    if (parts.length < 2) return null;
    return int.tryParse(parts[1]);
  }

  static Color? _parseHex(String? hex) {
    if (hex == null || hex.length != 7 || !hex.startsWith('#')) return null;
    final v = int.tryParse(hex.substring(1), radix: 16);
    if (v == null) return null;
    return Color(0xFF000000 | v);
  }

  void _scheduleReconnect() {
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      // ignore: unawaited_futures
      sub.cancel();
    }
    final ws = _ws;
    _ws = null;
    if (ws != null) {
      // ignore: unawaited_futures
      ws.close();
    }
    if (_disposed || _roomIdToChannel.isEmpty) return;
    final delay = Duration(seconds: _backoff);
    _backoff = math.min(_backoff * 2, 30);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, _connect);
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    await _sub?.cancel();
    await _ws?.close();
    _http.close();
  }
}

sealed class KickParsedEvent {
  const KickParsedEvent();
}

final class _KickPing extends KickParsedEvent {
  const _KickPing();
}

final class _KickChatMsg extends KickParsedEvent {
  const _KickChatMsg(this.message);
  final ChatMessage message;
}

final class _KickDeleted extends KickParsedEvent {
  const _KickDeleted(this.channel, this.messageId);
  final String channel;
  final String messageId;
}

final class _KickBanned extends KickParsedEvent {
  const _KickBanned(this.channel, this.username);
  final String channel;
  final String username;
}

final class _KickPinned extends KickParsedEvent {
  const _KickPinned(this.channel, this.pinned);
  final String channel;
  final PinnedMessage? pinned;
}
