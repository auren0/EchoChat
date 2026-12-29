import 'package:material_ui/material_ui.dart';

import '../irc/irc_parser.dart';
import 'chat_message.dart';

/// Chatter role ordered by display priority (Broadcaster -> Staff -> Mods -> VIPs -> Chatters).
enum ChatterRole {
  broadcaster,
  staff,
  moderator,
  vip,
  chatter;

  /// Derives the highest-priority role from a [ChatMessage]'s badges, raw IRC
  /// badge refs, and flags.
  static ChatterRole fromMessage(ChatMessage msg, {String? channelLogin}) {
    final login = msg.username.toLowerCase();
    if (channelLogin != null &&
        channelLogin.isNotEmpty &&
        login == channelLogin.toLowerCase()) {
      return ChatterRole.broadcaster;
    }

    var best = msg.isMod ? ChatterRole.moderator : ChatterRole.chatter;
    for (final b in msg.badges) {
      final r = roleFromBadgeKey(b.key.toLowerCase());
      if (r.index < best.index) {
        best = r;
        if (best == ChatterRole.broadcaster) return best;
      }
    }
    for (final ref in msg.rawBadgeRefs) {
      final r = roleFromBadgeKey(ref.id.toLowerCase());
      if (r.index < best.index) {
        best = r;
        if (best == ChatterRole.broadcaster) return best;
      }
    }
    return best;
  }

  /// Derives the highest-priority role from a Twitch `USERSTATE` snapshot.
  static ChatterRole fromUserState(
    UserStateInfo state, {
    String? login,
    String? channelLogin,
  }) {
    if (login != null &&
        channelLogin != null &&
        login.isNotEmpty &&
        channelLogin.isNotEmpty &&
        login.toLowerCase() == channelLogin.toLowerCase()) {
      return ChatterRole.broadcaster;
    }
    if (state.isBroadcaster) return ChatterRole.broadcaster;
    if (state.isStaff) return ChatterRole.staff;
    if (state.isModerator) return ChatterRole.moderator;
    if (state.isVip) return ChatterRole.vip;
    return ChatterRole.chatter;
  }

  static ChatterRole roleFromBadgeKey(String key) {
    if (key == 'broadcaster' || key.startsWith('broadcaster/')) {
      return ChatterRole.broadcaster;
    }
    if (key == 'staff' ||
        key.startsWith('staff/') ||
        key == 'admin' ||
        key.startsWith('admin/') ||
        key == 'global_mod' ||
        key.startsWith('global_mod/')) {
      return ChatterRole.staff;
    }
    if (key == 'moderator' ||
        key.startsWith('moderator/') ||
        key == 'lead_moderator' ||
        key.startsWith('lead_moderator/')) {
      return ChatterRole.moderator;
    }
    if (key == 'vip' || key.startsWith('vip/')) {
      return ChatterRole.vip;
    }
    return ChatterRole.chatter;
  }
}

@immutable
class ChatterEntry {
  const ChatterEntry({
    required this.login,
    required this.displayName,
    this.userId = '',
    this.role = ChatterRole.chatter,
    this.userColor,
    this.lastSeen,
  });

  final String login;
  final String displayName;
  final String userId;
  final ChatterRole role;
  final Color? userColor;
  final DateTime? lastSeen;

  String get effectiveDisplayName =>
      displayName.isNotEmpty ? displayName : login;

  ChatterEntry copyWith({
    String? displayName,
    String? userId,
    ChatterRole? role,
    Color? userColor,
    DateTime? lastSeen,
  }) {
    return ChatterEntry(
      login: login,
      displayName: displayName ?? this.displayName,
      userId: userId ?? this.userId,
      role: role ?? this.role,
      userColor: userColor ?? this.userColor,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

enum ChatterListSource { helix, recentFallback }

enum ChatterFallbackReason {
  kickPlatform,
  notSignedIn,
  missingScope,
  notModerator,
  error,
}

@immutable
class ChatterListSnapshot {
  const ChatterListSnapshot({
    required this.entries,
    required this.source,
    required this.updatedAt,
    this.fallbackReason,
    this.totalReported,
    this.truncated = false,
    this.errorMessage,
  });

  final List<ChatterEntry> entries;
  final ChatterListSource source;
  final DateTime updatedAt;
  final ChatterFallbackReason? fallbackReason;
  final int? totalReported;
  final bool truncated;
  final String? errorMessage;

  int get count => entries.length;
}

/// Raw chatter record returned by a single Helix Get Chatters page.
@immutable
class HelixChatterRaw {
  const HelixChatterRaw({
    required this.userId,
    required this.userLogin,
    required this.userName,
  });

  final String userId;
  final String userLogin;
  final String userName;
}

/// Flattened item for virtualized [ListView.builder] rendering of grouped chatters.
sealed class ChatterListItem {
  const ChatterListItem();
}

final class ChatterSectionHeaderItem extends ChatterListItem {
  const ChatterSectionHeaderItem({required this.role, required this.count});

  final ChatterRole role;
  final int count;
}

final class ChatterUserItem extends ChatterListItem {
  const ChatterUserItem(this.entry);

  final ChatterEntry entry;
}

/// O(1) per-channel recent-chatters index updated cheaply on incoming messages.
///
/// Keyed by lowercase login so repeat messages from the same user do zero heap
/// allocations unless their role upgrades or missing metadata becomes known.
class RecentChattersIndex {
  RecentChattersIndex({this.capacity = 5000});

  final int capacity;
  final Map<String, ChatterEntry> _byLogin = <String, ChatterEntry>{};
  final List<VoidCallback> _listeners = <VoidCallback>[];
  int _version = 0;

  int get length => _byLogin.length;
  int get version => _version;

  void addListener(VoidCallback listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners() {
    _version++;
    if (_listeners.isEmpty) return;
    // Snapshot only when listeners exist (zero allocations while panel is closed).
    for (final cb in List<VoidCallback>.of(_listeners)) {
      cb();
    }
  }

  ChatterEntry? lookup(String login) => _byLogin[login.toLowerCase()];

  /// Cheap O(1) update called on each incoming chat message.
  void recordMessage(ChatMessage msg, {String? channelLogin}) {
    if (msg.isSystem) return;
    final rawLogin = msg.username;
    if (rawLogin.isEmpty) return;
    final login = rawLogin.toLowerCase();
    final role = ChatterRole.fromMessage(msg, channelLogin: channelLogin);
    final existing = _byLogin[login];

    if (existing != null) {
      final upgradedRole = role.index < existing.role.index
          ? role
          : existing.role;
      final needsUpdate =
          upgradedRole != existing.role ||
          (existing.userId.isEmpty && msg.userId.isNotEmpty) ||
          (existing.userColor == null && msg.userColor != null) ||
          (existing.displayName == existing.login &&
              msg.displayName.isNotEmpty &&
              msg.displayName != existing.displayName);
      if (!needsUpdate) return;
      _byLogin[login] = ChatterEntry(
        login: login,
        displayName: msg.displayName.isNotEmpty
            ? msg.displayName
            : existing.displayName,
        userId: msg.userId.isNotEmpty ? msg.userId : existing.userId,
        role: upgradedRole,
        userColor: msg.userColor ?? existing.userColor,
        lastSeen: msg.timestamp,
      );
      _notifyListeners();
      return;
    }

    if (_byLogin.length >= capacity) {
      // Evict oldest inserted key in O(1) from LinkedHashMap.
      _byLogin.remove(_byLogin.keys.first);
    }
    _byLogin[login] = ChatterEntry(
      login: login,
      displayName: msg.displayName.isNotEmpty ? msg.displayName : login,
      userId: msg.userId,
      role: role,
      userColor: msg.userColor,
      lastSeen: msg.timestamp,
    );
    _notifyListeners();
  }

  /// Upserts a known chatter role (e.g. own `USERSTATE` on channel join).
  /// Unlike [recordMessage], [replaceRole] allows demoting/updating role when
  /// switching accounts or receiving a fresh `USERSTATE`.
  void upsertRole({
    required String login,
    required String displayName,
    String userId = '',
    required ChatterRole role,
    Color? userColor,
    bool replaceRole = true,
  }) {
    final lower = login.trim().toLowerCase();
    if (lower.isEmpty) return;
    final existing = _byLogin[lower];
    final nextRole = existing == null
        ? role
        : (replaceRole
              ? role
              : (role.index < existing.role.index ? role : existing.role));
    final nextDisplay = displayName.isNotEmpty
        ? displayName
        : (existing?.displayName ?? lower);
    final nextUserId = userId.isNotEmpty ? userId : (existing?.userId ?? '');
    final nextColor = userColor ?? existing?.userColor;

    if (existing != null &&
        existing.role == nextRole &&
        existing.displayName == nextDisplay &&
        existing.userId == nextUserId &&
        existing.userColor == nextColor) {
      return;
    }
    if (existing == null && _byLogin.length >= capacity) {
      _byLogin.remove(_byLogin.keys.first);
    }
    _byLogin[lower] = ChatterEntry(
      login: lower,
      displayName: nextDisplay,
      userId: nextUserId,
      role: nextRole,
      userColor: nextColor,
      lastSeen: existing?.lastSeen ?? DateTime.now(),
    );
    _notifyListeners();
  }

  List<ChatterEntry> snapshotEntries() =>
      _byLogin.values.toList(growable: false);

  void clear() {
    if (_byLogin.isEmpty) return;
    _byLogin.clear();
    _notifyListeners();
  }
}

/// Pure helper that merges paginated Helix chatters with optional moderator/VIP
/// ID sets and any known session metadata (colors / staff badges).
List<ChatterEntry> mergeHelixChattersPages({
  required Iterable<List<HelixChatterRaw>> pages,
  required String channelLogin,
  String? broadcasterId,
  Set<String> moderatorIds = const <String>{},
  Set<String> vipIds = const <String>{},
  RecentChattersIndex? recentIndex,
  int maxEntries = 5000,
}) {
  final lowerChannel = channelLogin.toLowerCase();
  final merged = <String, ChatterEntry>{};

  for (final page in pages) {
    for (final raw in page) {
      final login = raw.userLogin.trim().toLowerCase();
      if (login.isEmpty) continue;
      if (!merged.containsKey(login) && merged.length >= maxEntries) {
        return merged.values.toList(growable: false);
      }
      final recent = recentIndex?.lookup(login);
      var role = ChatterRole.chatter;
      if ((broadcasterId != null &&
              broadcasterId.isNotEmpty &&
              raw.userId == broadcasterId) ||
          login == lowerChannel) {
        role = ChatterRole.broadcaster;
      } else if (recent?.role == ChatterRole.staff) {
        role = ChatterRole.staff;
      } else if (moderatorIds.contains(raw.userId) ||
          recent?.role == ChatterRole.moderator) {
        role = ChatterRole.moderator;
      } else if (vipIds.contains(raw.userId) ||
          recent?.role == ChatterRole.vip) {
        role = ChatterRole.vip;
      }

      final display = raw.userName.isNotEmpty ? raw.userName : login;
      final existing = merged[login];
      if (existing == null || role.index < existing.role.index) {
        merged[login] = ChatterEntry(
          login: login,
          displayName: display,
          userId: raw.userId,
          role: role,
          userColor: recent?.userColor,
          lastSeen: recent?.lastSeen,
        );
      }
    }
  }
  return merged.values.toList(growable: false);
}

/// Groups [entries] by [ChatterRole], filters case-insensitively by [query],
/// sorts alphabetically within each group, and returns a flat list of headers
/// and rows suitable for [ListView.builder].
List<ChatterListItem> buildChatterListItems(
  List<ChatterEntry> entries, {
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final buckets = <ChatterRole, List<ChatterEntry>>{
    for (final r in ChatterRole.values) r: <ChatterEntry>[],
  };

  for (final entry in entries) {
    if (q.isNotEmpty) {
      final matchesLogin = entry.login.toLowerCase().contains(q);
      final matchesDisplay = entry.displayName.toLowerCase().contains(q);
      if (!matchesLogin && !matchesDisplay) continue;
    }
    buckets[entry.role]!.add(entry);
  }

  final items = <ChatterListItem>[];
  for (final role in ChatterRole.values) {
    final list = buckets[role]!;
    if (list.isEmpty) continue;
    list.sort(
      (a, b) => a.effectiveDisplayName.toLowerCase().compareTo(
        b.effectiveDisplayName.toLowerCase(),
      ),
    );
    items.add(ChatterSectionHeaderItem(role: role, count: list.length));
    for (final entry in list) {
      items.add(ChatterUserItem(entry));
    }
  }
  return items;
}
