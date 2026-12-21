import 'dart:convert';

import 'package:material_ui/material_ui.dart';

enum FilterMatchType { user, phrase, regex, badge }

enum FilterAction { hide, highlight, sound, muteMentions }

enum BanwordAction { hide, replaceStars }

@immutable
class ChatFilterRule {
  const ChatFilterRule({
    required this.id,
    required this.pattern,
    required this.matchType,
    required this.action,
    this.highlightColorValue,
    this.channel,
    this.enabled = true,
    this.caseSensitive = false,
  });

  final String id;
  final String pattern;
  final FilterMatchType matchType;
  final FilterAction action;
  final int? highlightColorValue;

  /// `null` or empty means global (all channels); otherwise lowercase channel login.
  final String? channel;
  final bool enabled;
  final bool caseSensitive;

  Color? get highlightColor =>
      highlightColorValue == null ? null : Color(highlightColorValue!);

  bool get isGlobal => channel == null || channel!.trim().isEmpty;

  ChatFilterRule copyWith({
    String? pattern,
    FilterMatchType? matchType,
    FilterAction? action,
    int? highlightColorValue,
    String? channel,
    bool clearChannel = false,
    bool? enabled,
    bool? caseSensitive,
  }) {
    return ChatFilterRule(
      id: id,
      pattern: pattern ?? this.pattern,
      matchType: matchType ?? this.matchType,
      action: action ?? this.action,
      highlightColorValue: highlightColorValue ?? this.highlightColorValue,
      channel: clearChannel ? null : (channel ?? this.channel),
      enabled: enabled ?? this.enabled,
      caseSensitive: caseSensitive ?? this.caseSensitive,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'pattern': pattern,
    'matchType': matchType.name,
    'action': action.name,
    'highlightColorValue': highlightColorValue,
    'channel': channel,
    'enabled': enabled,
    'caseSensitive': caseSensitive,
  };

  static ChatFilterRule? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final pattern = (raw['pattern'] as String?)?.trim() ?? '';
    if (pattern.isEmpty) return null;
    final id = (raw['id'] as String?) ?? 'rule_${pattern.hashCode}';
    final matchType = FilterMatchType.values.firstWhere(
      (e) => e.name == raw['matchType'],
      orElse: () => FilterMatchType.phrase,
    );
    final action = FilterAction.values.firstWhere(
      (e) => e.name == raw['action'],
      orElse: () => FilterAction.hide,
    );
    final ch = (raw['channel'] as String?)?.trim().toLowerCase();
    return ChatFilterRule(
      id: id,
      pattern: pattern,
      matchType: matchType,
      action: action,
      highlightColorValue: (raw['highlightColorValue'] as num?)?.toInt(),
      channel: (ch == null || ch.isEmpty) ? null : ch,
      enabled: (raw['enabled'] as bool?) ?? true,
      caseSensitive: (raw['caseSensitive'] as bool?) ?? false,
    );
  }
}

@immutable
class BanwordEntry {
  const BanwordEntry({
    required this.id,
    required this.term,
    this.action = BanwordAction.replaceStars,
    this.isRegex = false,
    this.channel,
    this.enabled = true,
    this.twitchTermId,
  });

  final String id;
  final String term;
  final BanwordAction action;
  final bool isRegex;
  final String? channel;
  final bool enabled;
  final String? twitchTermId;

  bool get isGlobal => channel == null || channel!.trim().isEmpty;

  BanwordEntry copyWith({
    String? term,
    BanwordAction? action,
    bool? isRegex,
    String? channel,
    bool clearChannel = false,
    bool? enabled,
    String? twitchTermId,
  }) {
    return BanwordEntry(
      id: id,
      term: term ?? this.term,
      action: action ?? this.action,
      isRegex: isRegex ?? this.isRegex,
      channel: clearChannel ? null : (channel ?? this.channel),
      enabled: enabled ?? this.enabled,
      twitchTermId: twitchTermId ?? this.twitchTermId,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'term': term,
    'action': action.name,
    'isRegex': isRegex,
    'channel': channel,
    'enabled': enabled,
    'twitchTermId': twitchTermId,
  };

  static BanwordEntry? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final term = (raw['term'] as String?)?.trim() ?? '';
    if (term.isEmpty) return null;
    final id = (raw['id'] as String?) ?? 'bw_${term.hashCode}';
    final action = BanwordAction.values.firstWhere(
      (e) => e.name == raw['action'],
      orElse: () => BanwordAction.replaceStars,
    );
    final ch = (raw['channel'] as String?)?.trim().toLowerCase();
    return BanwordEntry(
      id: id,
      term: term,
      action: action,
      isRegex: (raw['isRegex'] as bool?) ?? false,
      channel: (ch == null || ch.isEmpty) ? null : ch,
      enabled: (raw['enabled'] as bool?) ?? true,
      twitchTermId: raw['twitchTermId'] as String?,
    );
  }
}

@immutable
class ChatFilterConfig {
  const ChatFilterConfig({
    this.rules = const <ChatFilterRule>[],
    this.ignoredUsers = const <String>[],
    this.banwords = const <BanwordEntry>[],
    this.syncBlockedTermsForMod = false,
  });

  final List<ChatFilterRule> rules;
  final List<String> ignoredUsers;
  final List<BanwordEntry> banwords;
  final bool syncBlockedTermsForMod;

  bool get isEmpty =>
      rules.isEmpty && ignoredUsers.isEmpty && banwords.isEmpty;

  ChatFilterConfig copyWith({
    List<ChatFilterRule>? rules,
    List<String>? ignoredUsers,
    List<BanwordEntry>? banwords,
    bool? syncBlockedTermsForMod,
  }) {
    return ChatFilterConfig(
      rules: rules ?? this.rules,
      ignoredUsers: ignoredUsers ?? this.ignoredUsers,
      banwords: banwords ?? this.banwords,
      syncBlockedTermsForMod:
          syncBlockedTermsForMod ?? this.syncBlockedTermsForMod,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'rules': rules.map((r) => r.toJson()).toList(growable: false),
    'ignoredUsers': ignoredUsers,
    'banwords': banwords.map((b) => b.toJson()).toList(growable: false),
    'syncBlockedTermsForMod': syncBlockedTermsForMod,
  };

  String exportJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  static ChatFilterConfig fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return const ChatFilterConfig();
    final rawRules = raw['rules'] as List<dynamic>?;
    final rawIgnored = raw['ignoredUsers'] as List<dynamic>?;
    final rawBanwords = raw['banwords'] as List<dynamic>?;
    return ChatFilterConfig(
      rules:
          rawRules
              ?.map(ChatFilterRule.fromJson)
              .whereType<ChatFilterRule>()
              .toList(growable: false) ??
          const <ChatFilterRule>[],
      ignoredUsers:
          rawIgnored
              ?.whereType<String>()
              .map((u) => u.trim().toLowerCase().replaceFirst('@', ''))
              .where((u) => u.isNotEmpty)
              .toSet()
              .toList(growable: false) ??
          const <String>[],
      banwords:
          rawBanwords
              ?.map(BanwordEntry.fromJson)
              .whereType<BanwordEntry>()
              .toList(growable: false) ??
          const <BanwordEntry>[],
      syncBlockedTermsForMod:
          (raw['syncBlockedTermsForMod'] as bool?) ?? false,
    );
  }

  /// Parses an imported JSON string; throws [FormatException] if invalid.
  static ChatFilterConfig importJson(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    return fromJson(decoded);
  }
}
