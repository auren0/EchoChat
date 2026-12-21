import 'package:flutter/foundation.dart';

/// A chat message held by Twitch AutoMod awaiting moderator approval or denial.
@immutable
class AutoModHeldMessage {
  const AutoModHeldMessage({
    required this.messageId,
    required this.broadcasterId,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.text,
    required this.reason,
    required this.heldAt,
    this.category,
    this.level,
  });

  final String messageId;
  final String broadcasterId;
  final String userId;
  final String username;
  final String displayName;
  final String text;
  final String reason;
  final DateTime heldAt;
  final String? category;
  final int? level;
}

/// Entry recorded in the local session moderation log.
@immutable
class ModLogEntry {
  const ModLogEntry({
    required this.id,
    required this.timestamp,
    required this.channel,
    required this.broadcasterId,
    required this.action,
    required this.targetUser,
    required this.ok,
    required this.detail,
    this.targetUserId = '',
    this.durationSeconds,
    this.reason = '',
    this.undone = false,
  });

  final String id;
  final DateTime timestamp;
  final String channel;
  final String broadcasterId;
  final String action; // delete, timeout, ban, unban, automod_allow, automod_deny, command
  final String targetUser;
  final String targetUserId;
  final int? durationSeconds;
  final String reason;
  final bool ok;
  final String detail;
  final bool undone;

  bool get canUndo =>
      ok &&
      !undone &&
      targetUserId.isNotEmpty &&
      (action == 'ban' || action == 'timeout');

  ModLogEntry copyWith({bool? undone}) => ModLogEntry(
    id: id,
    timestamp: timestamp,
    channel: channel,
    broadcasterId: broadcasterId,
    action: action,
    targetUser: targetUser,
    targetUserId: targetUserId,
    durationSeconds: durationSeconds,
    reason: reason,
    ok: ok,
    detail: detail,
    undone: undone ?? this.undone,
  );
}

/// Returns the escalated timeout duration when Shift is held on a timeout button.
int shiftEscalatedTimeout(int baseSeconds) {
  if (baseSeconds <= 60) return 600; // 1m -> 10m
  if (baseSeconds <= 600) return 3600; // 10m -> 1h
  if (baseSeconds <= 3600) return 86400; // 1h -> 24h
  return (baseSeconds * 2).clamp(1, 1209600); // Twitch max 2 weeks
}
