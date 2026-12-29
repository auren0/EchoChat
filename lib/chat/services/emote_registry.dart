import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/disk_cache.dart';
import '../irc/irc_parser.dart';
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
  EmoteRegistry({
    http.Client? httpClient,
    this.enableNetwork = true,
    bool? enableEventApi,
    this._diskCache,
    this._currentAccountProvider,
    this._onUnauthorized,
    this._devicePixelRatioProvider,
    this._retryBaseDelay = const Duration(milliseconds: 400),
  }) : _http = httpClient ?? http.Client(),
       enableEventApi = enableEventApi ?? (httpClient == null);

  final http.Client _http;
  final bool enableNetwork;
  final bool enableEventApi;
  final DiskCache? _diskCache;
  final AuthAccount? Function()? _currentAccountProvider;
  final Future<AuthAccount?> Function(String? failedToken)? _onUnauthorized;
  final double Function()? _devicePixelRatioProvider;
  final Duration _retryBaseDelay;

  static const Duration _badgeDiskCacheTtl = Duration(hours: 6);
  static const int _maxBadgeRetries = 2;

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
  bool _twitchGlobalBadgesLoaded = false;
  bool _twitchGlobalBadgesLoadedFromHelix = false;
  final Set<String> _loadedTwitchBadgeChannels = <String>{};
  final Set<String> _helixBadgeChannels = <String>{};
  Future<void>? _globalBadgesInFlight;
  final Map<String, Future<void>> _channelBadgesInFlight =
      <String, Future<void>>{};

  // Third-party badges: FFZ (global user badges + channel custom mod/VIP),
  // BTTV (global user badges), and 7TV (EventAPI v3 cosmetic badges).
  final Map<String, List<ChatBadge>> _ffzUserBadges =
      <String, List<ChatBadge>>{};
  final Map<String, ChatBadge> _ffzChannelModBadges = <String, ChatBadge>{};
  final Map<String, ChatBadge> _ffzChannelVipBadges = <String, ChatBadge>{};
  final Map<String, List<ChatBadge>> _bttvUserBadges =
      <String, List<ChatBadge>>{};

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

  double get _currentDpr =>
      _devicePixelRatioProvider?.call() ??
      ui.PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ??
      1.0;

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
  final StreamController<String?> _badgeUpdates =
      StreamController<String?>.broadcast();

  Stream<EmoteSetChangeEvent> get changeEvents => _changeEvents.stream;

  /// Emits `null` when global/third-party badges finish loading or `channel`
  /// when a channel's badge set finishes loading.
  Stream<String?> get badgeUpdates => _badgeUpdates.stream;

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

  /// Resolves a Twitch badge (`broadcaster/1`, `subscriber/12`, etc.),
  /// applying FFZ custom channel mod/VIP icons and optional `badge-info`
  /// tooltip enrichment (e.g. subscriber months or prediction choice).
  ChatBadge? resolveTwitchBadge(
    String channel,
    String badgeKey, {
    Map<String, String> badgeInfo = const <String, String>{},
  }) {
    final lower = channel.toLowerCase();
    var badge = _channelBadges[lower]?[badgeKey] ?? _globalBadges[badgeKey];

    // Apply FFZ channel custom moderator / VIP badge if present.
    final slash = badgeKey.indexOf('/');
    final badgeId = slash > 0 ? badgeKey.substring(0, slash) : badgeKey;
    if (badgeId == 'moderator') {
      final ffzMod = _ffzChannelModBadges[lower];
      if (ffzMod != null) {
        badge = badge != null
            ? badge.copyWith(
                url: ffzMod.url,
                backgroundColor: ffzMod.backgroundColor,
                cacheKeyOverride: ffzMod.cacheKey,
              )
            : ffzMod;
      }
    } else if (badgeId == 'vip') {
      final ffzVip = _ffzChannelVipBadges[lower];
      if (ffzVip != null) {
        badge = badge != null
            ? badge.copyWith(
                url: ffzVip.url,
                backgroundColor: ffzVip.backgroundColor,
                cacheKeyOverride: ffzVip.cacheKey,
              )
            : ffzVip;
      }
    }

    if (badge == null) return null;

    // Enrich tooltip with `badge-info` (e.g. exact subscriber months or
    // prediction outcome label).
    if (badgeInfo.isNotEmpty) {
      final info = badgeInfo[badgeId];
      if (info != null && info.isNotEmpty) {
        if (badgeId == 'subscriber' || badgeId == 'founder') {
          final months = int.tryParse(info);
          if (months != null && months > 0) {
            final desc = months == 1
                ? 'Subscribed for 1 month'
                : 'Subscribed for $months months';
            badge = badge.copyWith(description: desc);
          }
        } else if (badgeId == 'predictions') {
          badge = badge.copyWith(description: info);
        }
      }
    }
    return badge;
  }

  /// Resolves a 7TV cosmetic badge for [twitchUserId] if entitled.
  ChatBadge? resolveSevenTvBadge(String twitchUserId) {
    final badgeId = _userSevenTvBadgeId[twitchUserId];
    if (badgeId == null) return null;
    return _sevenTvBadgesById[badgeId];
  }

  /// Resolves all third-party badges (FFZ, BTTV, 7TV) for [twitchUserId].
  List<ChatBadge> resolveThirdPartyBadges(String twitchUserId) {
    if (twitchUserId.isEmpty) return const <ChatBadge>[];
    final out = <ChatBadge>[];
    final ffz = _ffzUserBadges[twitchUserId];
    if (ffz != null && ffz.isNotEmpty) {
      out.addAll(ffz);
    }
    final bttv = _bttvUserBadges[twitchUserId];
    if (bttv != null && bttv.isNotEmpty) {
      out.addAll(bttv);
    }
    final sevenTv = resolveSevenTvBadge(twitchUserId);
    if (sevenTv != null) {
      out.add(sevenTv);
    }
    return out;
  }

  /// Resolves a complete ordered badge list for a message:
  /// Twitch badges first (exact IRC `badges` order, skipping unknown badges
  /// silently), followed by third-party badges (FFZ -> BTTV -> 7TV).
  List<ChatBadge> resolveMessageBadges({
    required String channel,
    required List<BadgeRef> badgeRefs,
    Map<String, String> badgeInfo = const <String, String>{},
    String? userId,
  }) {
    final badges = <ChatBadge>[];
    for (final ref in badgeRefs) {
      final resolved = resolveTwitchBadge(
        channel,
        ref.key,
        badgeInfo: badgeInfo,
      );
      if (resolved != null) {
        badges.add(resolved);
      }
    }
    if (userId != null && userId.isNotEmpty) {
      final thirdParty = resolveThirdPartyBadges(userId);
      if (thirdParty.isNotEmpty) {
        badges.addAll(thirdParty);
      }
    }
    return badges;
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

  /// Loads global 7TV, BTTV, FFZ emotes/badges and global Twitch badges.
  /// Retries global Twitch badges automatically if a previous attempt failed.
  Future<void> ensureGlobalsLoaded() {
    if (!enableNetwork) return Future<void>.value();
    if (_globalsLoaded) {
      if (!_twitchGlobalBadgesLoaded) {
        return _ensureTwitchGlobalBadgesLoaded();
      }
      return Future<void>.value();
    }
    return _globalsFuture ??= _runLoadGlobals().whenComplete(() {
      if (!_globalsLoaded) {
        _globalsFuture = null;
      }
    });
  }

  Future<void> _runLoadGlobals() async {
    await Future.wait<void>(<Future<void>>[
      _loadSevenTvGlobal(),
      _loadBttvGlobal(),
      _loadBttvGlobalBadges(),
      _loadFfzGlobal(),
      _loadFfzGlobalBadges(),
      _ensureTwitchGlobalBadgesLoaded(),
    ]);
    _seedFallbackTwitchGlobals();
    _globalsLoaded = true;
    if (!_disposed) notifyListeners();
    // Connect 7TV EventAPI v3 WebSocket for live updates & cosmetics.
    // ignore: unawaited_futures
    _connectSevenTvEventApi();
  }

  /// Re-fetches Twitch global & open channel badge sets via Helix after the
  /// user signs in or switches accounts (if not already loaded via Helix).
  Future<void> reloadBadgesAfterAuthChange({
    Iterable<({String channel, String? roomId})> openChannels =
        const <({String channel, String? roomId})>[],
  }) async {
    if (!enableNetwork || _disposed) return;
    final account = _currentAccountProvider?.call();
    if (account == null) return;
    final futures = <Future<void>>[];
    if (!_twitchGlobalBadgesLoadedFromHelix) {
      futures.add(_ensureTwitchGlobalBadgesLoaded(forceNetwork: true));
    }
    for (final ch in openChannels) {
      final lower = ch.channel.trim().toLowerCase();
      if (lower.isEmpty) continue;
      final rid = ch.roomId ?? _channelToRoomId[lower];
      if (!_helixBadgeChannels.contains(lower)) {
        futures.add(
          _ensureTwitchChannelBadgesLoaded(
            lower,
            roomId: rid,
            forceNetwork: true,
          ),
        );
      }
    }
    if (futures.isNotEmpty) {
      await Future.wait<void>(futures);
    }
  }

  /// Clears user-specific personal emotes when switching/signing out accounts.
  void clearPersonalEmotes() {
    if (_selfPersonalEmotes.isEmpty) return;
    _selfPersonalEmotes.clear();
    if (!_disposed) notifyListeners();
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
    // Run globals + room-ID resolution in parallel!
    final globalsFuture = ensureGlobalsLoaded();
    var resolvedRoomId = roomId ?? _channelToRoomId[lower];

    if (resolvedRoomId == null || resolvedRoomId.isEmpty) {
      resolvedRoomId = await _resolveTwitchRoomId(lower);
    }
    if (resolvedRoomId != null && resolvedRoomId.isNotEmpty) {
      _channelToRoomId[lower] = resolvedRoomId;
    }

    final badgesFuture = _ensureTwitchChannelBadgesLoaded(
      lower,
      roomId: resolvedRoomId,
    );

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
    // Prefer official Helix GET /helix/users when signed in.
    final account = _currentAccountProvider?.call();
    if (account != null &&
        account.accessToken.isNotEmpty &&
        account.clientId.isNotEmpty) {
      try {
        final resp = await _helixGetWithRetry(
          Uri.https('api.twitch.tv', '/helix/users', <String, String>{
            'login': channelLogin,
          }),
        );
        if (resp != null && resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map<String, dynamic>) {
            final data = decoded['data'];
            if (data is List && data.isNotEmpty && data.first is Map) {
              final id = (data.first as Map<String, dynamic>)['id']?.toString();
              if (id != null && id.isNotEmpty) return id;
            }
          }
        }
      } catch (_) {}
    }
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
  // Twitch Badges & Emotes (Helix primary + disk cache + retries + fallbacks)
  // ---------------------------------------------------------------------------

  void _emitBadgeUpdate(String? channel) {
    if (_disposed) return;
    if (!_badgeUpdates.isClosed) {
      _badgeUpdates.add(channel);
    }
    notifyListeners();
  }

  String _pickTwitchBadgeUrl(Map<String, Object?> version) {
    final dpr = _currentDpr;
    final url1x = version['image_url_1x']?.toString() ?? '';
    final url2x = version['image_url_2x']?.toString() ?? '';
    final url4x = version['image_url_4x']?.toString() ?? '';
    if (dpr > 2.25) {
      if (url4x.isNotEmpty) return url4x;
      if (url2x.isNotEmpty) return url2x;
      return url1x;
    }
    if (dpr > 1.25) {
      if (url2x.isNotEmpty) return url2x;
      if (url4x.isNotEmpty) return url4x;
      return url1x;
    }
    if (url1x.isNotEmpty) return url1x;
    if (url2x.isNotEmpty) return url2x;
    return url4x;
  }

  Future<http.Response?> _httpGetWithRetry(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    for (var attempt = 0; attempt <= _maxBadgeRetries; attempt++) {
      if (_disposed) return null;
      try {
        final resp = await _http.get(uri, headers: headers).timeout(timeout);
        if (resp.statusCode == 200) return resp;
        final retryable = resp.statusCode == 429 || resp.statusCode >= 500;
        if (!retryable || attempt == _maxBadgeRetries) return resp;
      } catch (_) {
        if (attempt == _maxBadgeRetries) return null;
      }
      if (_retryBaseDelay > Duration.zero) {
        await Future<void>.delayed(_retryBaseDelay * (attempt + 1));
      }
    }
    return null;
  }

  /// Authenticated Twitch Helix GET using the signed-in account's token,
  /// single-flight 401 refresh via [_onUnauthorized], and transient retries.
  Future<http.Response?> _helixGetWithRetry(Uri uri) async {
    var account = _currentAccountProvider?.call();
    if (account == null ||
        account.accessToken.isEmpty ||
        account.clientId.isEmpty) {
      return null;
    }
    var refreshedOn401 = false;
    for (var attempt = 0; attempt <= _maxBadgeRetries; attempt++) {
      if (_disposed) return null;
      final active = _currentAccountProvider?.call() ?? account;
      if (active == null ||
          active.accessToken.isEmpty ||
          active.clientId.isEmpty) {
        return null;
      }
      final sentToken = active.accessToken;
      try {
        final resp = await _http
            .get(
              uri,
              headers: <String, String>{
                'Authorization': 'Bearer $sentToken',
                'Client-Id': active.clientId,
              },
            )
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200) return resp;
        if (resp.statusCode == 401 &&
            !refreshedOn401 &&
            _onUnauthorized != null) {
          refreshedOn401 = true;
          final refreshed = await _onUnauthorized(sentToken);
          if (refreshed != null && refreshed.accessToken.isNotEmpty) {
            account = refreshed;
            continue;
          }
          return resp;
        }
        final retryable = resp.statusCode == 429 || resp.statusCode >= 500;
        if (!retryable || attempt == _maxBadgeRetries) return resp;
      } catch (_) {
        if (attempt == _maxBadgeRetries) return null;
      }
      if (_retryBaseDelay > Duration.zero) {
        await Future<void>.delayed(_retryBaseDelay * (attempt + 1));
      }
    }
    return null;
  }

  Future<bool> _hydrateBadgeSetFromDisk({
    required String cacheKey,
    required Map<String, ChatBadge> target,
    String? channelNamespace,
  }) async {
    final cache = _diskCache;
    if (cache == null) return false;
    try {
      final bytes = await cache.read(cacheKey);
      if (bytes == null || bytes.isEmpty) return false;
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) return false;
      final cachedAtMs = (decoded['cachedAtMs'] as num?)?.toInt() ?? 0;
      final sets = decoded['sets'];
      final parsed = _parseHelixBadgeSetsList(
        sets,
        target,
        channelNamespace: channelNamespace,
      );
      if (parsed == 0) return false;
      final age = DateTime.now().millisecondsSinceEpoch - cachedAtMs;
      return age >= 0 && age < _badgeDiskCacheTtl.inMilliseconds;
    } catch (_) {
      return false;
    }
  }

  Future<void> _writeBadgeSetToDisk(
    String cacheKey,
    List<Map<String, Object?>> normalizedSets,
  ) async {
    final cache = _diskCache;
    if (cache == null || normalizedSets.isEmpty) return;
    try {
      final payload = jsonEncode(<String, Object?>{
        'cachedAtMs': DateTime.now().millisecondsSinceEpoch,
        'sets': normalizedSets,
      });
      await cache.write(cacheKey, Uint8List.fromList(utf8.encode(payload)));
    } catch (_) {}
  }

  Future<void> _ensureTwitchGlobalBadgesLoaded({bool forceNetwork = false}) {
    if (!enableNetwork) return Future<void>.value();
    if (_twitchGlobalBadgesLoaded && !forceNetwork) {
      return Future<void>.value();
    }
    return _globalBadgesInFlight ??= _loadTwitchGlobalBadges(
      forceNetwork: forceNetwork,
    ).whenComplete(() => _globalBadgesInFlight = null);
  }

  Future<void> _loadTwitchGlobalBadges({bool forceNetwork = false}) async {
    const diskKey = 'badge_set:twitch:global';
    final freshFromDisk = await _hydrateBadgeSetFromDisk(
      cacheKey: diskKey,
      target: _globalBadges,
    );
    if (_globalBadges.isNotEmpty) {
      _twitchGlobalBadgesLoaded = true;
      _emitBadgeUpdate(null);
      if (freshFromDisk && !forceNetwork) return;
    }

    // 1. Primary: official Twitch Helix GET /helix/chat/badges/global
    final account = _currentAccountProvider?.call();
    if (account != null &&
        account.accessToken.isNotEmpty &&
        account.clientId.isNotEmpty) {
      final resp = await _helixGetWithRetry(
        Uri.parse('https://api.twitch.tv/helix/chat/badges/global'),
      );
      if (resp != null && resp.statusCode == 200) {
        final sets = _extractHelixDataList(resp.body);
        if (sets != null &&
            _parseHelixBadgeSetsList(sets, _globalBadges) > 0) {
          _twitchGlobalBadgesLoaded = true;
          _twitchGlobalBadgesLoadedFromHelix = true;
          unawaited(_writeBadgeSetToDisk(diskKey, sets));
          _emitBadgeUpdate(null);
          return;
        }
      }
    }

    // 2. Fallback (unofficial legacy Twitch endpoint): best-effort when signed
    //    out or when Helix fails.
    final legacyResp = await _httpGetWithRetry(
      Uri.parse('https://badges.twitch.tv/v1/badges/global/display'),
    );
    if (legacyResp != null && legacyResp.statusCode == 200) {
      final sets = _convertLegacyBadgeSetsToHelixFormat(legacyResp.body);
      if (sets != null && _parseHelixBadgeSetsList(sets, _globalBadges) > 0) {
        _twitchGlobalBadgesLoaded = true;
        unawaited(_writeBadgeSetToDisk(diskKey, sets));
        _emitBadgeUpdate(null);
        return;
      }
    }

    // 3. Final best-effort fallback (unofficial community mirror) when both
    //    Helix and the retired legacy badges.twitch.tv host are unavailable.
    final ivrResp = await _httpGetWithRetry(
      Uri.parse('https://api.ivr.fi/v2/twitch/badges/global'),
      headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
    );
    if (ivrResp != null && ivrResp.statusCode == 200) {
      final sets = _extractIvrBadgeSetsList(ivrResp.body);
      if (sets != null && _parseHelixBadgeSetsList(sets, _globalBadges) > 0) {
        _twitchGlobalBadgesLoaded = true;
        unawaited(_writeBadgeSetToDisk(diskKey, sets));
        _emitBadgeUpdate(null);
      }
    }
  }

  Future<void> _ensureTwitchChannelBadgesLoaded(
    String channel, {
    String? roomId,
    bool forceNetwork = false,
  }) {
    if (!enableNetwork) return Future<void>.value();
    final lower = channel.trim().toLowerCase();
    if (lower.isEmpty) return Future<void>.value();
    if (_loadedTwitchBadgeChannels.contains(lower) && !forceNetwork) {
      return Future<void>.value();
    }
    final existing = _channelBadgesInFlight[lower];
    if (existing != null) return existing;
    final future = _loadTwitchChannelBadges(
      lower,
      roomId: roomId,
      forceNetwork: forceNetwork,
    );
    _channelBadgesInFlight[lower] = future;
    future.whenComplete(() {
      if (identical(_channelBadgesInFlight[lower], future)) {
        _channelBadgesInFlight.remove(lower);
      }
    });
    return future;
  }

  Future<void> _loadTwitchChannelBadges(
    String channel, {
    String? roomId,
    bool forceNetwork = false,
  }) async {
    final lower = channel.trim().toLowerCase();
    final resolvedRoomId = (roomId != null && roomId.isNotEmpty)
        ? roomId
        : _channelToRoomId[lower];
    final target = _channelBadges.putIfAbsent(
      lower,
      () => <String, ChatBadge>{},
    );
    final diskKey =
        'badge_set:twitch:channel:${resolvedRoomId ?? lower}';

    final freshFromDisk = await _hydrateBadgeSetFromDisk(
      cacheKey: diskKey,
      target: target,
      channelNamespace: lower,
    );
    if (target.isNotEmpty) {
      _loadedTwitchBadgeChannels.add(lower);
      _emitBadgeUpdate(lower);
      if (freshFromDisk && !forceNetwork) return;
    }

    // 1. Primary: official Twitch Helix GET /helix/chat/badges?broadcaster_id=
    final account = _currentAccountProvider?.call();
    if (resolvedRoomId != null &&
        resolvedRoomId.isNotEmpty &&
        account != null &&
        account.accessToken.isNotEmpty &&
        account.clientId.isNotEmpty) {
      final resp = await _helixGetWithRetry(
        Uri.https('api.twitch.tv', '/helix/chat/badges', <String, String>{
          'broadcaster_id': resolvedRoomId,
        }),
      );
      if (resp != null && resp.statusCode == 200) {
        final sets = _extractHelixDataList(resp.body);
        if (sets != null) {
          _parseHelixBadgeSetsList(sets, target, channelNamespace: lower);
          _loadedTwitchBadgeChannels.add(lower);
          _helixBadgeChannels.add(lower);
          if (sets.isNotEmpty) {
            unawaited(_writeBadgeSetToDisk(diskKey, sets));
          }
          _emitBadgeUpdate(lower);
          return;
        }
      }
    }

    // 2. Fallback (unofficial legacy Twitch endpoint): best-effort when signed
    //    out or when Helix fails.
    if (resolvedRoomId != null && resolvedRoomId.isNotEmpty) {
      final legacyResp = await _httpGetWithRetry(
        Uri.parse(
          'https://badges.twitch.tv/v1/badges/channels/$resolvedRoomId/display',
        ),
      );
      if (legacyResp != null && legacyResp.statusCode == 200) {
        final sets = _convertLegacyBadgeSetsToHelixFormat(legacyResp.body);
        if (sets != null) {
          _parseHelixBadgeSetsList(sets, target, channelNamespace: lower);
          _loadedTwitchBadgeChannels.add(lower);
          if (sets.isNotEmpty) {
            unawaited(_writeBadgeSetToDisk(diskKey, sets));
          }
          _emitBadgeUpdate(lower);
          return;
        }
      }
    }

    // 3. Final best-effort fallback (unofficial community mirror) when both
    //    Helix and the legacy badges.twitch.tv host are unavailable.
    final ivrResp = await _httpGetWithRetry(
      Uri.parse(
        'https://api.ivr.fi/v2/twitch/badges/channel?login=$lower',
      ),
      headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
    );
    if (ivrResp != null && ivrResp.statusCode == 200) {
      final sets = _extractIvrBadgeSetsList(ivrResp.body);
      if (sets != null) {
        _parseHelixBadgeSetsList(sets, target, channelNamespace: lower);
        _loadedTwitchBadgeChannels.add(lower);
        if (sets.isNotEmpty) {
          unawaited(_writeBadgeSetToDisk(diskKey, sets));
        }
        _emitBadgeUpdate(lower);
      }
    }
  }

  List<Map<String, Object?>>? _extractHelixDataList(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['data'];
      if (data is! List) return null;
      return data
          .whereType<Map<String, dynamic>>()
          .map(Map<String, Object?>.from)
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, Object?>>? _extractIvrBadgeSetsList(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(Map<String, Object?>.from)
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  /// Converts the unofficial legacy `badges.twitch.tv/v1` `badge_sets` map
  /// format into Helix's `{set_id, versions: [...]}` shape.
  List<Map<String, Object?>>? _convertLegacyBadgeSetsToHelixFormat(
    String body,
  ) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final rawSets = decoded['badge_sets'];
      if (rawSets is! Map<String, dynamic>) return null;
      final out = <Map<String, Object?>>[];
      for (final setEntry in rawSets.entries) {
        final setVal = setEntry.value;
        if (setVal is! Map<String, dynamic>) continue;
        final rawVersions = setVal['versions'];
        if (rawVersions is! Map<String, dynamic>) continue;
        final versions = <Map<String, Object?>>[];
        for (final vEntry in rawVersions.entries) {
          final vVal = vEntry.value;
          if (vVal is! Map<String, dynamic>) continue;
          versions.add(<String, Object?>{
            'id': vEntry.key,
            'image_url_1x': vVal['image_url_1x'],
            'image_url_2x': vVal['image_url_2x'],
            'image_url_4x': vVal['image_url_4x'],
            'title': vVal['title'] ?? setEntry.key,
            'description': vVal['description'],
          });
        }
        out.add(<String, Object?>{
          'set_id': setEntry.key,
          'versions': versions,
        });
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  int _parseHelixBadgeSetsList(
    Object? raw,
    Map<String, ChatBadge> target, {
    String? channelNamespace,
  }) {
    if (raw is! List) return 0;
    var parsedCount = 0;
    for (final setItem in raw) {
      if (setItem is! Map<String, Object?>) continue;
      final setId = setItem['set_id']?.toString();
      final versions = setItem['versions'];
      if (setId == null || setId.isEmpty || versions is! List) continue;
      for (final v in versions) {
        if (v is! Map<String, Object?>) continue;
        final vId = v['id']?.toString();
        final url = _pickTwitchBadgeUrl(v);
        final title = v['title']?.toString() ?? setId;
        final rawDesc = v['description']?.toString().trim();
        final description =
            (rawDesc != null && rawDesc.isNotEmpty && rawDesc != title)
            ? rawDesc
            : null;
        if (vId != null && vId.isNotEmpty && url.isNotEmpty) {
          final key = '$setId/$vId';
          target[key] = ChatBadge(
            key: key,
            title: title,
            url: url,
            description: description,
            cacheKeyOverride: channelNamespace != null
                ? 'badge:ch:$channelNamespace:$key'
                : null,
          );
          parsedCount++;
        }
      }
    }
    return parsedCount;
  }

  static int? _parseHexColorInt(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final clean = hex.startsWith('#') ? hex.substring(1) : hex;
    if (clean.length != 6) return null;
    final rgb = int.tryParse(clean, radix: 16);
    return rgb == null ? null : (0xFF000000 | rgb);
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
    if (_disposed || !enableEventApi || _sevenTvWs != null) return;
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
        final dpr = _currentDpr;
        final file = dpr > 2.25
            ? '3x.webp'
            : (dpr > 1.25 ? '2x.webp' : '1x.webp');
        _sevenTvBadgesById[id] = ChatBadge(
          key: '7tv:$id',
          title: data['tooltip']?.toString() ?? '7TV Badge',
          url: '$full/$file',
          description: '7TV',
          provider: BadgeProvider.sevenTv,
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

  Future<void> _loadBttvGlobalBadges() async {
    try {
      final resp = await _httpGetWithRetry(
        Uri.parse('https://api.betterttv.net/3/cached/badges/twitch'),
      );
      if (resp == null || resp.statusCode != 200) return;
      final list = jsonDecode(resp.body);
      if (list is! List) return;
      var loaded = 0;
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final providerId = item['providerId']?.toString();
        final badgeObj = item['badge'] as Map<String, dynamic>?;
        if (providerId == null || providerId.isEmpty || badgeObj == null) {
          continue;
        }
        final type = badgeObj['type']?.toString() ?? '0';
        final title = badgeObj['description']?.toString().trim() ?? 'BetterTTV';
        final svgUrl = badgeObj['svg']?.toString() ?? '';
        if (svgUrl.isEmpty) continue;
        final badge = ChatBadge(
          key: 'bttv:$type',
          title: title,
          url: svgUrl,
          description: 'BetterTTV',
          provider: BadgeProvider.bttv,
          backgroundColor: 0xFFD50014,
        );
        final listForUser = _bttvUserBadges.putIfAbsent(
          providerId,
          () => <ChatBadge>[],
        );
        if (!listForUser.any((b) => b.key == badge.key)) {
          listForUser.add(badge);
          loaded++;
        }
      }
      if (loaded > 0) _emitBadgeUpdate(null);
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

  Future<void> _loadFfzGlobalBadges() async {
    try {
      final resp = await _httpGetWithRetry(
        Uri.parse('https://api.frankerfacez.com/v1/badges/ids'),
      );
      if (resp == null || resp.statusCode != 200) return;
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return;
      final rawBadges = data['badges'] as List<dynamic>? ?? const <dynamic>[];
      final rawUsers = data['users'] as Map<String, dynamic>? ?? const <String, dynamic>{};

      final badgeDefs = <String, ChatBadge>{};
      for (final item in rawBadges) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id']?.toString();
        if (id == null || id.isEmpty) continue;
        final urls = item['urls'] as Map<String, dynamic>?;
        final url = _pickFfzBadgeUrl(urls, fallback: item['image']?.toString());
        if (url.isEmpty) continue;
        final title = item['title']?.toString().trim();
        final name = item['name']?.toString().trim();
        badgeDefs[id] = ChatBadge(
          key: 'ffz:$id',
          title: (title != null && title.isNotEmpty)
              ? title
              : (name != null && name.isNotEmpty ? name : 'FrankerFaceZ'),
          url: url,
          description: 'FrankerFaceZ',
          provider: BadgeProvider.ffz,
          backgroundColor: _parseHexColorInt(item['color']?.toString()),
        );
      }

      var assigned = 0;
      for (final entry in rawUsers.entries) {
        final badge = badgeDefs[entry.key];
        final users = entry.value;
        if (badge == null || users is! List) continue;
        for (final uid in users) {
          final userId = uid?.toString() ?? '';
          if (userId.isEmpty) continue;
          final listForUser = _ffzUserBadges.putIfAbsent(
            userId,
            () => <ChatBadge>[],
          );
          if (!listForUser.any((b) => b.key == badge.key)) {
            listForUser.add(badge);
            assigned++;
          }
        }
      }
      if (assigned > 0) _emitBadgeUpdate(null);
    } catch (_) {}
  }

  String _pickFfzBadgeUrl(Map<String, dynamic>? urls, {String? fallback}) {
    final dpr = _currentDpr;
    final raw = dpr > 2.25
        ? (urls?['4'] ?? urls?['2'] ?? urls?['1'] ?? fallback)?.toString()
        : dpr > 1.25
        ? (urls?['2'] ?? urls?['4'] ?? urls?['1'] ?? fallback)?.toString()
        : (urls?['1'] ?? urls?['2'] ?? urls?['4'] ?? fallback)?.toString();
    if (raw == null || raw.isEmpty) return '';
    return raw.startsWith('//') ? 'https:$raw' : raw;
  }

  Future<void> _loadFfzChannel(String channel, String roomId) async {
    try {
      final resp = await _http
          .get(Uri.parse('https://api.frankerfacez.com/v1/room/id/$roomId'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final room = data['room'] as Map<String, dynamic>?;
      var customBadgeChanged = false;
      if (room != null) {
        final modUrls = room['mod_urls'] as Map<String, dynamic>?;
        final modUrl = _pickFfzBadgeUrl(
          modUrls,
          fallback: room['moderator_badge']?.toString(),
        );
        if (modUrl.isNotEmpty) {
          _ffzChannelModBadges[channel] = ChatBadge(
            key: 'moderator/1',
            title: 'Moderator',
            url: modUrl,
            description: 'Channel Moderator (FFZ)',
            provider: BadgeProvider.ffz,
            backgroundColor: 0xFF00AD03,
            cacheKeyOverride: 'badge:ffz:$channel:mod',
          );
          customBadgeChanged = true;
        }
        final rawVip = room['vip_badge'];
        String vipUrl = '';
        if (rawVip is Map<String, dynamic>) {
          vipUrl = _pickFfzBadgeUrl(rawVip);
        } else if (rawVip is String && rawVip.isNotEmpty) {
          vipUrl = rawVip.startsWith('//') ? 'https:$rawVip' : rawVip;
        }
        if (vipUrl.isNotEmpty) {
          _ffzChannelVipBadges[channel] = ChatBadge(
            key: 'vip/1',
            title: 'VIP',
            url: vipUrl,
            description: 'Channel VIP (FFZ)',
            provider: BadgeProvider.ffz,
            cacheKeyOverride: 'badge:ffz:$channel:vip',
          );
          customBadgeChanged = true;
        }
      }

      final sets = data['sets'] as Map<String, dynamic>? ?? <String, dynamic>{};
      final target = _channelEmotes.putIfAbsent(
        channel,
        () => <String, ChatEmote>{},
      );
      for (final s in sets.values) {
        _parseFfzSet(s, target, EmoteScope.channel);
      }
      if (customBadgeChanged) {
        _emitBadgeUpdate(channel);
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
    // ignore: unawaited_futures
    _badgeUpdates.close();
    _http.close();
    super.dispose();
  }
}
