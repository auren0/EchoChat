import 'package:flutter/foundation.dart';

import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../models/chat_message.dart';
import '../models/moderation.dart';
import 'twitch_helix_service.dart';

@immutable
class SlashCommandSpec {
  const SlashCommandSpec({
    required this.name,
    required this.usage,
    required this.description,
    this.requiredScope,
  });

  final String name;
  final String usage;
  final String Function(AppLocalizations l10n) description;
  final String? requiredScope;
}

@immutable
class SlashCommandResult {
  const SlashCommandResult({
    required this.ok,
    required this.chatFeedback,
    this.modLogEntry,
  });

  final bool ok;
  final String chatFeedback;
  final ModLogEntry? modLogEntry;
}

/// Complete Twitch Helix slash-command dispatcher and autocomplete registry.
abstract final class SlashCommandService {
  static final List<SlashCommandSpec> commands = <SlashCommandSpec>[
    SlashCommandSpec(
      name: 'ban',
      usage: '/ban <user> [reason]',
      description: (l) => l.cmdDescBan,
      requiredScope: 'moderator:manage:banned_users',
    ),
    SlashCommandSpec(
      name: 'unban',
      usage: '/unban <user>',
      description: (l) => l.cmdDescUnban,
      requiredScope: 'moderator:manage:banned_users',
    ),
    SlashCommandSpec(
      name: 'timeout',
      usage: '/timeout <user> [duration] [reason]',
      description: (l) => l.cmdDescTimeout,
      requiredScope: 'moderator:manage:banned_users',
    ),
    SlashCommandSpec(
      name: 'untimeout',
      usage: '/untimeout <user>',
      description: (l) => l.cmdDescUntimeout,
      requiredScope: 'moderator:manage:banned_users',
    ),
    SlashCommandSpec(
      name: 'delete',
      usage: '/delete <message-id>',
      description: (l) => l.cmdDescDelete,
      requiredScope: 'moderator:manage:chat_messages',
    ),
    SlashCommandSpec(
      name: 'clear',
      usage: '/clear',
      description: (l) => l.cmdDescClear,
      requiredScope: 'moderator:manage:chat_messages',
    ),
    SlashCommandSpec(
      name: 'slow',
      usage: '/slow [seconds]',
      description: (l) => l.cmdDescSlow,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'slowoff',
      usage: '/slowoff',
      description: (l) => l.cmdDescSlowoff,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'followers',
      usage: '/followers [duration]',
      description: (l) => l.cmdDescFollowers,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'followersoff',
      usage: '/followersoff',
      description: (l) => l.cmdDescFollowersoff,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'subscribers',
      usage: '/subscribers',
      description: (l) => l.cmdDescSubscribers,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'subscribersoff',
      usage: '/subscribersoff',
      description: (l) => l.cmdDescSubscribersoff,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'emoteonly',
      usage: '/emoteonly',
      description: (l) => l.cmdDescEmoteonly,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'emoteonlyoff',
      usage: '/emoteonlyoff',
      description: (l) => l.cmdDescEmoteonlyoff,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'uniquechat',
      usage: '/uniquechat',
      description: (l) => l.cmdDescUniquechat,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'uniquechatoff',
      usage: '/uniquechatoff',
      description: (l) => l.cmdDescUniquechatoff,
      requiredScope: 'moderator:manage:chat_settings',
    ),
    SlashCommandSpec(
      name: 'vip',
      usage: '/vip <user>',
      description: (l) => l.cmdDescVip,
      requiredScope: 'channel:manage:vips',
    ),
    SlashCommandSpec(
      name: 'unvip',
      usage: '/unvip <user>',
      description: (l) => l.cmdDescUnvip,
      requiredScope: 'channel:manage:vips',
    ),
    SlashCommandSpec(
      name: 'mod',
      usage: '/mod <user>',
      description: (l) => l.cmdDescMod,
      requiredScope: 'channel:manage:moderators',
    ),
    SlashCommandSpec(
      name: 'unmod',
      usage: '/unmod <user>',
      description: (l) => l.cmdDescUnmod,
      requiredScope: 'channel:manage:moderators',
    ),
    SlashCommandSpec(
      name: 'raid',
      usage: '/raid <channel>',
      description: (l) => l.cmdDescRaid,
      requiredScope: 'channel:manage:raids',
    ),
    SlashCommandSpec(
      name: 'unraid',
      usage: '/unraid',
      description: (l) => l.cmdDescUnraid,
      requiredScope: 'channel:manage:raids',
    ),
    SlashCommandSpec(
      name: 'announce',
      usage: '/announce [color] <message>',
      description: (l) => l.cmdDescAnnounce,
      requiredScope: 'moderator:manage:announcements',
    ),
    SlashCommandSpec(
      name: 'shoutout',
      usage: '/shoutout <channel>',
      description: (l) => l.cmdDescShoutout,
      requiredScope: 'moderator:manage:shoutouts',
    ),
    SlashCommandSpec(
      name: 'marker',
      usage: '/marker [description]',
      description: (l) => l.cmdDescMarker,
      requiredScope: 'channel:manage:broadcast',
    ),
    SlashCommandSpec(
      name: 'me',
      usage: '/me <message>',
      description: (l) => l.cmdDescMe,
    ),
    SlashCommandSpec(
      name: 'chatters',
      usage: '/chatters',
      description: (l) => l.cmdDescChatters,
    ),
    SlashCommandSpec(
      name: 'block',
      usage: '/block <user>',
      description: (l) => l.cmdDescBlock,
      requiredScope: 'user:manage:blocked_users',
    ),
    SlashCommandSpec(
      name: 'unblock',
      usage: '/unblock <user>',
      description: (l) => l.cmdDescUnblock,
      requiredScope: 'user:manage:blocked_users',
    ),
  ];

  static final Map<String, SlashCommandSpec> _byName =
      <String, SlashCommandSpec>{for (final c in commands) c.name: c};

  static SlashCommandSpec? find(String name) => _byName[name.toLowerCase()];

  /// Matches commands starting with or containing [rawQuery] (with or without `/`).
  static List<SlashCommandSpec> match(String rawQuery, {int limit = 8}) {
    final q = rawQuery.trim().toLowerCase().replaceFirst('/', '');
    if (q.isEmpty) return commands.take(limit).toList(growable: false);
    final starts = <SlashCommandSpec>[];
    final contains = <SlashCommandSpec>[];
    for (final c in commands) {
      if (c.name.startsWith(q)) {
        starts.add(c);
      } else if (c.name.contains(q)) {
        contains.add(c);
      }
    }
    return <SlashCommandSpec>[
      ...starts,
      ...contains,
    ].take(limit).toList(growable: false);
  }

  /// Parses duration strings like `30`, `30s`, `5m`, `2h`, `1d`, `1w` to seconds.
  static int? parseDurationSeconds(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return null;
    final plain = int.tryParse(s);
    if (plain != null) return plain > 0 ? plain : null;
    final m = RegExp(r'^(\d+)\s*(s|m|h|d|w)$').firstMatch(s);
    if (m == null) return null;
    final v = int.tryParse(m.group(1)!);
    if (v == null || v <= 0) return null;
    return switch (m.group(2)!) {
      's' => v,
      'm' => v * 60,
      'h' => v * 3600,
      'd' => v * 86400,
      'w' => v * 604800,
      _ => null,
    };
  }

  /// Parses follower-only duration (`0`, `10m`, `2h`, `1d`, `1w`, `1mo`) in minutes.
  static int? parseFollowerDurationMinutes(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return 0;
    final plain = int.tryParse(s);
    if (plain != null) return plain >= 0 ? plain.clamp(0, 129600) : null;
    final m = RegExp(r'^(\d+)\s*(m|h|d|w|mo)$').firstMatch(s);
    if (m == null) return null;
    final v = int.tryParse(m.group(1)!);
    if (v == null || v < 0) return null;
    final mins = switch (m.group(2)!) {
      'm' => v,
      'h' => v * 60,
      'd' => v * 1440,
      'w' => v * 10080,
      'mo' => v * 43200,
      _ => 0,
    };
    return mins.clamp(0, 129600);
  }

  /// Executes a slash command via Twitch Helix (or IRC for `/me`).
  static Future<SlashCommandResult> execute({
    required String input,
    required ChatPlatform platform,
    required String channel,
    required String? broadcasterId,
    required AuthAccount? account,
    required TwitchHelixService helix,
    required AppLocalizations l10n,
    required bool Function(String actionText) onSendAction,
    void Function(String msgId)? onLocalDeleteMessage,
    void Function(String username)? onLocalDeleteUser,
  }) async {
    final trimmed = input.trim();
    if (!trimmed.startsWith('/')) {
      return SlashCommandResult(ok: false, chatFeedback: l10n.cmdUnknown(''));
    }
    final firstSpace = trimmed.indexOf(' ');
    final cmdName = (firstSpace < 0 ? trimmed.substring(1) : trimmed.substring(1, firstSpace))
        .toLowerCase();
    final rest = firstSpace < 0 ? '' : trimmed.substring(firstSpace + 1).trim();

    if (platform != ChatPlatform.twitch) {
      return SlashCommandResult(
        ok: false,
        chatFeedback: l10n.cmdTwitchOnly,
      );
    }

    final spec = find(cmdName);
    if (spec == null) {
      return SlashCommandResult(
        ok: false,
        chatFeedback: l10n.cmdUnknown('/$cmdName'),
      );
    }

    if (account == null) {
      return SlashCommandResult(
        ok: false,
        chatFeedback: l10n.cmdSignInRequired,
      );
    }

    if (spec.requiredScope != null &&
        account.scopes.isNotEmpty &&
        !account.hasScope(spec.requiredScope!)) {
      return SlashCommandResult(
        ok: false,
        chatFeedback: l10n.reloginRequiredScopes(spec.requiredScope!),
      );
    }

    if (cmdName == 'me') {
      if (rest.isEmpty) {
        return SlashCommandResult(
          ok: false,
          chatFeedback: l10n.cmdUsageError(spec.usage),
        );
      }
      final ok = onSendAction(rest);
      return SlashCommandResult(
        ok: ok,
        chatFeedback: ok ? '' : l10n.cmdFailed('IRC not connected'),
      );
    }

    final needsBroadcaster = cmdName != 'block' && cmdName != 'unblock';
    if (needsBroadcaster && (broadcasterId == null || broadcasterId.isEmpty)) {
      return SlashCommandResult(ok: false, chatFeedback: l10n.waitingRoomId);
    }

    final parts = rest.isEmpty ? const <String>[] : rest.split(RegExp(r'\s+'));
    String cleanUser(String u) => u.trim().toLowerCase().replaceFirst('@', '');

    Future<String?> resolveTarget(String rawUser) =>
        helix.resolveUserId(login: cleanUser(rawUser), account: account);

    SlashCommandResult wrap(
      ({bool ok, String message}) res, {
      String? okText,
      String target = '',
      String targetId = '',
      int? durationSeconds,
      String reason = '',
    }) {
      return SlashCommandResult(
        ok: res.ok,
        chatFeedback: res.ok
            ? (okText ?? l10n.cmdSuccess('/$cmdName'))
            : l10n.cmdFailed(res.message),
        modLogEntry: ModLogEntry(
          id: 'cmd_${DateTime.now().microsecondsSinceEpoch}',
          timestamp: DateTime.now(),
          channel: channel,
          broadcasterId: broadcasterId ?? '',
          action: cmdName,
          targetUser: target,
          targetUserId: targetId,
          durationSeconds: durationSeconds,
          reason: reason,
          ok: res.ok,
          detail: res.message,
        ),
      );
    }

    switch (cmdName) {
      case 'ban':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        final reason = parts.length > 1 ? parts.sublist(1).join(' ') : '';
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        final res = await helix.banOrTimeoutUser(
          account: account,
          broadcasterId: broadcasterId!,
          targetUserId: uid,
          reason: reason,
        );
        if (res.ok) onLocalDeleteUser?.call(user);
        final friendly = res.ok
            ? res
            : (
                ok: false,
                message: TwitchHelixService.friendlyModError(res.message, l10n),
              );
        return wrap(friendly, target: user, targetId: uid, reason: reason);

      case 'unban':
      case 'untimeout':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        final res = await helix.unbanUser(
          account: account,
          broadcasterId: broadcasterId!,
          targetUserId: uid,
        );
        return wrap(res, target: user, targetId: uid);

      case 'timeout':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        var duration = 600;
        var reasonStart = 1;
        if (parts.length >= 2) {
          final parsed = parseDurationSeconds(parts[1]);
          if (parsed != null) {
            duration = parsed.clamp(1, 1209600);
            reasonStart = 2;
          }
        }
        final reason = parts.length > reasonStart
            ? parts.sublist(reasonStart).join(' ')
            : '';
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        final res = await helix.banOrTimeoutUser(
          account: account,
          broadcasterId: broadcasterId!,
          targetUserId: uid,
          durationSeconds: duration,
          reason: reason,
        );
        if (res.ok) onLocalDeleteUser?.call(user);
        final friendly = res.ok
            ? res
            : (
                ok: false,
                message: TwitchHelixService.friendlyModError(res.message, l10n),
              );
        return wrap(
          friendly,
          target: user,
          targetId: uid,
          durationSeconds: duration,
          reason: reason,
        );

      case 'delete':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final msgId = parts.first;
        final res = await helix.deleteMessage(
          account: account,
          broadcasterId: broadcasterId!,
          messageId: msgId,
        );
        if (res.ok) onLocalDeleteMessage?.call(msgId);
        return wrap(res);

      case 'clear':
        final res = await helix.clearChat(
          account: account,
          broadcasterId: broadcasterId!,
        );
        return wrap(res);

      case 'slow':
        final secs = parts.isEmpty
            ? 30
            : (parseDurationSeconds(parts.first) ?? -1);
        if (secs < 3 || secs > 120) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final res = await helix.updateChatSettings(
          account: account,
          broadcasterId: broadcasterId!,
          settings: <String, Object?>{
            'slow_mode': true,
            'slow_mode_wait_time': secs,
          },
        );
        return wrap(res);

      case 'slowoff':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'slow_mode': false},
          ),
        );

      case 'followers':
        final mins = parts.isEmpty
            ? 0
            : parseFollowerDurationMinutes(parts.first);
        if (mins == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: <String, Object?>{
              'follower_mode': true,
              'follower_mode_duration': mins,
            },
          ),
        );

      case 'followersoff':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'follower_mode': false},
          ),
        );

      case 'subscribers':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'subscriber_mode': true},
          ),
        );

      case 'subscribersoff':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'subscriber_mode': false},
          ),
        );

      case 'emoteonly':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'emote_mode': true},
          ),
        );

      case 'emoteonlyoff':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'emote_mode': false},
          ),
        );

      case 'uniquechat':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'unique_chat_mode': true},
          ),
        );

      case 'uniquechatoff':
        return wrap(
          await helix.updateChatSettings(
            account: account,
            broadcasterId: broadcasterId!,
            settings: const <String, Object?>{'unique_chat_mode': false},
          ),
        );

      case 'vip':
      case 'unvip':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        return wrap(
          await helix.manageVip(
            account: account,
            broadcasterId: broadcasterId!,
            targetUserId: uid,
            add: cmdName == 'vip',
          ),
          target: user,
          targetId: uid,
        );

      case 'mod':
      case 'unmod':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        return wrap(
          await helix.manageModerator(
            account: account,
            broadcasterId: broadcasterId!,
            targetUserId: uid,
            add: cmdName == 'mod',
          ),
          target: user,
          targetId: uid,
        );

      case 'raid':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final targetCh = cleanUser(parts.first);
        final uid = await resolveTarget(targetCh);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(targetCh),
          );
        }
        return wrap(
          await helix.startRaid(
            account: account,
            fromBroadcasterId: broadcasterId!,
            toBroadcasterId: uid,
          ),
          target: targetCh,
          targetId: uid,
        );

      case 'unraid':
        return wrap(
          await helix.cancelRaid(
            account: account,
            broadcasterId: broadcasterId!,
          ),
        );

      case 'announce':
        if (rest.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        const validColors = <String>{
          'blue',
          'green',
          'orange',
          'purple',
          'primary',
        };
        var color = 'primary';
        var body = rest;
        if (parts.length > 1 && validColors.contains(parts.first.toLowerCase())) {
          color = parts.first.toLowerCase();
          body = rest.substring(parts.first.length).trim();
        }
        return wrap(
          await helix.sendAnnouncement(
            account: account,
            broadcasterId: broadcasterId!,
            message: body,
            color: color,
          ),
        );

      case 'shoutout':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final targetCh = cleanUser(parts.first);
        final uid = await resolveTarget(targetCh);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(targetCh),
          );
        }
        return wrap(
          await helix.sendShoutout(
            account: account,
            fromBroadcasterId: broadcasterId!,
            toBroadcasterId: uid,
          ),
          target: targetCh,
          targetId: uid,
        );

      case 'marker':
        return wrap(
          await helix.createStreamMarker(
            account: account,
            broadcasterId: broadcasterId!,
            description: rest,
          ),
        );

      case 'block':
      case 'unblock':
        if (parts.isEmpty) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUsageError(spec.usage),
          );
        }
        final user = cleanUser(parts.first);
        final uid = await resolveTarget(user);
        if (uid == null) {
          return SlashCommandResult(
            ok: false,
            chatFeedback: l10n.cmdUserNotFound(user),
          );
        }
        return wrap(
          await helix.manageBlockUser(
            account: account,
            targetUserId: uid,
            block: cmdName == 'block',
          ),
          target: user,
          targetId: uid,
        );

      default:
        return SlashCommandResult(
          ok: false,
          chatFeedback: l10n.cmdUnknown('/$cmdName'),
        );
    }
  }
}
