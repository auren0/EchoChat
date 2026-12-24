import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../models/badge.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';

/// Live emote-set change event from 7TV EventAPI v3 WebSocket.
@immutable
class EmoteSetChangeEvent {
  const EmoteSetChangeEvent({
    required this.channel,
    required this.summary,
  });

  final String channel;
  final String summary;
}

/// Unified async registry for Twitch, 7TV (REST + EventAPI v3 WebSocket),
/// BTTV, FFZ, and Kick emotes, badges, personal sets, and 7TV paints.
class EmoteRegistry extends ChangeNotifier {
  EmoteRegistry({http.Client? httpClient, this.enableNetwork = true})
    : _http = httpClient ?? http.Client();

  final http.Client _http;
  final bool enableNetwork;

  // Global emotes keyed by code.
  final Map<String, ChatEmote> _globalEmotes = <String, ChatEmote>{};

  // Channel emotes: channelLower -> (code -> ChatEmote).
  final Map<String, Map<String, ChatEmote>> _channelEmotes =
      <String, Map<String, ChatEmote>>{};

  // Personal emotes: twitchUserId -> (code -> ChatEmote).
  final Map<String, Map<String, ChatEmote>> _personalEmotes =
      <String, Map<String, ChatEmote>>{};

  // Own personal emotes for emote picker & self messages.
  final Map<String, ChatEmote> _selfPersonalEmotes = <String, ChatEmote>{};

  // Badges: global (`id/ver` -> ChatBadge) and channel (`channel` -> (`id/ver` -> ChatBadge)).
  final Map<String, ChatBadge> _globalBadges = <String, ChatBadge>{};
  final Map<String, Map<String, ChatBadge>> _channelBadges =
      <String, Map<String, ChatBadge>>{};

  // 7TV cosmetics from EventAPI v3.
  final Map<String, SevenTvPaint> _paintsById = <String, SevenTvPaint>{};
  final Map<String, ChatBadge> _sevenTvBadgesById = <String, ChatBadge>{};
  final Map<String, String> _userPaintId = <String, String>{};
  final Map<String, String> _userSevenTvBadgeId = <String, String>{};

  // Channel metadata / 7TV set mappings.
  final Map<String, String> _channelToRoomId = <String, String>{};
  final Map<String, String> _sevenTvSetToChannel = <String, String>{};
  final Set<String> _loadedChannels = <String>{};
  final Map<String, Future<void>> _inflightChannelLoads =
      <String, Future<void>>{};
  Future<void>? _globalsFuture;

  /// Picks 1x on standard displays (<= 1.25 DPR) and 2x on HiDPI displays.
  static bool get preferHighDpi =>
      (ui.PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ??
          1.0) >
      1.25;

  static String get twitchScaleSuffix => preferHighDpi ? '2.0' : '1.0';
  static String get bttvScaleSuffix => preferHighDpi ? '2x' : '1x';

  // 7TV EventAPI v3 WebSocket state.
  WebSocket? _sevenTvWs;
  StreamSubscription<dynamic>? _sevenTvSub;
  Timer? _sevenTvReconnect;
  int _sevenTvBackoff = 1;
  bool _disposed = false;
  bool _globalsLoaded = false;

  final StreamController<EmoteSetChangeEvent> _changeEvents =
      StreamController<EmoteSetChangeEvent>.broadcast();

  Stream<EmoteSetChangeEvent> get changeEvents => _changeEvents.stream;

  // Known BTTV zero-width overlay emotes.
  static const Set<String> _bttvZeroWidthCodes = <String>{
    'SoSnowy',
    'IceCold',
    'SantaHat',
    'TopHat',
    'ReinDeer',
    'CandyCane',
    'cvMask',
    'cvHazmat',
  };

  /// Resolves an emote code in precedence order:
  /// sender personal -> channel -> global.
  ChatEmote? resolveEmote(
    String channel,
    String code, {
    String? senderUserId,
  }) {
    if (senderUserId != null) {
      final personal = _personalEmotes[senderUserId]?[code];
      if (personal != null) return personal;
    }
    final ch = _channelEmotes[channel.toLowerCase()]?[code];
    if (ch != null) return ch;
    return _globalEmotes[code];
  }

  /// Resolves a Twitch badge (`broadcaster/1`, `subscriber/12`, etc.).
  ChatBadge? resolveTwitchBadge(String channel, String badgeKey) {
    final ch = _channelBadges[channel.toLowerCase()]?[badgeKey];
    if (ch != null) return ch;
    return _globalBadges[badgeKey];
  }

  /// Resolves a 7TV cosmetic badge for [twitchUserId] if entitled.
  ChatBadge? resolveSevenTvBadge(String twitchUserId) {
    final badgeId = _userSevenTvBadgeId[twitchUserId];
    if (badgeId == null) return null;
    return _sevenTvBadgesById[badgeId];
  }

  /// Resolves a 7TV username paint for [twitchUserId] if entitled.
  SevenTvPaint? resolvePaint(String twitchUserId) {
    final paintId = _userPaintId[twitchUserId];
    if (paintId == null) return null;
    return _paintsById[paintId];
  }

  /// Returns all emotes available for autocomplete/picker in [channel].
  List<ChatEmote> allEmotesForChannel(String channel) {
    final lower = channel.toLowerCase();
    final map = <String, ChatEmote>{};
    map.addAll(_globalEmotes);
    final ch = _channelEmotes[lower];
    if (ch != null) map.addAll(ch);
    map.addAll(_selfPersonalEmotes);
    return map.values.toList(growable: false);
  }

  /// Returns channel-specific emotes only.
  List<ChatEmote> channelEmotes(String channel) {
    final ch = _channelEmotes[channel.toLowerCase()];
    if (ch == null) return const <ChatEmote>[];
    return ch.values.toList(growable: false);
  }

  /// Returns global emotes only.
  List<ChatEmote> get globalEmotes =>
      _globalEmotes.values.toList(growable: false);

  /// Returns logged-in user's personal emotes.
  List<ChatEmote> get selfPersonalEmotes =>
      _selfPersonalEmotes.values.toList(growable: false);

  String? roomIdForChannel(String channel) =>
      _channelToRoomId[channel.toLowerCase()];

  /// Loads global 7TV, BTTV, FFZ emotes and global Twitch badges once (deduped).
  Future<void> ensureGlobalsLoaded() {
    if (!enableNetwork) return Future<void>.value();
    if (_globalsLoaded) return Future<void>.value();
    return _globalsFuture ??= _runLoadGlobals();
  }

  Future<void> _runLoadGlobals() async {
    await Future.wait<void>(<Future<void>>[
      _loadSevenTvGlobal(),
      _loadBttvGlobal(),
      _loadFfzGlobal(),
      _loadTwitchGlobalBadges(),
    ]);
    _seedFallbackTwitchGlobals();
    _globalsLoaded = true;
    if (!_disposed) notifyListeners();
    // Connect 7TV EventAPI v3 WebSocket for live updates & cosmetics.
    // ignore: unawaited_futures
    _connectSevenTvEventApi();
  }

  /// Loads personal 7TV emotes & Twitch user emotes for the authenticated user.
  Future<void> loadPersonalForUser({
    required String twitchUserId,
    String? accessToken,
    String? clientId,
  }) async {
    if (twitchUserId.isEmpty) return;
    await Future.wait<void>(<Future<void>>[
      _loadSevenTvUserPersonal(twitchUserId),
      if (accessToken != null &&
          accessToken.isNotEmpty &&
          clientId != null &&
          clientId.isNotEmpty)
        _loadTwitchUserEmotes(
          userId: twitchUserId,
          accessToken: accessToken,
          clientId: clientId,
        ),
    ]);
    if (!_disposed) notifyListeners();
  }

  /// Loads global + channel badges & 7TV/BTTV/FFZ sets in parallel (deduped).
  Future<void> loadTwitchChannel(String channel, {String? roomId}) {
    if (!enableNetwork) return Future<void>.value();
    final lower = channel.trim().toLowerCase();
    if (lower.isEmpty) return Future<void>.value();

    final inflightKey = '$lower:${roomId ?? ''}';
    final existing = _inflightChannelLoads[inflightKey];
    if (existing != null) return existing;

    final future = _runLoadTwitchChannel(lower, roomId: roomId);
    _inflightChannelLoads[inflightKey] = future;
    future.whenComplete(() => _inflightChannelLoads.remove(inflightKey));
    return future;
  }

  Future<void> _runLoadTwitchChannel(String lower, {String? roomId}) async {
    // Run globals + room-ID resolution + channel badges in parallel!
    final globalsFuture = ensureGlobalsLoaded();
    var resolvedRoomId = roomId ?? _channelToRoomId[lower];
    final badgesFuture = _loadTwitchChannelBadges(lower);

    if (resolvedRoomId == null || resolvedRoomId.isEmpty) {
      resolvedRoomId = await _resolveTwitchRoomId(lower);
    }
    if (resolvedRoomId != null && resolvedRoomId.isNotEmpty) {
      _channelToRoomId[lower] = resolvedRoomId;
    }

    final loadKey = '$lower:${resolvedRoomId ?? ''}';
    if (_loadedChannels.contains(loadKey)) {
      await Future.wait<void>(<Future<void>>[globalsFuture, badgesFuture]);
      return;
    }
    _loadedChannels.add(loadKey);

    _channelEmotes.putIfAbsent(lower, () => <String, ChatEmote>{});
    _channelBadges.putIfAbsent(lower, () => <String, ChatBadge>{});

    await Future.wait<void>(<Future<void>>[
      globalsFuture,
      badgesFuture,
      if (resolvedRoomId != null && resolvedRoomId.isNotEmpty) ...<Future<void>>[
        _loadSevenTvChannel(lower, resolvedRoomId),
        _loadBttvChannel(lower, resolvedRoomId),
        _loadFfzChannel(lower, resolvedRoomId),
      ],
    ]);

    if (resolvedRoomId != null && resolvedRoomId.isNotEmpty) {
      _subscribeSevenTvChannel(lower, resolvedRoomId);
    }
    if (!_disposed) notifyListeners();
  }

  /// Registers Kick channel emotes directly from Kick API payload.
  void registerKickChannelEmotes(String channel, List<ChatEmote> emotes) {
    final lower = channel.toLowerCase();
    final map = _channelEmotes.putIfAbsent(lower, () => <String, ChatEmote>{});
    for (final e in emotes) {
      map[e.code] = e;
    }
    if (!_disposed) notifyListeners();
  }

  Future<String?> _resolveTwitchRoomId(String channelLogin) async {
    try {
      final resp = await _http
          .get(
            Uri.parse('https://api.ivr.fi/v2/twitch/user?login=$channelLogin'),
            headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final list = jsonDecode(resp.body);
      if (list is List && list.isNotEmpty && list.first is Map) {
        final id = (list.first as Map<String, dynamic>)['id']?.toString();
        return id;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // Twitch Badges & Emotes
  // ---------------------------------------------------------------------------

  Future<void> _loadTwitchGlobalBadges() async {
    try {
      final resp = await _http
          .get(
            Uri.parse('https://api.ivr.fi/v2/twitch/badges/global'),
            headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      _parseIvrBadgeSets(jsonDecode(resp.body), _globalBadges);
    } catch (_) {}
  }

  Future<void> _loadTwitchChannelBadges(String channel) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://api.ivr.fi/v2/twitch/badges/channel?login=$channel',
            ),
            headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final map = _channelBadges.putIfAbsent(
        channel,
        () => <String, ChatBadge>{},
      );
      _parseIvrBadgeSets(jsonDecode(resp.body), map);
    } catch (_) {}
  }

  void _parseIvrBadgeSets(Object? raw, Map<String, ChatBadge> target) {
    if (raw is! List) return;
    for (final setItem in raw) {
      if (setItem is! Map<String, dynamic>) continue;
      final setId = setItem['set_id']?.toString();
      final versions = setItem['versions'];
      if (setId == null || versions is! List) continue;
      for (final v in versions) {
        if (v is! Map<String, dynamic>) continue;
        final vId = v['id']?.toString();
        final url = preferHighDpi
            ? (v['image_url_2x'] ?? v['image_url_1x'])?.toString() ?? ''
            : (v['image_url_1x'] ?? v['image_url_2x'])?.toString() ?? '';
        final title = v['title']?.toString() ?? setId;
        final rawDesc = v['description']?.toString().trim();
        final description = (rawDesc != null && rawDesc.isNotEmpty && rawDesc != title)
            ? rawDesc
            : null;
        if (vId != null && url.isNotEmpty) {
          final key = '$setId/$vId';
          target[key] = ChatBadge(
            key: key,
            title: title,
            url: url,
            description: description,
          );
        }
      }
    }
  }

  Future<void> _loadTwitchUserEmotes({
    required String userId,
    required String accessToken,
    required String clientId,
  }) async {
    try {
      final headers = <String, String>{
        'Authorization': 'Bearer $accessToken',
        'Client-Id': clientId,
      };
      final resp = await _http
          .get(
            Uri.parse('https://api.twitch.tv/helix/chat/emotes/global'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final data = decoded['data'] as List<dynamic>? ?? const <dynamic>[];
        for (final item in data) {
          if (item is! Map<String, dynamic>) continue;
          final id = item['id']?.toString();
          final name = item['name']?.toString();
          if (id == null || name == null) continue;
          final formats =
              (item['format'] as List<dynamic>?)?.cast<String>() ??
              const <String>[];
          _globalEmotes[name] = ChatEmote(
            id: id,
            code: name,
            url:
                'https://static-cdn.jtvnw.net/emoticons/v2/$id/default/dark/$twitchScaleSuffix',
            previewUrl:
                'https://static-cdn.jtvnw.net/emoticons/v2/$id/default/dark/3.0',
            provider: EmoteProvider.twitch,
            scope: EmoteScope.global,
            animated: formats.contains('animated'),
          );
        }
      }

      final userResp = await _http
          .get(
            Uri.parse(
              'https://api.twitch.tv/helix/chat/emotes/user?user_id=$userId',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10));
      if (userResp.statusCode == 200) {
        final decoded = jsonDecode(userResp.body) as Map<String, dynamic>;
        final data = decoded['data'] as List<dynamic>? ?? const <dynamic>[];
        for (final item in data) {
          if (item is! Map<String, dynamic>) continue;
          final id = item['id']?.toString();
          final name = item['name']?.toString();
          if (id == null || name == null) continue;
          final formats =
              (item['format'] as List<dynamic>?)?.cast<String>() ??
              const <String>[];
          _selfPersonalEmotes[name] = ChatEmote(
            id: id,
            code: name,
            url:
                'https://static-cdn.jtvnw.net/emoticons/v2/$id/default/dark/$twitchScaleSuffix',
            previewUrl:
                'https://static-cdn.jtvnw.net/emoticons/v2/$id/default/dark/3.0',
            provider: EmoteProvider.twitch,
            scope: EmoteScope.personal,
            animated: formats.contains('animated'),
          );
        }
      }
    } catch (_) {}
  }

  void _seedFallbackTwitchGlobals() {
    const popular = <String, String>{
      'Kappa': '25',
      'PogChamp': '305954156',
      'LUL': '425618',
      'BibleThump': '86',
      '4Head': '354',
      'Kreygasm': '41',
      'NotLikeThis': '58765',
      'SeemsGood': '64138',
      'TriHard': '120232',
      'ResidentSleeper': '245',
      'WutFace': '28087',
      'Jebaited': '114836',
    };
    for (final entry in popular.entries) {
      _globalEmotes.putIfAbsent(
        entry.key,
        () => ChatEmote(
          id: entry.value,
          code: entry.key,
          url:
              'https://static-cdn.jtvnw.net/emoticons/v2/${entry.value}/default/dark/$twitchScaleSuffix',
          previewUrl:
              'https://static-cdn.jtvnw.net/emoticons/v2/${entry.value}/default/dark/3.0',
          provider: EmoteProvider.twitch,
          scope: EmoteScope.global,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 7TV REST + EventAPI v3 WebSocket
  // ---------------------------------------------------------------------------

  Future<void> _loadSevenTvGlobal() async {
    try {
      final resp = await _http
          .get(Uri.parse('https://7tv.io/v3/emote-sets/global'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final emotes = data['emotes'] as List<dynamic>? ?? const <dynamic>[];
      for (final item in emotes) {
        final parsed = _parseSevenTvEmote(item, EmoteScope.global);
        if (parsed != null) _globalEmotes[parsed.code] = parsed;
      }
    } catch (_) {}
  }

  Future<void> _loadSevenTvChannel(String channel, String roomId) async {
    try {
      final resp = await _http
          .get(Uri.parse('https://7tv.io/v3/users/twitch/$roomId'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final emoteSet = data['emote_set'] as Map<String, dynamic>?;
      if (emoteSet == null) return;
      final setId = emoteSet['id']?.toString();
      if (setId != null && setId.isNotEmpty) {
        _sevenTvSetToChannel[setId] = channel;
      }
      final target = _channelEmotes.putIfAbsent(
        channel,
        () => <String, ChatEmote>{},
      );
      final emotes = emoteSet['emotes'] as List<dynamic>? ?? const <dynamic>[];
      for (final item in emotes) {
        final parsed = _parseSevenTvEmote(item, EmoteScope.channel);
        if (parsed != null) target[parsed.code] = parsed;
      }
    } catch (_) {}
  }

  Future<void> _loadSevenTvUserPersonal(String twitchUserId) async {
    try {
      final resp = await _http
          .get(Uri.parse('https://7tv.io/v3/users/twitch/$twitchUserId'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final emoteSet = data['emote_set'] as Map<String, dynamic>?;
      final emotes =
          emoteSet?['emotes'] as List<dynamic>? ?? const <dynamic>[];
      final personal = _personalEmotes.putIfAbsent(
        twitchUserId,
        () => <String, ChatEmote>{},
      );
      for (final item in emotes) {
        final parsed = _parseSevenTvEmote(item, EmoteScope.personal);
        if (parsed != null) {
          personal[parsed.code] = parsed;
          _selfPersonalEmotes[parsed.code] = parsed;
        }
      }
    } catch (_) {}
  }

  ChatEmote? _parseSevenTvEmote(Object? raw, EmoteScope scope) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id']?.toString();
    final name = raw['name']?.toString();
    if (id == null || name == null || name.isEmpty) return null;

    final data = raw['data'] as Map<String, dynamic>?;
    final flags = ((raw['flags'] as num?)?.toInt() ?? 0) |
        ((data?['flags'] as num?)?.toInt() ?? 0);
    final zeroWidth = (flags & 1) != 0 || (flags & 256) != 0;
    final animated = (data?['animated'] as bool?) ?? false;
    final host = data?['host'] as Map<String, dynamic>?;
    final hostUrl = host?['url']?.toString();
    final files = host?['files'] as List<dynamic>? ?? const <dynamic>[];

    // Pick smallest sharp scale (1x on 100% displays, 2x on HiDPI) in WebP first.
    final preferredOrder = preferHighDpi
        ? const <String>[
            '2x.webp',
            '1x.webp',
            '2x.gif',
            '2x.png',
            '1x.gif',
            '1x.png',
          ]
        : const <String>[
            '1x.webp',
            '2x.webp',
            '1x.gif',
            '1x.png',
            '2x.gif',
            '2x.png',
          ];
    var fileName = preferredOrder.first;
    final filesByName = <String, Map<String, dynamic>>{};
    for (final f in files.whereType<Map<String, dynamic>>()) {
      final n = f['name']?.toString();
      if (n != null && n.isNotEmpty) filesByName[n] = f;
    }
    Map<String, dynamic>? chosenFile;
    for (final preferred in preferredOrder) {
      final match = filesByName[preferred];
      if (match != null) {
        fileName = preferred;
        chosenFile = match;
        break;
      }
    }
    double? aspectRatio;
    final fw = (chosenFile?['width'] as num?)?.toDouble();
    final fh = (chosenFile?['height'] as num?)?.toDouble();
    if (fw != null && fh != null && fw > 0 && fh > 0) {
      aspectRatio = fw / fh;
    }

    const previewOrder = <String>[
      '4x.webp',
      '4x.gif',
      '4x.png',
      '3x.webp',
      '3x.gif',
      '3x.png',
      '2x.webp',
      '2x.gif',
      '2x.png',
      '1x.webp',
      '1x.gif',
      '1x.png',
    ];
    var previewFileName = fileName;
    for (final candidate in previewOrder) {
      if (filesByName.containsKey(candidate)) {
        previewFileName = candidate;
        break;
      }
    }

    final base = hostUrl != null && hostUrl.isNotEmpty
        ? (hostUrl.startsWith('//') ? 'https:$hostUrl' : hostUrl)
        : 'https://cdn.7tv.app/emote/$id';
    final owner = data?['owner'] as Map<String, dynamic>?;
    final ownerDisplay = owner?['display_name']?.toString().trim();
    final ownerUsername = owner?['username']?.toString().trim();
    final author = (ownerDisplay != null && ownerDisplay.isNotEmpty)
        ? ownerDisplay
        : (ownerUsername != null && ownerUsername.isNotEmpty
              ? ownerUsername
              : null);

    return ChatEmote(
      id: id,
      code: name,
      url: '$base/$fileName',
      previewUrl: '$base/$previewFileName',
      provider: EmoteProvider.sevenTv,
      scope: scope,
      animated: animated,
      zeroWidth: zeroWidth,
      aspectRatio: aspectRatio,
      author: author,
    );
  }

  Future<void> _connectSevenTvEventApi() async {
    if (_disposed || _sevenTvWs != null) return;
    try {
      final ws = await WebSocket.connect(
        'wss://events.7tv.io/v3',
      ).timeout(const Duration(seconds: 10));
      if (_disposed) {
        await ws.close();
        return;
      }
      _sevenTvWs = ws;
      _sevenTvBackoff = 1;
      _sevenTvSub = ws.listen(
        _onSevenTvEvent,
        onError: (_) => _scheduleSevenTvReconnect(),
        onDone: _scheduleSevenTvReconnect,
        cancelOnError: true,
      );

      // Re-subscribe all currently open channels and emote sets.
      for (final entry in _sevenTvSetToChannel.entries) {
        _sendSevenTvSubscribe('emote_set.update', <String, Object?>{
          'object_id': entry.key,
        });
      }
      for (final roomId in _channelToRoomId.values) {
        _subscribeSevenTvCosmetics(roomId);
      }
    } catch (_) {
      _scheduleSevenTvReconnect();
    }
  }

  void _subscribeSevenTvChannel(String channel, String roomId) {
    for (final entry in _sevenTvSetToChannel.entries) {
      if (entry.value == channel) {
        _sendSevenTvSubscribe('emote_set.update', <String, Object?>{
          'object_id': entry.key,
        });
      }
    }
    _subscribeSevenTvCosmetics(roomId);
  }

  void _subscribeSevenTvCosmetics(String roomId) {
    final condition = <String, Object?>{
      'ctx': 'channel',
      'id': roomId,
      'platform': 'TWITCH',
    };
    _sendSevenTvSubscribe('cosmetic.*', condition);
    _sendSevenTvSubscribe('entitlement.*', condition);
  }

  void _sendSevenTvSubscribe(String type, Map<String, Object?> condition) {
    final ws = _sevenTvWs;
    if (ws == null) return;
    try {
      ws.add(
        jsonEncode(<String, Object?>{
          'op': 35, // Subscribe
          'd': <String, Object?>{'type': type, 'condition': condition},
        }),
      );
    } catch (_) {}
  }

  void _onSevenTvEvent(dynamic raw) {
    if (raw is! String || _disposed) return;
    try {
      final msg = jsonDecode(raw) as Map<String, dynamic>;
      final op = (msg['op'] as num?)?.toInt();
      if (op != 0) return; // Dispatch only
      final d = msg['d'] as Map<String, dynamic>?;
      if (d == null) return;
      final type = d['type'] as String?;
      final body = d['body'] as Map<String, dynamic>?;
      if (type == null || body == null) return;

      if (type == 'emote_set.update') {
        _handleSevenTvEmoteSetUpdate(body);
      } else if (type == 'cosmetic.create') {
        _handleSevenTvCosmetic(body);
      } else if (type == 'entitlement.create') {
        _handleSevenTvEntitlement(body);
      }
    } catch (_) {}
  }

  void _handleSevenTvEmoteSetUpdate(Map<String, dynamic> body) {
    final setId = body['id']?.toString();
    if (setId == null) return;
    final channel = _sevenTvSetToChannel[setId];
    if (channel == null) return;
    final map = _channelEmotes.putIfAbsent(
      channel,
      () => <String, ChatEmote>{},
    );
    var changed = false;

    final pushed = body['pushed'] as List<dynamic>?;
    if (pushed != null) {
      for (final p in pushed) {
        if (p is! Map<String, dynamic>) continue;
        final emote = _parseSevenTvEmote(p['value'], EmoteScope.channel);
        if (emote != null) {
          map[emote.code] = emote;
          changed = true;
          _changeEvents.add(
            EmoteSetChangeEvent(
              channel: channel,
              summary: '[7TV] Added emote ${emote.code}',
            ),
          );
        }
      }
    }

    final pulled = body['pulled'] as List<dynamic>?;
    if (pulled != null) {
      for (final p in pulled) {
        if (p is! Map<String, dynamic>) continue;
        final oldVal = p['old_value'] as Map<String, dynamic>?;
        final name = oldVal?['name']?.toString();
        if (name != null && map.remove(name) != null) {
          changed = true;
          _changeEvents.add(
            EmoteSetChangeEvent(
              channel: channel,
              summary: '[7TV] Removed emote $name',
            ),
          );
        }
      }
    }

    final updated = body['updated'] as List<dynamic>?;
    if (updated != null) {
      for (final u in updated) {
        if (u is! Map<String, dynamic>) continue;
        final oldName =
            (u['old_value'] as Map<String, dynamic>?)?['name']?.toString();
        final newEmote = _parseSevenTvEmote(u['value'], EmoteScope.channel);
        if (oldName != null) map.remove(oldName);
        if (newEmote != null) {
          map[newEmote.code] = newEmote;
          changed = true;
          _changeEvents.add(
            EmoteSetChangeEvent(
              channel: channel,
              summary: '[7TV] Renamed ${oldName ?? ''} → ${newEmote.code}',
            ),
          );
        }
      }
    }

    if (changed && !_disposed) notifyListeners();
  }

  void _handleSevenTvCosmetic(Map<String, dynamic> body) {
    final obj = body['object'] as Map<String, dynamic>?;
    if (obj == null) return;
    final kind = obj['kind']?.toString();
    final id = obj['id']?.toString();
    final data = obj['data'] as Map<String, dynamic>?;
    if (kind == null || id == null || data == null) return;

    if (kind == 'PAINT') {
      final paint = _parseSevenTvPaint(id, data);
      if (paint != null) _paintsById[id] = paint;
    } else if (kind == 'BADGE') {
      final host = data['host'] as Map<String, dynamic>?;
      final hostUrl = host?['url']?.toString();
      if (hostUrl != null && hostUrl.isNotEmpty) {
        final full = hostUrl.startsWith('//') ? 'https:$hostUrl' : hostUrl;
        _sevenTvBadgesById[id] = ChatBadge(
          key: '7tv:$id',
          title: data['tooltip']?.toString() ?? '7TV Badge',
          url: '$full/2x.webp',
        );
      }
    }
  }

  SevenTvPaint? _parseSevenTvPaint(String id, Map<String, dynamic> data) {
    final name = data['name']?.toString() ?? 'Paint';
    final rawStops = data['stops'] as List<dynamic>? ?? const <dynamic>[];
    final colors = <Color>[];
    final stops = <double>[];

    for (final s in rawStops) {
      if (s is! Map<String, dynamic>) continue;
      final cInt = (s['color'] as num?)?.toInt();
      final at = (s['at'] as num?)?.toDouble();
      if (cInt != null) {
        colors.add(_rgbaIntToColor(cInt));
        if (at != null) stops.add(at.clamp(0.0, 1.0));
      }
    }
    if (colors.isEmpty) {
      final fallback = (data['color'] as num?)?.toInt();
      if (fallback != null) {
        colors.add(_rgbaIntToColor(fallback));
        stops.add(0.0);
      }
    }
    if (colors.isEmpty) return null;

    final rawShadows = data['shadows'] as List<dynamic>? ?? const <dynamic>[];
    final shadows = <Shadow>[];
    for (final sh in rawShadows) {
      if (sh is! Map<String, dynamic>) continue;
      final cInt = (sh['color'] as num?)?.toInt();
      if (cInt == null) continue;
      shadows.add(
        Shadow(
          color: _rgbaIntToColor(cInt),
          offset: Offset(
            (sh['x_offset'] as num?)?.toDouble() ?? 0,
            (sh['y_offset'] as num?)?.toDouble() ?? 0,
          ),
          blurRadius: (sh['radius'] as num?)?.toDouble() ?? 1,
        ),
      );
    }

    final fn = data['function']?.toString() ?? '';
    return SevenTvPaint(
      id: id,
      name: name,
      colors: colors,
      stops: stops,
      angleDeg: (data['angle'] as num?)?.toDouble() ?? 90,
      isRadial: fn == 'RADIAL_GRADIENT',
      shadows: shadows,
    );
  }

  static Color _rgbaIntToColor(int rgba) {
    final r = (rgba >> 24) & 0xFF;
    final g = (rgba >> 16) & 0xFF;
    final b = (rgba >> 8) & 0xFF;
    final a = rgba & 0xFF;
    return Color.fromARGB(a == 0 ? 255 : a, r, g, b);
  }

  void _handleSevenTvEntitlement(Map<String, dynamic> body) {
    final obj = body['object'] as Map<String, dynamic>?;
    if (obj == null) return;
    final kind = obj['kind']?.toString();
    final refId = obj['ref_id']?.toString();
    final user = obj['user'] as Map<String, dynamic>?;
    final connections = user?['connections'] as List<dynamic>?;
    if (kind == null || refId == null || connections == null) return;

    String? twitchId;
    for (final c in connections) {
      if (c is Map<String, dynamic> && c['platform'] == 'TWITCH') {
        twitchId = c['id']?.toString();
        break;
      }
    }
    if (twitchId == null || twitchId.isEmpty) return;

    if (kind == 'PAINT') {
      _userPaintId[twitchId] = refId;
    } else if (kind == 'BADGE') {
      _userSevenTvBadgeId[twitchId] = refId;
    } else if (kind == 'EMOTE_SET') {
      // Load personal 7TV emote set lazily for this chatter.
      // ignore: unawaited_futures
      _loadPersonalEmoteSetById(twitchId, refId);
    }
  }

  Future<void> _loadPersonalEmoteSetById(
    String twitchUserId,
    String setId,
  ) async {
    if (_personalEmotes.containsKey(twitchUserId)) return;
    try {
      final resp = await _http
          .get(Uri.parse('https://7tv.io/v3/emote-sets/$setId'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final emotes = data['emotes'] as List<dynamic>? ?? const <dynamic>[];
      final target = _personalEmotes.putIfAbsent(
        twitchUserId,
        () => <String, ChatEmote>{},
      );
      for (final item in emotes) {
        final parsed = _parseSevenTvEmote(item, EmoteScope.personal);
        if (parsed != null) target[parsed.code] = parsed;
      }
    } catch (_) {}
  }

  void _scheduleSevenTvReconnect() {
    final sub = _sevenTvSub;
    _sevenTvSub = null;
    if (sub != null) {
      // ignore: unawaited_futures
      sub.cancel();
    }
    final ws = _sevenTvWs;
    _sevenTvWs = null;
    if (ws != null) {
      // ignore: unawaited_futures
      ws.close();
    }
    if (_disposed) return;
    final delay = Duration(seconds: _sevenTvBackoff);
    _sevenTvBackoff = math.min(_sevenTvBackoff * 2, 30);
    _sevenTvReconnect?.cancel();
    _sevenTvReconnect = Timer(delay, _connectSevenTvEventApi);
  }

  // ---------------------------------------------------------------------------
  // BTTV
  // ---------------------------------------------------------------------------

  Future<void> _loadBttvGlobal() async {
    try {
      final resp = await _http
          .get(Uri.parse('https://api.betterttv.net/3/cached/emotes/global'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final list = jsonDecode(resp.body) as List<dynamic>;
      for (final item in list) {
        final e = _parseBttvEmote(item, EmoteScope.global);
        if (e != null) _globalEmotes[e.code] = e;
      }
    } catch (_) {}
  }

  Future<void> _loadBttvChannel(String channel, String roomId) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://api.betterttv.net/3/cached/users/twitch/$roomId',
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final target = _channelEmotes.putIfAbsent(
        channel,
        () => <String, ChatEmote>{},
      );
      for (final key in const <String>['channelEmotes', 'sharedEmotes']) {
        final list = data[key] as List<dynamic>? ?? const <dynamic>[];
        for (final item in list) {
          final e = _parseBttvEmote(item, EmoteScope.channel);
          if (e != null) target[e.code] = e;
        }
      }
    } catch (_) {}
  }

  ChatEmote? _parseBttvEmote(Object? raw, EmoteScope scope) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id']?.toString();
    final code = raw['code']?.toString();
    if (id == null || code == null || code.isEmpty) return null;
    final animated = (raw['animated'] as bool?) ??
        (raw['imageType']?.toString() == 'gif');
    final user = raw['user'] as Map<String, dynamic>?;
    final userDisplay = user?['displayName']?.toString().trim();
    final userName = user?['name']?.toString().trim();
    final author = (userDisplay != null && userDisplay.isNotEmpty)
        ? userDisplay
        : (userName != null && userName.isNotEmpty ? userName : null);
    return ChatEmote(
      id: id,
      code: code,
      url: 'https://cdn.betterttv.net/emote/$id/$bttvScaleSuffix.webp',
      previewUrl: 'https://cdn.betterttv.net/emote/$id/3x.webp',
      provider: EmoteProvider.bttv,
      scope: scope,
      animated: animated,
      zeroWidth: _bttvZeroWidthCodes.contains(code),
      author: author,
    );
  }

  // ---------------------------------------------------------------------------
  // FFZ (including modifier/effect flags!)
  // ---------------------------------------------------------------------------

  Future<void> _loadFfzGlobal() async {
    try {
      final resp = await _http
          .get(Uri.parse('https://api.frankerfacez.com/v1/set/global'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final defaultSets =
          (data['default_sets'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toSet() ??
          <String>{};
      final sets = data['sets'] as Map<String, dynamic>? ?? <String, dynamic>{};
      for (final entry in sets.entries) {
        if (defaultSets.isNotEmpty && !defaultSets.contains(entry.key)) continue;
        _parseFfzSet(entry.value, _globalEmotes, EmoteScope.global);
      }
    } catch (_) {}
  }

  Future<void> _loadFfzChannel(String channel, String roomId) async {
    try {
      final resp = await _http
          .get(Uri.parse('https://api.frankerfacez.com/v1/room/id/$roomId'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final sets = data['sets'] as Map<String, dynamic>? ?? <String, dynamic>{};
      final target = _channelEmotes.putIfAbsent(
        channel,
        () => <String, ChatEmote>{},
      );
      for (final s in sets.values) {
        _parseFfzSet(s, target, EmoteScope.channel);
      }
    } catch (_) {}
  }

  void _parseFfzSet(
    Object? rawSet,
    Map<String, ChatEmote> target,
    EmoteScope scope,
  ) {
    if (rawSet is! Map<String, dynamic>) return;
    final emoticons =
        rawSet['emoticons'] as List<dynamic>? ?? const <dynamic>[];
    for (final item in emoticons) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id']?.toString();
      final name = item['name']?.toString();
      if (id == null || name == null || name.isEmpty) continue;
      final animatedMap = item['animated'] as Map<String, dynamic>?;
      final urls = animatedMap ?? (item['urls'] as Map<String, dynamic>?);
      var url = preferHighDpi
          ? (urls?['2'] ?? urls?['1'] ?? urls?['4'])?.toString() ?? ''
          : (urls?['1'] ?? urls?['2'] ?? urls?['4'])?.toString() ?? '';
      if (url.isEmpty) continue;
      if (url.startsWith('//')) url = 'https:$url';
      var previewUrl = (urls?['4'] ?? urls?['2'] ?? urls?['1'])?.toString() ?? url;
      if (previewUrl.startsWith('//')) previewUrl = 'https:$previewUrl';

      double? aspectRatio;
      final fw = (item['width'] as num?)?.toDouble();
      final fh = (item['height'] as num?)?.toDouble();
      if (fw != null && fh != null && fw > 0 && fh > 0) {
        aspectRatio = fw / fh;
      }

      final owner = item['owner'] as Map<String, dynamic>?;
      final ownerDisplay = owner?['display_name']?.toString().trim();
      final ownerName = owner?['name']?.toString().trim();
      final author = (ownerDisplay != null && ownerDisplay.isNotEmpty)
          ? ownerDisplay
          : (ownerName != null && ownerName.isNotEmpty ? ownerName : null);

      final isModifier = (item['modifier'] as bool?) ?? false;
      final modFlags = (item['modifier_flags'] as num?)?.toInt() ?? 0;
      final effects = isModifier ? _ffzModifierFlagsToEffects(modFlags) : EmoteEffects.none;

      target[name] = ChatEmote(
        id: id,
        code: name,
        url: url,
        previewUrl: previewUrl,
        provider: EmoteProvider.ffz,
        scope: scope,
        animated: animatedMap != null,
        zeroWidth: isModifier && !effects.hasAny,
        effects: effects,
        aspectRatio: aspectRatio,
        author: author,
      );
    }
  }

  static EmoteEffects _ffzModifierFlagsToEffects(int flags) {
    // Standard FFZ modifier bitmask:
    // 2=FlipX, 4=FlipY, 8=GrowX/Wide, 64=Slide, 128=Appear/Jam, 2048=Rainbow, 4096=HyperShake, 8192=Cursed
    return EmoteEffects(
      flipX: (flags & 2) != 0,
      flipY: (flags & 4) != 0,
      wide: (flags & 8) != 0,
      slide: (flags & 64) != 0,
      jam: (flags & 128) != 0,
      rainbow: (flags & 2048) != 0,
      shake: (flags & 4096) != 0,
      cursed: (flags & 8192) != 0,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _sevenTvReconnect?.cancel();
    // ignore: unawaited_futures
    _sevenTvSub?.cancel();
    // ignore: unawaited_futures
    _sevenTvWs?.close();
    // ignore: unawaited_futures
    _changeEvents.close();
    _http.close();
    super.dispose();
  }
}
