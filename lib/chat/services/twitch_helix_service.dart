import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../models/chat_message.dart';
import '../models/chatter_list.dart';

@immutable
class ChannelStreamInfo {
  const ChannelStreamInfo({
    required this.login,
    required this.displayName,
    this.broadcasterId,
    this.avatarUrl,
    this.isLive = false,
    this.viewerCount = 0,
    this.startedAt,
    this.title = '',
    this.categoryName = '',
    required this.fetchedAt,
  });

  final String login;
  final String displayName;
  final String? broadcasterId;
  final String? avatarUrl;
  final bool isLive;
  final int viewerCount;
  final DateTime? startedAt;
  final String title;
  final String categoryName;
  final DateTime fetchedAt;

  Duration? get uptime =>
      isLive && startedAt != null ? DateTime.now().difference(startedAt!) : null;

  bool sameContentAs(ChannelStreamInfo? other) {
    if (other == null) return false;
    return login == other.login &&
        displayName == other.displayName &&
        broadcasterId == other.broadcasterId &&
        avatarUrl == other.avatarUrl &&
        isLive == other.isLive &&
        viewerCount == other.viewerCount &&
        startedAt == other.startedAt &&
        title == other.title &&
        categoryName == other.categoryName;
  }
}

/// Optional viewer channel points snapshot (gated behind feature flag).
@immutable
class ChannelPointsState {
  const ChannelPointsState({
    required this.balance,
    this.availableClaimId,
    this.pointsName,
  });

  final int balance;
  final String? availableClaimId;
  final String? pointsName;

  bool get hasBonusChest =>
      availableClaimId != null && availableClaimId!.isNotEmpty;
}

/// Feature flags for experimental/unofficial capabilities.
abstract final class EchoChatFeatureFlags {
  /// Disabled by default: official Helix does not expose viewer channel points,
  /// and Twitch GQL (`ChannelPointsContext`) rejects 3rd-party OAuth tokens and
  /// Client-IDs with HTTP 400 / empty data.
  static const bool enableExperimentalGqlChannelPoints = false;
}

@immutable
class TwitchUserProfile {
  const TwitchUserProfile({
    required this.id,
    required this.login,
    required this.displayName,
    this.profileImageUrl,
    this.description,
    this.createdAt,
    this.broadcasterType,
    this.subMonths,
    this.isFollowing,
    this.followedAt,
  });

  final String id;
  final String login;
  final String displayName;
  final String? profileImageUrl;
  final String? description;
  final DateTime? createdAt;
  final String? broadcasterType;
  final int? subMonths;
  final bool? isFollowing;
  final DateTime? followedAt;
}

@immutable
class ChannelPollChoice {
  const ChannelPollChoice({
    required this.id,
    required this.title,
    required this.votes,
  });

  final String id;
  final String title;
  final int votes;
}

@immutable
class ChannelPoll {
  const ChannelPoll({
    required this.id,
    required this.title,
    required this.status,
    required this.choices,
    this.endsAt,
  });

  final String id;
  final String title;
  final String status;
  final List<ChannelPollChoice> choices;
  final DateTime? endsAt;

  int get totalVotes => choices.fold<int>(0, (sum, c) => sum + c.votes);
  bool get isActive => status == 'ACTIVE';
}

@immutable
class PredictionOutcome {
  const PredictionOutcome({
    required this.id,
    required this.title,
    required this.users,
    required this.channelPoints,
    required this.color,
  });

  final String id;
  final String title;
  final int users;
  final int channelPoints;
  final String color; // BLUE or PINK
}

@immutable
class ChannelPrediction {
  const ChannelPrediction({
    required this.id,
    required this.title,
    required this.status,
    required this.outcomes,
    this.winningOutcomeId,
    this.locksAt,
  });

  final String id;
  final String title;
  final String status;
  final List<PredictionOutcome> outcomes;
  final String? winningOutcomeId;
  final DateTime? locksAt;

  int get totalPoints =>
      outcomes.fold<int>(0, (sum, o) => sum + o.channelPoints);
  bool get isActive => status == 'ACTIVE' || status == 'LOCKED';
}

/// Official Twitch Helix pinned message payload from `GET /helix/chat/pins`.
@immutable
class TwitchPinnedMessageData {
  const TwitchPinnedMessageData({
    required this.messageId,
    required this.senderUserId,
    required this.senderLogin,
    required this.senderDisplayName,
    required this.text,
    this.pinnedByDisplayName,
    this.twitchEmoteIdsByText = const <String, String>{},
  });

  final String messageId;
  final String senderUserId;
  final String senderLogin;
  final String senderDisplayName;
  final String text;
  final String? pinnedByDisplayName;
  final Map<String, String> twitchEmoteIdsByText;
}

/// Twitch Helix REST client for user profiles, moderation actions
/// (timeout, ban, delete), polls, and predictions.
class TwitchHelixService {
  TwitchHelixService({
    http.Client? httpClient,
    AuthAccount? Function()? currentAccountProvider,
    Future<AuthAccount?> Function()? onUnauthorized,
    Future<AuthAccount?> Function(String? failedAccessToken)?
    onUnauthorizedWithToken,
  }) : _currentAccountProvider = currentAccountProvider,
       _http = (onUnauthorizedWithToken != null ||
               onUnauthorized != null ||
               currentAccountProvider != null)
           ? _AutoRefreshHttpClient(
               httpClient ?? http.Client(),
               currentAccountProvider: currentAccountProvider,
               onUnauthorized:
                   onUnauthorizedWithToken ??
                   (onUnauthorized != null
                       ? (_) => onUnauthorized()
                       : null),
             )
           : (httpClient ?? http.Client());

  final AuthAccount? Function()? _currentAccountProvider;
  final http.Client _http;
  final Map<String, ChannelStreamInfo> _streamInfoCache =
      <String, ChannelStreamInfo>{};
  static const Duration _cacheTtl = Duration(seconds: 30);

  final Map<String, Future<ChatterListSnapshot>> _inFlightChatters =
      <String, Future<ChatterListSnapshot>>{};
  final Map<String, ({ChatterListSnapshot snapshot, DateTime cachedAt})>
  _chatterListCache =
      <String, ({ChatterListSnapshot snapshot, DateTime cachedAt})>{};
  static const Duration _chatterCacheTtl = Duration(seconds: 15);

  ChannelStreamInfo? getCachedStreamInfo(String login) =>
      _streamInfoCache[login.trim().toLowerCase()];

  /// Clears cached chatter lists (all channels if [channelLogin] is null).
  void invalidateChatterCache([String? channelLogin]) {
    if (channelLogin == null) {
      _chatterListCache.clear();
      return;
    }
    final lower = channelLogin.trim().toLowerCase();
    _chatterListCache.removeWhere((k, _) => k.contains(':$lower:'));
  }

  /// Fetches channel avatar, live status, uptime, viewer count, stream title,
  /// and category via Helix (`Get Users`, `Get Streams`, `Get Channels`) when
  /// signed in, with public GQL fallback when anonymous. Results are cached.
  Future<ChannelStreamInfo?> fetchChannelStreamInfo({
    required String login,
    String? broadcasterId,
    AuthAccount? account,
    bool forceRefresh = false,
  }) async {
    final lower = login.trim().toLowerCase();
    if (lower.isEmpty) return null;

    final cached = _streamInfoCache[lower];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
      return cached;
    }

    ChannelStreamInfo? info;
    if (account != null && account.clientId.isNotEmpty) {
      info = await _fetchStreamInfoHelix(
        lower: lower,
        broadcasterId: broadcasterId ?? cached?.broadcasterId,
        account: account,
      );
    }
    info ??= await _fetchStreamInfoPublicGql(lower);

    if (info != null) {
      _streamInfoCache[lower] = info;
    }
    return info ?? cached;
  }

  Future<ChannelStreamInfo?> _fetchStreamInfoHelix({
    required String lower,
    required String? broadcasterId,
    required AuthAccount account,
  }) async {
    try {
      final headers = _headers(account);
      final futures = await Future.wait<http.Response>(<Future<http.Response>>[
        _http
            .get(
              Uri.parse('https://api.twitch.tv/helix/users?login=$lower'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8)),
        _http
            .get(
              Uri.parse(
                'https://api.twitch.tv/helix/streams?user_login=$lower',
              ),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8)),
      ]);

      final userResp = futures[0];
      final streamResp = futures[1];
      if (userResp.statusCode != 200 && streamResp.statusCode != 200) {
        return null;
      }

      String? resolvedId = broadcasterId;
      String displayName = lower;
      String? avatarUrl;

      if (userResp.statusCode == 200) {
        final users =
            (jsonDecode(userResp.body) as Map<String, dynamic>)['data']
                as List<dynamic>?;
        if (users != null && users.isNotEmpty && users.first is Map) {
          final u = users.first as Map<String, dynamic>;
          resolvedId = u['id']?.toString() ?? resolvedId;
          displayName = u['display_name']?.toString() ?? displayName;
          avatarUrl = u['profile_image_url']?.toString();
        }
      }

      var isLive = false;
      var viewerCount = 0;
      DateTime? startedAt;
      var title = '';
      var categoryName = '';

      if (streamResp.statusCode == 200) {
        final streams =
            (jsonDecode(streamResp.body) as Map<String, dynamic>)['data']
                as List<dynamic>?;
        if (streams != null && streams.isNotEmpty && streams.first is Map) {
          final s = streams.first as Map<String, dynamic>;
          isLive = (s['type']?.toString() ?? 'live') == 'live';
          viewerCount = (s['viewer_count'] as num?)?.toInt() ?? 0;
          startedAt = DateTime.tryParse(s['started_at']?.toString() ?? '');
          title = s['title']?.toString() ?? '';
          categoryName = s['game_name']?.toString() ?? '';
          resolvedId ??= s['user_id']?.toString();
          final sName = s['user_name']?.toString();
          if (sName != null && sName.isNotEmpty) displayName = sName;
        }
      }

      // If offline or missing title/category, query Helix Get Channels.
      if ((!isLive || title.isEmpty) &&
          resolvedId != null &&
          resolvedId.isNotEmpty) {
        final chResp = await _http
            .get(
              Uri.parse(
                'https://api.twitch.tv/helix/channels?broadcaster_id=$resolvedId',
              ),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8));
        if (chResp.statusCode == 200) {
          final channels =
              (jsonDecode(chResp.body) as Map<String, dynamic>)['data']
                  as List<dynamic>?;
          if (channels != null &&
              channels.isNotEmpty &&
              channels.first is Map) {
            final c = channels.first as Map<String, dynamic>;
            if (title.isEmpty) title = c['title']?.toString() ?? '';
            if (categoryName.isEmpty) {
              categoryName = c['game_name']?.toString() ?? '';
            }
          }
        }
      }

      return ChannelStreamInfo(
        login: lower,
        displayName: displayName,
        broadcasterId: resolvedId,
        avatarUrl: avatarUrl,
        isLive: isLive,
        viewerCount: viewerCount,
        startedAt: startedAt,
        title: title,
        categoryName: categoryName,
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ChannelStreamInfo?> _fetchStreamInfoPublicGql(String lower) async {
    try {
      final resp = await _http
          .post(
            Uri.parse('https://gql.twitch.tv/gql'),
            headers: const <String, String>{
              'Client-Id': 'kimne78kx3ncx6brgo4mv6wki5h1ko',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'query':
                  r'query($login:String!){user(login:$login){id login displayName profileImageURL(width:70) stream{viewersCount createdAt game{name}} broadcastSettings{title game{name}}}}',
              'variables': <String, Object?>{'login': lower},
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final root = jsonDecode(resp.body) as Map<String, dynamic>;
      final user =
          (root['data'] as Map<String, dynamic>?)?['user']
              as Map<String, dynamic>?;
      if (user == null) return null;

      final stream = user['stream'] as Map<String, dynamic>?;
      final broadcast = user['broadcastSettings'] as Map<String, dynamic>?;
      final streamGame =
          (stream?['game'] as Map<String, dynamic>?)?['name']?.toString();
      final broadcastGame =
          (broadcast?['game'] as Map<String, dynamic>?)?['name']?.toString();

      return ChannelStreamInfo(
        login: lower,
        displayName: user['displayName']?.toString() ?? lower,
        broadcasterId: user['id']?.toString(),
        avatarUrl: user['profileImageURL']?.toString(),
        isLive: stream != null,
        viewerCount: (stream?['viewersCount'] as num?)?.toInt() ?? 0,
        startedAt: DateTime.tryParse(stream?['createdAt']?.toString() ?? ''),
        title: broadcast?['title']?.toString() ?? '',
        categoryName: streamGame ?? broadcastGame ?? '',
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Experimental GQL channel points lookup behind
  /// [EchoChatFeatureFlags.enableExperimentalGqlChannelPoints].
  /// Returns `null` when disabled or rejected by Twitch GQL so the UI hides
  /// the points chip gracefully.
  Future<ChannelPointsState?> fetchExperimentalChannelPoints({
    required String channelLogin,
    required AuthAccount account,
  }) async {
    if (!EchoChatFeatureFlags.enableExperimentalGqlChannelPoints) return null;
    try {
      final resp = await _http
          .post(
            Uri.parse('https://gql.twitch.tv/gql'),
            headers: <String, String>{
              'Client-Id': account.clientId,
              'Authorization': 'OAuth ${account.accessToken}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'operationName': 'ChannelPointsContext',
              'variables': <String, Object?>{'channelLogin': channelLogin},
              'extensions': const <String, Object?>{
                'persistedQuery': <String, Object?>{
                  'version': 1,
                  'sha256Hash':
                      '1530a003a7d374b0380b79db0be0534f30ff46e61cffa2bc0e2468a909fbc024',
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      final root = jsonDecode(resp.body) as Map<String, dynamic>;
      final data = root['data'] as Map<String, dynamic>?;
      final community = data?['community'] as Map<String, dynamic>?;
      final channel = community?['channel'] as Map<String, dynamic>?;
      final self = channel?['self'] as Map<String, dynamic>?;
      final points = self?['communityPoints'] as Map<String, dynamic>?;
      final balance = (points?['balance'] as num?)?.toInt();
      if (balance == null) return null;
      final claim = points?['availableClaim'] as Map<String, dynamic>?;
      return ChannelPointsState(
        balance: balance,
        availableClaimId: claim?['id']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, String> _headers(AuthAccount account) {
    final active = _currentAccountProvider?.call() ?? account;
    return <String, String>{
      'Authorization': 'Bearer ${active.accessToken}',
      'Client-Id': active.clientId.isNotEmpty
          ? active.clientId
          : account.clientId,
      'Content-Type': 'application/json',
    };
  }

  /// Fetches a Twitch user profile (uses Helix when logged in, IVR public API otherwise).
  Future<TwitchUserProfile?> fetchUserProfile({
    required String login,
    String? channelLogin,
    AuthAccount? account,
  }) async {
    final lower = login.trim().toLowerCase();
    if (lower.isEmpty) return null;

    if (account != null && account.clientId.isNotEmpty) {
      try {
        final resp = await _http
            .get(
              Uri.parse('https://api.twitch.tv/helix/users?login=$lower'),
              headers: _headers(account),
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200) {
          final data =
              (jsonDecode(resp.body) as Map<String, dynamic>)['data']
                  as List<dynamic>?;
          if (data != null && data.isNotEmpty) {
            final u = data.first as Map<String, dynamic>;
            return TwitchUserProfile(
              id: u['id']?.toString() ?? '',
              login: u['login']?.toString() ?? lower,
              displayName: u['display_name']?.toString() ?? login,
              profileImageUrl: u['profile_image_url']?.toString(),
              description: u['description']?.toString(),
              createdAt: DateTime.tryParse(u['created_at']?.toString() ?? ''),
              broadcasterType: u['broadcaster_type']?.toString(),
            );
          }
        }
      } catch (_) {}
    }

    // Anonymous fallback via IVR public Twitch user endpoint.
    try {
      final resp = await _http
          .get(
            Uri.parse('https://api.ivr.fi/v2/twitch/user?login=$lower'),
            headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list = jsonDecode(resp.body);
        if (list is List && list.isNotEmpty && list.first is Map) {
          final u = list.first as Map<String, dynamic>;
          DateTime? followedAt;
          int? subMonths;
          if (channelLogin != null && channelLogin.isNotEmpty) {
            final sub = await _fetchIvrSubAge(lower, channelLogin);
            followedAt = sub.followedAt;
            subMonths = sub.subMonths;
          }
          return TwitchUserProfile(
            id: u['id']?.toString() ?? '',
            login: u['login']?.toString() ?? lower,
            displayName: u['displayName']?.toString() ?? login,
            profileImageUrl: u['logo']?.toString(),
            description: u['bio']?.toString(),
            createdAt: DateTime.tryParse(u['createdAt']?.toString() ?? ''),
            broadcasterType: (u['roles'] as Map<String, dynamic>?)?['isPartner'] ==
                    true
                ? 'partner'
                : ((u['roles'] as Map<String, dynamic>?)?['isAffiliate'] == true
                      ? 'affiliate'
                      : null),
            followedAt: followedAt,
            isFollowing: followedAt != null,
            subMonths: subMonths,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<({DateTime? followedAt, int? subMonths})> _fetchIvrSubAge(
    String userLogin,
    String channelLogin,
  ) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://api.ivr.fi/v2/twitch/subage/$userLogin/$channelLogin',
            ),
            headers: const <String, String>{'User-Agent': 'EchoChat/0.1'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) {
        return (followedAt: null, subMonths: null);
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final followedAt = DateTime.tryParse(
        data['followedAt']?.toString() ?? '',
      );
      final cumulative = data['cumulative'] as Map<String, dynamic>?;
      final months = (cumulative?['months'] as num?)?.toInt();
      return (followedAt: followedAt, subMonths: months);
    } catch (_) {
      return (followedAt: null, subMonths: null);
    }
  }

  /// Deletes a single chat message via Helix Moderation API.
  Future<({bool ok, String message})> deleteMessage({
    required AuthAccount account,
    required String broadcasterId,
    required String messageId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/chat',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
          'message_id': messageId,
        },
      );
      final resp = await _http
          .delete(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: 'Message deleted');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: 'Delete failed: $e');
    }
  }

  /// Returns true when Twitch Helix rejects a ban/timeout because the target
  /// is a channel moderator or the broadcaster.
  static bool isCannotBanModOrBroadcasterError(String rawMessage) {
    final lower = rawMessage.toLowerCase();
    return lower.contains('may not be banned') ||
        lower.contains('may not be timed out') ||
        lower.contains('cannot be banned');
  }

  /// Maps raw Twitch Helix moderation error text to a friendly localized
  /// message when a known error pattern matches.
  static String friendlyModError(String rawMessage, AppLocalizations l10n) {
    if (isCannotBanModOrBroadcasterError(rawMessage)) {
      return l10n.modCannotBanModOrBroadcaster;
    }
    return rawMessage;
  }

  /// Bans or times out a user via Helix Moderation API.
  /// If [durationSeconds] is null, performs a permanent ban.
  Future<({bool ok, String message})> banOrTimeoutUser({
    required AuthAccount account,
    required String broadcasterId,
    required String targetUserId,
    int? durationSeconds,
    String reason = '',
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/bans',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
        },
      );
      final payload = <String, Object?>{
        'data': <String, Object?>{
          'user_id': targetUserId,
          if (durationSeconds != null && durationSeconds > 0)
            'duration': durationSeconds,
          if (reason.isNotEmpty) 'reason': reason,
        },
      };
      final resp = await _http
          .post(uri, headers: _headers(account), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return (
          ok: true,
          message: durationSeconds == null
              ? 'User banned'
              : 'Timed out for ${durationSeconds}s',
        );
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: 'Mod action failed: $e');
    }
  }

  /// Unbans or removes a timeout for [targetUserId] via Helix Moderation API.
  Future<({bool ok, String message})> unbanUser({
    required AuthAccount account,
    required String broadcasterId,
    required String targetUserId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/bans',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
          'user_id': targetUserId,
        },
      );
      final resp = await _http
          .delete(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: 'User unbanned / untimed out');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: 'Unban failed: $e');
    }
  }

  /// Approves (`allow: true`) or denies (`allow: false`) a held AutoMod message.
  Future<({bool ok, String message})> manageAutoModMessage({
    required AuthAccount account,
    required String msgId,
    required bool allow,
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse('https://api.twitch.tv/helix/moderation/automod/message'),
            headers: _headers(account),
            body: jsonEncode(<String, String>{
              'user_id': account.userId,
              'msg_id': msgId,
              'action': allow ? 'ALLOW' : 'DENY',
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (
          ok: true,
          message: allow ? 'AutoMod message approved' : 'AutoMod message denied',
        );
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: 'AutoMod action failed: $e');
    }
  }

  /// Resolves a Twitch login to a numeric user ID via Helix `GET /helix/users`.
  Future<String?> resolveUserId({
    required String login,
    required AuthAccount account,
  }) async {
    final clean = login.trim().toLowerCase().replaceFirst('@', '');
    if (clean.isEmpty) return null;
    try {
      final resp = await _http
          .get(
            Uri.https('api.twitch.tv', '/helix/users', <String, String>{
              'login': clean,
            }),
            headers: _headers(account),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final data =
          (jsonDecode(resp.body) as Map<String, dynamic>)['data']
              as List<dynamic>?;
      if (data == null || data.isEmpty || data.first is! Map) return null;
      return (data.first as Map<String, dynamic>)['id']?.toString();
    } catch (_) {
      return null;
    }
  }

  /// Clears all messages in a chat room via Helix `DELETE /helix/moderation/chat`.
  Future<({bool ok, String message})> clearChat({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/chat',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
        },
      );
      final resp = await _http
          .delete(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) return (ok: true, message: 'Chat cleared');
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Updates chat room settings (slow, followers, subscribers, emote-only, unique).
  Future<({bool ok, String message})> updateChatSettings({
    required AuthAccount account,
    required String broadcasterId,
    required Map<String, Object?> settings,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/chat/settings',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
        },
      );
      final resp = await _http
          .patch(uri, headers: _headers(account), body: jsonEncode(settings))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return (ok: true, message: 'Chat settings updated');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Adds or removes a channel VIP.
  Future<({bool ok, String message})> manageVip({
    required AuthAccount account,
    required String broadcasterId,
    required String targetUserId,
    required bool add,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/channels/vips',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'user_id': targetUserId,
        },
      );
      final resp = add
          ? await _http
                .post(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8))
          : await _http
                .delete(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: add ? 'VIP added' : 'VIP removed');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Adds or removes a channel moderator.
  Future<({bool ok, String message})> manageModerator({
    required AuthAccount account,
    required String broadcasterId,
    required String targetUserId,
    required bool add,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/moderators',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'user_id': targetUserId,
        },
      );
      final resp = add
          ? await _http
                .post(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8))
          : await _http
                .delete(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (
          ok: true,
          message: add ? 'Moderator added' : 'Moderator removed',
        );
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Starts a raid to [toBroadcasterId].
  Future<({bool ok, String message})> startRaid({
    required AuthAccount account,
    required String fromBroadcasterId,
    required String toBroadcasterId,
  }) async {
    try {
      final uri = Uri.https('api.twitch.tv', '/helix/raids', <String, String>{
        'from_broadcaster_id': fromBroadcasterId,
        'to_broadcaster_id': toBroadcasterId,
      });
      final resp = await _http
          .post(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) return (ok: true, message: 'Raid started');
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Cancels an active raid.
  Future<({bool ok, String message})> cancelRaid({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    try {
      final uri = Uri.https('api.twitch.tv', '/helix/raids', <String, String>{
        'broadcaster_id': broadcasterId,
      });
      final resp = await _http
          .delete(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) return (ok: true, message: 'Raid cancelled');
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Sends a chat announcement via Helix `POST /helix/chat/announcements`.
  Future<({bool ok, String message})> sendAnnouncement({
    required AuthAccount account,
    required String broadcasterId,
    required String message,
    String color = 'primary',
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/chat/announcements',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
        },
      );
      final resp = await _http
          .post(
            uri,
            headers: _headers(account),
            body: jsonEncode(<String, String>{
              'message': message,
              'color': color,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: 'Announcement sent');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Sends a shoutout via Helix `POST /helix/chat/shoutouts`.
  Future<({bool ok, String message})> sendShoutout({
    required AuthAccount account,
    required String fromBroadcasterId,
    required String toBroadcasterId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/chat/shoutouts',
        <String, String>{
          'from_broadcaster_id': fromBroadcasterId,
          'to_broadcaster_id': toBroadcasterId,
          'moderator_id': account.userId,
        },
      );
      final resp = await _http
          .post(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) return (ok: true, message: 'Shoutout sent');
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Creates a stream marker via Helix `POST /helix/streams/markers`.
  Future<({bool ok, String message})> createStreamMarker({
    required AuthAccount account,
    required String broadcasterId,
    String description = '',
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse('https://api.twitch.tv/helix/streams/markers'),
            headers: _headers(account),
            body: jsonEncode(<String, String>{
              'user_id': broadcasterId,
              if (description.isNotEmpty) 'description': description,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return (ok: true, message: 'Stream marker created');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Blocks or unblocks a Twitch user via Helix `PUT/DELETE /helix/users/blocks`.
  Future<({bool ok, String message})> manageBlockUser({
    required AuthAccount account,
    required String targetUserId,
    required bool block,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/users/blocks',
        <String, String>{'target_user_id': targetUserId},
      );
      final resp = block
          ? await _http
                .put(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8))
          : await _http
                .delete(uri, headers: _headers(account))
                .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: block ? 'User blocked' : 'User unblocked');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Fetches channel Blocked Terms via Helix `GET /helix/moderation/blocked_terms`
  /// (requires broadcaster/moderator + `moderator:manage:blocked_terms`).
  Future<({bool ok, List<({String id, String text})> terms, String message})>
  fetchBlockedTerms({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/blocked_terms',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
          'first': '100',
        },
      );
      final resp = await _http
          .get(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        return (
          ok: false,
          terms: const <({String id, String text})>[],
          message: _extractError(resp),
        );
      }
      final data =
          (jsonDecode(resp.body) as Map<String, dynamic>)['data']
              as List<dynamic>? ??
          const <dynamic>[];
      final out = <({String id, String text})>[];
      for (final item in data) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id']?.toString() ?? '';
        final text = item['text']?.toString() ?? '';
        if (id.isNotEmpty && text.isNotEmpty) {
          out.add((id: id, text: text));
        }
      }
      return (ok: true, terms: out, message: 'Synced ${out.length} terms');
    } catch (e) {
      return (
        ok: false,
        terms: const <({String id, String text})>[],
        message: '$e',
      );
    }
  }

  /// Adds a Blocked Term to a channel via Helix `POST /helix/moderation/blocked_terms`.
  Future<({bool ok, String? termId, String message})> addBlockedTerm({
    required AuthAccount account,
    required String broadcasterId,
    required String text,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/blocked_terms',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
        },
      );
      final resp = await _http
          .post(
            uri,
            headers: _headers(account),
            body: jsonEncode(<String, String>{'text': text}),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data =
            (jsonDecode(resp.body) as Map<String, dynamic>)['data']
                as List<dynamic>?;
        final termId = (data != null && data.isNotEmpty && data.first is Map)
            ? (data.first as Map<String, dynamic>)['id']?.toString()
            : null;
        return (ok: true, termId: termId, message: 'Blocked term added');
      }
      return (ok: false, termId: null, message: _extractError(resp));
    } catch (e) {
      return (ok: false, termId: null, message: '$e');
    }
  }

  /// Removes a Blocked Term via Helix `DELETE /helix/moderation/blocked_terms`.
  Future<({bool ok, String message})> removeBlockedTerm({
    required AuthAccount account,
    required String broadcasterId,
    required String termId,
  }) async {
    try {
      final uri = Uri.https(
        'api.twitch.tv',
        '/helix/moderation/blocked_terms',
        <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
          'id': termId,
        },
      );
      final resp = await _http
          .delete(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 204) {
        return (ok: true, message: 'Blocked term removed');
      }
      return (ok: false, message: _extractError(resp));
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  /// Fetches the active pinned chat message via Twitch's official Helix API
  /// (`GET /helix/chat/pins`).
  ///
  /// Requires `moderator:manage:chat_messages` or `moderator:read:chat_messages`
  /// and the signed-in user must be the broadcaster or a moderator of the
  /// channel. Returns `null` gracefully for non-mods, missing scopes, or when
  /// no message is pinned.
  Future<TwitchPinnedMessageData?> fetchPinnedMessage({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    if (account.userId.isEmpty ||
        account.clientId.isEmpty ||
        broadcasterId.isEmpty) {
      return null;
    }
    try {
      final uri = Uri.https('api.twitch.tv', '/helix/chat/pins', <String, String>{
        'broadcaster_id': broadcasterId,
        'moderator_id': account.userId,
      });
      final resp = await _http
          .get(uri, headers: _headers(account))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      return parsePinnedMessageResponse(resp.body);
    } catch (_) {
      return null;
    }
  }

  /// Pure parser for `GET /helix/chat/pins` response JSON (exposed for tests).
  static TwitchPinnedMessageData? parsePinnedMessageResponse(String body) {
    try {
      final root = jsonDecode(body) as Map<String, dynamic>;
      final data = root['data'] as List<dynamic>?;
      if (data == null || data.isEmpty || data.first is! Map<String, dynamic>) {
        return null;
      }
      final item = data.first as Map<String, dynamic>;
      final msgObj = item['message'] as Map<String, dynamic>?;
      final text = msgObj?['text']?.toString() ?? '';
      if (text.isEmpty) return null;
      final emoteIds = <String, String>{};
      final fragments = msgObj?['fragments'] as List<dynamic>?;
      if (fragments != null) {
        for (final frag in fragments) {
          if (frag is! Map<String, dynamic>) continue;
          if (frag['type']?.toString() == 'emote') {
            final fragText = frag['text']?.toString() ?? '';
            final emote = frag['emote'] as Map<String, dynamic>?;
            final emoteId = emote?['id']?.toString() ?? '';
            if (fragText.isNotEmpty && emoteId.isNotEmpty) {
              emoteIds[fragText] = emoteId;
            }
          }
        }
      }
      final senderLogin =
          item['sender_user_login']?.toString().toLowerCase() ?? '';
      final senderDisplay = item['sender_user_name']?.toString();
      return TwitchPinnedMessageData(
        messageId: item['message_id']?.toString() ?? '',
        senderUserId: item['sender_user_id']?.toString() ?? '',
        senderLogin: senderLogin,
        senderDisplayName: (senderDisplay != null && senderDisplay.isNotEmpty)
            ? senderDisplay
            : senderLogin,
        text: text,
        pinnedByDisplayName: item['pinned_by_user_name']?.toString(),
        twitchEmoteIdsByText: emoteIds,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches active poll for [broadcasterId] (requires broadcaster/mod scope).
  Future<ChannelPoll?> fetchActivePoll({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://api.twitch.tv/helix/polls?broadcaster_id=$broadcasterId&first=1',
            ),
            headers: _headers(account),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final data =
          (jsonDecode(resp.body) as Map<String, dynamic>)['data']
              as List<dynamic>?;
      if (data == null || data.isEmpty) return null;
      final p = data.first as Map<String, dynamic>;
      final status = p['status']?.toString() ?? '';
      if (status != 'ACTIVE') return null;
      final rawChoices = p['choices'] as List<dynamic>? ?? const <dynamic>[];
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
      return ChannelPoll(
        id: p['id']?.toString() ?? '',
        title: p['title']?.toString() ?? '',
        status: status,
        choices: choices,
        endsAt: DateTime.tryParse(p['ended_at']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches active prediction for [broadcasterId].
  Future<ChannelPrediction?> fetchActivePrediction({
    required AuthAccount account,
    required String broadcasterId,
  }) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://api.twitch.tv/helix/predictions?broadcaster_id=$broadcasterId&first=1',
            ),
            headers: _headers(account),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final data =
          (jsonDecode(resp.body) as Map<String, dynamic>)['data']
              as List<dynamic>?;
      if (data == null || data.isEmpty) return null;
      final p = data.first as Map<String, dynamic>;
      final status = p['status']?.toString() ?? '';
      if (status != 'ACTIVE' && status != 'LOCKED') return null;
      final rawOutcomes = p['outcomes'] as List<dynamic>? ?? const <dynamic>[];
      final outcomes = rawOutcomes
          .whereType<Map<String, dynamic>>()
          .map(
            (o) => PredictionOutcome(
              id: o['id']?.toString() ?? '',
              title: o['title']?.toString() ?? '',
              users: (o['users'] as num?)?.toInt() ?? 0,
              channelPoints: (o['channel_points'] as num?)?.toInt() ?? 0,
              color: o['color']?.toString() ?? 'BLUE',
            ),
          )
          .toList(growable: false);
      return ChannelPrediction(
        id: p['id']?.toString() ?? '',
        title: p['title']?.toString() ?? '',
        status: status,
        outcomes: outcomes,
        winningOutcomeId: p['winning_outcome_id']?.toString(),
        locksAt: DateTime.tryParse(p['locked_at']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches channel chatters via official Helix `GET /helix/chat/chatters`.
  ///
  /// Paginates up to [maxChatters] (1000 per page) with rate-limit friendliness.
  /// Returns `unauthorized: true` on HTTP 401/403 so callers can fall back to
  /// session recent chatters.
  Future<
    ({
      bool ok,
      bool unauthorized,
      int statusCode,
      List<List<HelixChatterRaw>> pages,
      int? total,
      bool truncated,
      String? errorMessage,
    })
  >
  fetchChattersPages({
    required AuthAccount account,
    required String broadcasterId,
    int maxChatters = 5000,
    int pageSize = 1000,
    Duration pageDelay = const Duration(milliseconds: 100),
  }) async {
    final pages = <List<HelixChatterRaw>>[];
    final clampedPageSize = pageSize.clamp(1, 1000);
    String? cursor;
    int? total;
    var collected = 0;
    var truncated = false;
    var pageCount = 0;
    const maxPages = 10;

    try {
      while (pageCount < maxPages && collected < maxChatters) {
        if (pageCount > 0 && pageDelay > Duration.zero) {
          await Future<void>.delayed(pageDelay);
        }
        final params = <String, String>{
          'broadcaster_id': broadcasterId,
          'moderator_id': account.userId,
          'first': '$clampedPageSize',
          if (cursor != null && cursor.isNotEmpty) 'after': cursor,
        };
        final uri = Uri.https('api.twitch.tv', '/helix/chat/chatters', params);
        final resp = await _http
            .get(uri, headers: _headers(account))
            .timeout(const Duration(seconds: 10));

        if (resp.statusCode == 401 || resp.statusCode == 403) {
          return (
            ok: false,
            unauthorized: true,
            statusCode: resp.statusCode,
            pages: const <List<HelixChatterRaw>>[],
            total: null,
            truncated: false,
            errorMessage: _extractError(resp),
          );
        }
        if (resp.statusCode != 200) {
          return (
            ok: false,
            unauthorized: false,
            statusCode: resp.statusCode,
            pages: pages,
            total: total,
            truncated: truncated,
            errorMessage: _extractError(resp),
          );
        }

        final root = jsonDecode(resp.body) as Map<String, dynamic>;
        total ??= (root['total'] as num?)?.toInt();
        final data = root['data'] as List<dynamic>? ?? const <dynamic>[];
        final page = <HelixChatterRaw>[];
        for (final item in data) {
          if (item is! Map<String, dynamic>) continue;
          final login = item['user_login']?.toString() ?? '';
          if (login.isEmpty) continue;
          page.add(
            HelixChatterRaw(
              userId: item['user_id']?.toString() ?? '',
              userLogin: login,
              userName: item['user_name']?.toString() ?? login,
            ),
          );
        }
        pages.add(page);
        collected += page.length;
        pageCount++;

        final pagination = root['pagination'] as Map<String, dynamic>?;
        final nextCursor = pagination?['cursor']?.toString();
        if (nextCursor == null || nextCursor.isEmpty || page.isEmpty) {
          break;
        }
        if (collected >= maxChatters || pageCount >= maxPages) {
          truncated = true;
          break;
        }

        // Respect Twitch Helix rate-limit headers if remaining quota is low.
        final remaining = int.tryParse(
          resp.headers['ratelimit-remaining'] ?? '',
        );
        if (remaining != null && remaining <= 5) {
          truncated = true;
          break;
        }
        cursor = nextCursor;
      }

      return (
        ok: true,
        unauthorized: false,
        statusCode: 200,
        pages: pages,
        total: total,
        truncated: truncated,
        errorMessage: null,
      );
    } catch (e) {
      return (
        ok: false,
        unauthorized: false,
        statusCode: 0,
        pages: pages,
        total: total,
        truncated: truncated,
        errorMessage: '$e',
      );
    }
  }

  /// Fetches channel moderator user IDs via Helix `GET /helix/moderation/moderators`.
  /// Requires broadcaster token with `moderation:read` or `channel:manage:moderators`.
  Future<Set<String>> fetchModeratorIds({
    required AuthAccount account,
    required String broadcasterId,
    int maxPages = 5,
  }) async {
    return _fetchRoleUserIds(
      path: '/helix/moderation/moderators',
      account: account,
      broadcasterId: broadcasterId,
      maxPages: maxPages,
    );
  }

  /// Fetches channel VIP user IDs via Helix `GET /helix/channels/vips`.
  /// Requires broadcaster token with `channel:read:vips` or `channel:manage:vips`.
  Future<Set<String>> fetchVipIds({
    required AuthAccount account,
    required String broadcasterId,
    int maxPages = 5,
  }) async {
    return _fetchRoleUserIds(
      path: '/helix/channels/vips',
      account: account,
      broadcasterId: broadcasterId,
      maxPages: maxPages,
    );
  }

  Future<Set<String>> _fetchRoleUserIds({
    required String path,
    required AuthAccount account,
    required String broadcasterId,
    int maxPages = 5,
  }) async {
    final ids = <String>{};
    String? cursor;
    var page = 0;
    try {
      while (page < maxPages) {
        final params = <String, String>{
          'broadcaster_id': broadcasterId,
          'first': '100',
          if (cursor != null && cursor.isNotEmpty) 'after': cursor,
        };
        final uri = Uri.https('api.twitch.tv', path, params);
        final resp = await _http
            .get(uri, headers: _headers(account))
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode != 200) break;
        final root = jsonDecode(resp.body) as Map<String, dynamic>;
        final data = root['data'] as List<dynamic>? ?? const <dynamic>[];
        for (final item in data) {
          if (item is! Map<String, dynamic>) continue;
          final uid = item['user_id']?.toString() ?? '';
          if (uid.isNotEmpty) ids.add(uid);
        }
        final pagination = root['pagination'] as Map<String, dynamic>?;
        final nextCursor = pagination?['cursor']?.toString();
        if (nextCursor == null || nextCursor.isEmpty || data.isEmpty) break;
        cursor = nextCursor;
        page++;
      }
    } catch (_) {}
    return ids;
  }

  /// High-level loader for the Chatter List panel with automatic fallback to
  /// session recent chatters when Helix is unavailable, unauthorized, or on Kick.
  ///
  /// Deduplicates concurrent in-flight requests per channel/account and serves
  /// a short-lived cache (15s) unless [forceRefresh] is true.
  Future<ChatterListSnapshot> fetchChatterListSnapshot({
    required ChatPlatform platform,
    required String channelLogin,
    required RecentChattersIndex recentIndex,
    String? broadcasterId,
    AuthAccount? account,
    int maxChatters = 5000,
    Duration pageDelay = const Duration(milliseconds: 100),
    bool forceRefresh = false,
  }) {
    final normalizedChannel = channelLogin.trim().toLowerCase();
    final canReadChatters =
        account != null &&
        (account.scopes.isEmpty ||
            account.hasScope('moderator:read:chatters'));
    final cacheKey =
        '${platform.name}:$normalizedChannel:${account?.userId ?? ''}:$canReadChatters';

    final existingInFlight = _inFlightChatters[cacheKey];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    if (!forceRefresh) {
      final cached = _chatterListCache[cacheKey];
      if (cached != null &&
          DateTime.now().difference(cached.cachedAt) < _chatterCacheTtl) {
        if (cached.snapshot.source == ChatterListSource.recentFallback) {
          // Return latest recent-chatter entries while keeping the original
          // fetch timestamp so "Updated at" only changes when a fetch runs.
          return Future<ChatterListSnapshot>.value(
            ChatterListSnapshot(
              entries: recentIndex.snapshotEntries(),
              source: cached.snapshot.source,
              updatedAt: cached.snapshot.updatedAt,
              fallbackReason: cached.snapshot.fallbackReason,
              totalReported: cached.snapshot.totalReported,
              truncated: cached.snapshot.truncated,
              errorMessage: cached.snapshot.errorMessage,
            ),
          );
        }
        return Future<ChatterListSnapshot>.value(cached.snapshot);
      }
    }

    final future = _fetchChatterListSnapshotUncached(
      platform: platform,
      channelLogin: channelLogin,
      recentIndex: recentIndex,
      broadcasterId: broadcasterId,
      account: account,
      maxChatters: maxChatters,
      pageDelay: pageDelay,
    );
    _inFlightChatters[cacheKey] = future;
    return future.then(
      (snap) {
        if (identical(_inFlightChatters[cacheKey], future)) {
          _inFlightChatters.remove(cacheKey);
        }
        if (snap.fallbackReason != ChatterFallbackReason.error) {
          _chatterListCache[cacheKey] = (
            snapshot: snap,
            cachedAt: DateTime.now(),
          );
        }
        return snap;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_inFlightChatters[cacheKey], future)) {
          _inFlightChatters.remove(cacheKey);
        }
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  Future<ChatterListSnapshot> _fetchChatterListSnapshotUncached({
    required ChatPlatform platform,
    required String channelLogin,
    required RecentChattersIndex recentIndex,
    String? broadcasterId,
    AuthAccount? account,
    int maxChatters = 5000,
    Duration pageDelay = const Duration(milliseconds: 100),
  }) async {
    final now = DateTime.now();

    ChatterListSnapshot fallback(
      ChatterFallbackReason reason, {
      String? errorMessage,
    }) {
      return ChatterListSnapshot(
        entries: recentIndex.snapshotEntries(),
        source: ChatterListSource.recentFallback,
        fallbackReason: reason,
        updatedAt: now,
        errorMessage: errorMessage,
      );
    }

    if (platform == ChatPlatform.kick) {
      return fallback(ChatterFallbackReason.kickPlatform);
    }
    if (account == null || account.userId.isEmpty) {
      return fallback(ChatterFallbackReason.notSignedIn);
    }
    if (account.scopes.isNotEmpty &&
        !account.hasScope('moderator:read:chatters')) {
      return fallback(ChatterFallbackReason.missingScope);
    }

    var resolvedBroadcasterId = broadcasterId;
    if (resolvedBroadcasterId == null || resolvedBroadcasterId.isEmpty) {
      resolvedBroadcasterId = await resolveUserId(
        login: channelLogin,
        account: account,
      );
    }
    if (resolvedBroadcasterId == null || resolvedBroadcasterId.isEmpty) {
      return fallback(
        ChatterFallbackReason.error,
        errorMessage: 'Could not resolve channel ID.',
      );
    }

    final res = await fetchChattersPages(
      account: account,
      broadcasterId: resolvedBroadcasterId,
      maxChatters: maxChatters,
      pageDelay: pageDelay,
    );

    if (res.unauthorized) {
      return fallback(ChatterFallbackReason.notModerator);
    }
    if (!res.ok) {
      return fallback(
        ChatterFallbackReason.error,
        errorMessage: res.errorMessage,
      );
    }

    // Fetch moderator & VIP lists only when the signed-in user is the broadcaster
    // and holds the relevant scopes (Helix restricts these endpoints to broadcaster).
    var modIds = const <String>{};
    var vipIds = const <String>{};
    final isBroadcaster = account.userId == resolvedBroadcasterId;
    if (isBroadcaster) {
      final canReadMods =
          account.scopes.isEmpty ||
          account.hasScope('moderation:read') ||
          account.hasScope('channel:manage:moderators');
      final canReadVips =
          account.scopes.isEmpty ||
          account.hasScope('channel:read:vips') ||
          account.hasScope('channel:manage:vips');

      final roleFutures = <Future<Set<String>>>[
        canReadMods
            ? fetchModeratorIds(
                account: account,
                broadcasterId: resolvedBroadcasterId,
              )
            : Future<Set<String>>.value(const <String>{}),
        canReadVips
            ? fetchVipIds(
                account: account,
                broadcasterId: resolvedBroadcasterId,
              )
            : Future<Set<String>>.value(const <String>{}),
      ];
      final roleResults = await Future.wait<Set<String>>(roleFutures);
      modIds = roleResults[0];
      vipIds = roleResults[1];
    }

    final merged = mergeHelixChattersPages(
      pages: res.pages,
      channelLogin: channelLogin,
      broadcasterId: resolvedBroadcasterId,
      moderatorIds: modIds,
      vipIds: vipIds,
      recentIndex: recentIndex,
      maxEntries: maxChatters,
    );

    return ChatterListSnapshot(
      entries: merged,
      source: ChatterListSource.helix,
      updatedAt: DateTime.now(),
      totalReported: res.total,
      truncated: res.truncated,
    );
  }

  String _extractError(http.Response resp) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final msg = body['message']?.toString();
      if (msg != null && msg.isNotEmpty) return '$msg (${resp.statusCode})';
    } catch (_) {}
    return 'HTTP ${resp.statusCode}';
  }

  void dispose() {
    _http.close();
  }
}

/// Transparently injects the latest OAuth token from [currentAccountProvider]
/// on Bearer-authenticated Twitch Helix requests, intercepts token-related HTTP
/// 401 responses (ignoring permission/broadcaster-mismatch 401s), triggers ONE
/// single-flight refresh via [onUnauthorized], and retries once.
class _AutoRefreshHttpClient extends http.BaseClient {
  _AutoRefreshHttpClient(
    this._inner, {
    this.currentAccountProvider,
    this.onUnauthorized,
  });

  final http.Client _inner;
  final AuthAccount? Function()? currentAccountProvider;
  final Future<AuthAccount?> Function(String? failedAccessToken)?
  onUnauthorized;

  /// Returns true when a Helix 401 body indicates a permission, scope, or
  /// broadcaster/moderator mismatch rather than an expired/invalid token.
  static bool isPermissionOrScope401(String body) {
    if (body.isEmpty) return false;
    final lower = body.toLowerCase();
    return lower.contains('must match') ||
        lower.contains('missing scope') ||
        lower.contains('not a moderator') ||
        lower.contains('broadcaster_id') ||
        lower.contains('moderator_id') ||
        lower.contains('insufficient') ||
        lower.contains('forbidden');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final authHeader = request.headers['Authorization'];
    final isBearer = authHeader != null && authHeader.startsWith('Bearer ');
    final isHelixHost = request.url.host == 'api.twitch.tv';

    String? sentToken;
    if (isBearer) {
      if (isHelixHost) {
        final latest = currentAccountProvider?.call();
        if (latest != null && latest.accessToken.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer ${latest.accessToken}';
          if (latest.clientId.isNotEmpty) {
            request.headers['Client-Id'] = latest.clientId;
          }
        }
      }
      final effectiveHeader = request.headers['Authorization'] ?? '';
      if (effectiveHeader.startsWith('Bearer ')) {
        sentToken = effectiveHeader.substring('Bearer '.length).trim();
      }
    }

    Uint8List? bodyBytes;
    if (isBearer && request is http.Request) {
      bodyBytes = request.bodyBytes;
    }

    final response = await _inner.send(request);
    if (response.statusCode != 401 || !isBearer || onUnauthorized == null) {
      return response;
    }

    // Buffer the 401 response body so we can inspect whether it's a permission
    // mismatch (e.g. /helix/polls for another broadcaster) vs expired token,
    // while still returning a readable stream to callers if we don't retry.
    final respBytes = await response.stream.toBytes();
    final respText = utf8.decode(respBytes, allowMalformed: true);
    if (isPermissionOrScope401(respText)) {
      return http.StreamedResponse(
        Stream<List<int>>.value(respBytes),
        response.statusCode,
        contentLength: respBytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }

    final refreshed = await onUnauthorized!(sentToken);
    if (refreshed == null || refreshed.accessToken.isEmpty) {
      return http.StreamedResponse(
        Stream<List<int>>.value(respBytes),
        response.statusCode,
        contentLength: respBytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }

    final retry = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..headers['Authorization'] = 'Bearer ${refreshed.accessToken}';
    if (refreshed.clientId.isNotEmpty) {
      retry.headers['Client-Id'] = refreshed.clientId;
    }
    if (bodyBytes != null) {
      retry.bodyBytes = bodyBytes;
    }
    return _inner.send(retry);
  }

  @override
  void close() => _inner.close();
}
