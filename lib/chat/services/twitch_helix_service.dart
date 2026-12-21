import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/storage/app_storage.dart';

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

/// Twitch Helix REST client for user profiles, moderation actions
/// (timeout, ban, delete), polls, and predictions.
class TwitchHelixService {
  TwitchHelixService({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  Map<String, String> _headers(AuthAccount account) => <String, String>{
    'Authorization': 'Bearer ${account.accessToken}',
    'Client-Id': account.clientId,
    'Content-Type': 'application/json',
  };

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
            headers: const <String, String>{'User-Agent': 'RippleChat/0.1'},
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
            headers: const <String, String>{'User-Agent': 'RippleChat/0.1'},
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
