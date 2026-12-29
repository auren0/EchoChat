import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../irc/irc_parser.dart';
import 'badge.dart';
import 'emote.dart';

enum ChatPlatform { twitch, kick }

/// How a chat message was removed by moderation.
enum MessageRemovalKind {
  none,

  /// Single message deleted by a moderator (Twitch CLEARMSG / Kick delete).
  deleted,

  /// Author was timed out (Twitch CLEARCHAT with ban-duration).
  timedOut,

  /// Author was permanently banned (Twitch CLEARCHAT without ban-duration / Kick ban).
  banned,
}

/// 7TV username paint styling (linear/radial gradient + drop shadows).
@immutable
class SevenTvPaint {
  const SevenTvPaint({
    required this.id,
    required this.name,
    required this.colors,
    required this.stops,
    this.angleDeg = 90,
    this.isRadial = false,
    this.shadows = const <Shadow>[],
  });

  final String id;
  final String name;
  final List<Color> colors;
  final List<double> stops;
  final double angleDeg;
  final bool isRadial;
  final List<Shadow> shadows;

  Shader createShader(Rect bounds) {
    if (colors.length < 2) {
      final c = colors.isEmpty ? Colors.white : colors.first;
      return LinearGradient(colors: <Color>[c, c]).createShader(bounds);
    }
    if (isRadial) {
      return RadialGradient(
        colors: colors,
        stops: stops.length == colors.length ? stops : null,
      ).createShader(bounds);
    }
    return LinearGradient(
      colors: colors,
      stops: stops.length == colors.length ? stops : null,
      transform: GradientRotation((angleDeg - 90) * math.pi / 180.0),
    ).createShader(bounds);
  }
}

/// Pre-tokenized segment of a [ChatMessage] so `build()` does zero parsing.
sealed class MessageSegment {
  const MessageSegment();
}

final class TextSegment extends MessageSegment {
  const TextSegment(this.text);
  final String text;
}

final class MentionSegment extends MessageSegment {
  const MentionSegment(this.text, {this.isSelf = false});
  final String text;
  final bool isSelf;
}

final class LinkSegment extends MessageSegment {
  const LinkSegment(this.url);
  final String url;
}

final class EmoteSegment extends MessageSegment {
  const EmoteSegment({
    required this.emote,
    this.overlays = const <ChatEmote>[],
    this.effects = EmoteEffects.none,
  });

  final ChatEmote emote;
  final List<ChatEmote> overlays;
  final EmoteEffects effects;
}

@immutable
class ReplyContext {
  const ReplyContext({
    required this.parentMsgId,
    required this.parentUserLogin,
    required this.parentDisplayName,
    required this.parentMsgBody,
  });

  final String parentMsgId;
  final String parentUserLogin;
  final String parentDisplayName;
  final String parentMsgBody;
}

@immutable
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.platform,
    required this.channel,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.rawText,
    required this.segments,
    required this.timestamp,
    this.userColor,
    this.badges = const <ChatBadge>[],
    this.rawBadgeRefs = const <BadgeRef>[],
    this.badgeInfo = const <String, String>{},
    this.paint,
    this.reply,
    this.isAction = false,
    this.isSystem = false,
    this.isDeleted = false,
    this.removalKind = MessageRemovalKind.none,
    this.timeoutDurationSeconds,
    this.isFirstMessage = false,
    this.isHighlight = false,
    this.highlightColor,
    this.isMention = false,
    this.isMod = false,
    this.isSub = false,
    this.subMonths,
    this.systemNotice,
  });

  final String id;
  final ChatPlatform platform;
  final String channel;
  final String userId;
  final String username;
  final String displayName;
  final String rawText;
  final List<MessageSegment> segments;
  final DateTime timestamp;
  final Color? userColor;
  final List<ChatBadge> badges;
  final List<BadgeRef> rawBadgeRefs;
  final Map<String, String> badgeInfo;
  final SevenTvPaint? paint;
  final ReplyContext? reply;
  final bool isAction;
  final bool isSystem;
  final bool isDeleted;
  final MessageRemovalKind removalKind;
  final int? timeoutDurationSeconds;
  final bool isFirstMessage;
  final bool isHighlight;
  final Color? highlightColor;
  final bool isMention;
  final bool isMod;
  final bool isSub;
  final int? subMonths;
  final String? systemNotice;

  /// Effective removal reason, preserving backwards compatibility when only
  /// [isDeleted] is set.
  MessageRemovalKind get effectiveRemovalKind {
    if (removalKind != MessageRemovalKind.none) return removalKind;
    return isDeleted ? MessageRemovalKind.deleted : MessageRemovalKind.none;
  }

  ChatMessage copyWith({
    bool? isDeleted,
    MessageRemovalKind? removalKind,
    int? timeoutDurationSeconds,
    SevenTvPaint? paint,
    List<ChatBadge>? badges,
    List<MessageSegment>? segments,
    String? rawText,
    bool? isHighlight,
    Color? highlightColor,
    bool? isMention,
  }) {
    return ChatMessage(
      id: id,
      platform: platform,
      channel: channel,
      userId: userId,
      username: username,
      displayName: displayName,
      rawText: rawText ?? this.rawText,
      segments: segments ?? this.segments,
      timestamp: timestamp,
      userColor: userColor,
      badges: badges ?? this.badges,
      rawBadgeRefs: rawBadgeRefs,
      badgeInfo: badgeInfo,
      paint: paint ?? this.paint,
      reply: reply,
      isAction: isAction,
      isSystem: isSystem,
      isDeleted: isDeleted ?? this.isDeleted,
      removalKind: removalKind ?? this.removalKind,
      timeoutDurationSeconds:
          timeoutDurationSeconds ?? this.timeoutDurationSeconds,
      isFirstMessage: isFirstMessage,
      isHighlight: isHighlight ?? this.isHighlight,
      highlightColor: highlightColor ?? this.highlightColor,
      isMention: isMention ?? this.isMention,
      isMod: isMod,
      isSub: isSub,
      subMonths: subMonths,
      systemNotice: systemNotice,
    );
  }
}

@immutable
class PinnedMessage {
  const PinnedMessage({
    required this.id,
    required this.senderLogin,
    required this.senderDisplayName,
    required this.rawText,
    required this.segments,
    this.senderColor,
    this.pinnedBy,
    this.pinnedAt,
  });

  final String id;
  final String senderLogin;
  final String senderDisplayName;
  final String rawText;
  final List<MessageSegment> segments;
  final Color? senderColor;
  final String? pinnedBy;
  final DateTime? pinnedAt;
}
