/// High-performance, zero-regex, single-pass Twitch IRCv3 message parser.
class ParsedIrcMessage {
  const ParsedIrcMessage({
    required this.tags,
    required this.prefix,
    required this.command,
    required this.params,
    required this.trailing,
  });

  final Map<String, String> tags;
  final String? prefix;
  final String command;
  final List<String> params;
  final String trailing;

  String? get channel {
    if (params.isEmpty) return null;
    final p = params[0];
    return p.startsWith('#') ? p.substring(1).toLowerCase() : p.toLowerCase();
  }

  String? get senderLogin {
    final p = prefix;
    if (p == null || p.isEmpty) return null;
    final bang = p.indexOf('!');
    return (bang >= 0 ? p.substring(0, bang) : p).toLowerCase();
  }
}

class TwitchEmoteOccurrence {
  const TwitchEmoteOccurrence({
    required this.id,
    required this.start,
    required this.end,
  });

  final String id;
  final int start;
  final int end;
}

class BadgeRef {
  const BadgeRef({required this.id, required this.version});

  final String id;
  final String version;

  String get key => '$id/$version';

  @override
  bool operator ==(Object other) =>
      other is BadgeRef && other.id == id && other.version == version;

  @override
  int get hashCode => Object.hash(id, version);

  @override
  String toString() => 'BadgeRef($key)';
}

/// Parsed Twitch `USERSTATE` / `GLOBALUSERSTATE` tags representing the
/// signed-in user's badges, color, display name, emote sets, and channel roles.
class UserStateInfo {
  const UserStateInfo({
    this.badges = const <BadgeRef>[],
    this.badgeInfo = const <String, String>{},
    this.colorHex,
    this.displayName,
    this.emoteSets = const <String>[],
    this.isModTag = false,
    this.isSubscriberTag = false,
  });

  factory UserStateInfo.fromTags(Map<String, String> tags) {
    final badges = IrcParser.parseBadgesTag(tags['badges']);
    final badgeInfo = IrcParser.parseBadgeInfoTag(tags['badge-info']);
    final rawColor = tags['color']?.trim();
    final rawName = tags['display-name']?.trim();
    final rawSets = tags['emote-sets']?.trim() ?? '';
    final emoteSets = rawSets.isEmpty
        ? const <String>[]
        : rawSets
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false);
    final userType = tags['user-type']?.trim().toLowerCase() ?? '';
    return UserStateInfo(
      badges: badges,
      badgeInfo: badgeInfo,
      colorHex: (rawColor != null && rawColor.isNotEmpty) ? rawColor : null,
      displayName: (rawName != null && rawName.isNotEmpty) ? rawName : null,
      emoteSets: emoteSets,
      isModTag: tags['mod'] == '1' || userType == 'mod',
      isSubscriberTag: tags['subscriber'] == '1',
    );
  }

  final List<BadgeRef> badges;
  final Map<String, String> badgeInfo;
  final String? colorHex;
  final String? displayName;
  final List<String> emoteSets;
  final bool isModTag;
  final bool isSubscriberTag;

  bool get isBroadcaster =>
      badges.any((b) => b.id.toLowerCase() == 'broadcaster');

  bool get isStaff => badges.any((b) {
    final id = b.id.toLowerCase();
    return id == 'staff' || id == 'admin' || id == 'global_mod';
  });

  bool get isModerator =>
      isModTag ||
      badges.any((b) {
        final id = b.id.toLowerCase();
        return id == 'moderator' || id == 'lead_moderator';
      });

  bool get isVip => badges.any((b) => b.id.toLowerCase() == 'vip');

  bool get isSubscriber =>
      isSubscriberTag ||
      badges.any((b) {
        final id = b.id.toLowerCase();
        return id == 'subscriber' || id == 'founder';
      });

  bool get canModerate => isBroadcaster || isModerator;

  int? get subMonths {
    final raw = badgeInfo['subscriber'] ?? badgeInfo['founder'];
    return raw == null ? null : int.tryParse(raw);
  }

  bool hasSameRolesAs(UserStateInfo? other) {
    if (other == null) return false;
    return isBroadcaster == other.isBroadcaster &&
        isStaff == other.isStaff &&
        isModerator == other.isModerator &&
        isVip == other.isVip &&
        isSubscriber == other.isSubscriber;
  }
}

class IrcParser {
  static const Map<String, String> _emptyTags = <String, String>{};
  static const List<String> _emptyParams = <String>[];

  /// Parses a single IRCv3 line (without trailing `\r\n`).
  static ParsedIrcMessage? parseLine(String raw) {
    final len = raw.length;
    if (len == 0) return null;

    var i = 0;
    Map<String, String> tags = _emptyTags;

    // 1. Optional IRCv3 tags: @k1=v1;k2=v2
    if (raw.codeUnitAt(i) == 0x40 /* @ */ ) {
      i++;
      final spaceIdx = raw.indexOf(' ', i);
      if (spaceIdx < 0) return null;
      tags = _parseTags(raw, i, spaceIdx);
      i = spaceIdx + 1;
      while (i < len && raw.codeUnitAt(i) == 0x20) {
        i++;
      }
    }

    // 2. Optional prefix: :nick!user@host
    String? prefix;
    if (i < len && raw.codeUnitAt(i) == 0x3A /* : */ ) {
      i++;
      final spaceIdx = raw.indexOf(' ', i);
      if (spaceIdx < 0) return null;
      prefix = raw.substring(i, spaceIdx);
      i = spaceIdx + 1;
      while (i < len && raw.codeUnitAt(i) == 0x20) {
        i++;
      }
    }

    if (i >= len) return null;

    // 3. Command
    final cmdSpace = raw.indexOf(' ', i);
    final String command;
    if (cmdSpace < 0) {
      command = raw.substring(i);
      return ParsedIrcMessage(
        tags: tags,
        prefix: prefix,
        command: command,
        params: _emptyParams,
        trailing: '',
      );
    }
    command = raw.substring(i, cmdSpace);
    i = cmdSpace + 1;

    // 4. Params and optional :trailing
    final params = <String>[];
    var trailing = '';
    while (i < len) {
      while (i < len && raw.codeUnitAt(i) == 0x20) {
        i++;
      }
      if (i >= len) break;
      if (raw.codeUnitAt(i) == 0x3A /* : */ ) {
        trailing = raw.substring(i + 1);
        break;
      }
      final nextSpace = raw.indexOf(' ', i);
      if (nextSpace < 0) {
        params.add(raw.substring(i));
        break;
      }
      params.add(raw.substring(i, nextSpace));
      i = nextSpace + 1;
    }

    return ParsedIrcMessage(
      tags: tags,
      prefix: prefix,
      command: command,
      params: params,
      trailing: trailing,
    );
  }

  static Map<String, String> _parseTags(String raw, int start, int end) {
    final map = <String, String>{};
    var pos = start;
    while (pos < end) {
      var semi = raw.indexOf(';', pos);
      if (semi < 0 || semi > end) semi = end;
      final eq = raw.indexOf('=', pos);
      if (eq >= 0 && eq < semi) {
        final key = raw.substring(pos, eq);
        final rawVal = raw.substring(eq + 1, semi);
        map[key] = _unescapeTagValue(rawVal);
      } else if (pos < semi) {
        map[raw.substring(pos, semi)] = '';
      }
      pos = semi + 1;
    }
    return map;
  }

  static String _unescapeTagValue(String val) {
    final backslash = val.indexOf('\\');
    if (backslash < 0) return val;
    final sb = StringBuffer()..write(val.substring(0, backslash));
    final len = val.length;
    for (var i = backslash; i < len; i++) {
      final ch = val.codeUnitAt(i);
      if (ch == 0x5C /* \ */ && i + 1 < len) {
        i++;
        switch (val.codeUnitAt(i)) {
          case 0x3A: // :
            sb.writeCharCode(0x3B); // ;
          case 0x73: // s
            sb.writeCharCode(0x20); // space
          case 0x5C: // \
            sb.writeCharCode(0x5C);
          case 0x72: // r
            sb.writeCharCode(0x0D);
          case 0x6E: // n
            sb.writeCharCode(0x0A);
          default:
            sb.writeCharCode(val.codeUnitAt(i));
        }
      } else {
        sb.writeCharCode(ch);
      }
    }
    return sb.toString();
  }

  /// Parses Twitch's `emotes` IRC tag (`id:start-end,start-end/id2:start-end`)
  /// into a list sorted by [TwitchEmoteOccurrence.start].
  static List<TwitchEmoteOccurrence> parseEmotesTag(String? tag) {
    if (tag == null || tag.isEmpty) return const <TwitchEmoteOccurrence>[];
    final result = <TwitchEmoteOccurrence>[];
    var pos = 0;
    final len = tag.length;
    while (pos < len) {
      var slash = tag.indexOf('/', pos);
      if (slash < 0) slash = len;
      final colon = tag.indexOf(':', pos);
      if (colon > pos && colon < slash) {
        final id = tag.substring(pos, colon);
        var rPos = colon + 1;
        while (rPos < slash) {
          var comma = tag.indexOf(',', rPos);
          if (comma < 0 || comma > slash) comma = slash;
          final dash = tag.indexOf('-', rPos);
          if (dash > rPos && dash < comma) {
            final start = int.tryParse(tag.substring(rPos, dash));
            final end = int.tryParse(tag.substring(dash + 1, comma));
            if (start != null && end != null) {
              result.add(TwitchEmoteOccurrence(id: id, start: start, end: end));
            }
          }
          rPos = comma + 1;
        }
      }
      pos = slash + 1;
    }
    if (result.length > 1) {
      result.sort((a, b) => a.start.compareTo(b.start));
    }
    return result;
  }

  /// Parses Twitch's `badges` tag (`broadcaster/1,subscriber/12,bits/1000`).
  static List<BadgeRef> parseBadgesTag(String? tag) {
    if (tag == null || tag.isEmpty) return const <BadgeRef>[];
    final result = <BadgeRef>[];
    var pos = 0;
    final len = tag.length;
    while (pos < len) {
      var comma = tag.indexOf(',', pos);
      if (comma < 0) comma = len;
      final slash = tag.indexOf('/', pos);
      if (slash > pos && slash < comma) {
        final id = tag.substring(pos, slash).trim();
        final version = tag.substring(slash + 1, comma).trim();
        if (id.isNotEmpty && version.isNotEmpty) {
          result.add(BadgeRef(id: id, version: version));
        }
      }
      pos = comma + 1;
    }
    return result;
  }

  /// Parses Twitch's `badge-info` tag (`subscriber/18,predictions/Blue 1`).
  ///
  /// Uses the first `/` inside each comma-separated entry so prediction text
  /// containing slashes or spaces is preserved intact.
  static Map<String, String> parseBadgeInfoTag(String? tag) {
    if (tag == null || tag.isEmpty) return const <String, String>{};
    final result = <String, String>{};
    var pos = 0;
    final len = tag.length;
    while (pos < len) {
      var comma = tag.indexOf(',', pos);
      if (comma < 0) comma = len;
      final slash = tag.indexOf('/', pos);
      if (slash > pos && slash < comma) {
        final id = tag.substring(pos, slash).trim();
        final info = tag.substring(slash + 1, comma).trim();
        if (id.isNotEmpty && info.isNotEmpty) {
          result[id] = info;
        }
      }
      pos = comma + 1;
    }
    return result;
  }
}
