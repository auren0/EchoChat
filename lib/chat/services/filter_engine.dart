import 'package:material_ui/material_ui.dart';

import '../models/chat_filters.dart';
import '../models/chat_message.dart';

@immutable
class FilterEvaluation {
  const FilterEvaluation({
    this.hidden = false,
    this.highlightColor,
    this.playSound = false,
    this.muteMention = false,
    this.censoredSegments,
    this.censoredRawText,
  });

  static const FilterEvaluation pass = FilterEvaluation();

  final bool hidden;
  final Color? highlightColor;
  final bool playSound;
  final bool muteMention;
  final List<MessageSegment>? censoredSegments;
  final String? censoredRawText;
}

class _CompiledRule {
  _CompiledRule({
    required this.rule,
    this.lowerPattern = '',
    this.regex,
  });

  final ChatFilterRule rule;
  final String lowerPattern;
  final RegExp? regex;

  bool matches(ChatMessage msg, String lowerText, String lowerUser) {
    switch (rule.matchType) {
      case FilterMatchType.user:
        return lowerUser == lowerPattern;
      case FilterMatchType.phrase:
        if (rule.caseSensitive) {
          return msg.rawText.contains(rule.pattern);
        }
        return lowerText.contains(lowerPattern);
      case FilterMatchType.regex:
        return regex != null && regex!.hasMatch(msg.rawText);
      case FilterMatchType.badge:
        for (final b in msg.badges) {
          final lowerKey = b.key.toLowerCase();
          if (lowerKey == lowerPattern ||
              lowerKey.startsWith('$lowerPattern/') ||
              b.title.toLowerCase().contains(lowerPattern)) {
            return true;
          }
        }
        return false;
    }
  }
}

class _CompiledBanword {
  _CompiledBanword({
    required this.entry,
    required this.regex,
  });

  final BanwordEntry entry;
  final RegExp regex;
}

/// Precompiled, zero-jank filter & banword evaluator designed for 100+ msg/s.
///
/// Recompile only when [ChatFilterConfig] changes; per-message evaluation uses
/// O(1) hash lookups for ignored users, channel-partitioned rule lists, and
/// precompiled [RegExp] instances.
class CompiledFilterEngine {
  factory CompiledFilterEngine(ChatFilterConfig config) {
    final ignored = <String>{
      for (final u in config.ignoredUsers)
        if (u.trim().isNotEmpty) u.trim().toLowerCase(),
    };

    final globalRules = <_CompiledRule>[];
    final channelRules = <String, List<_CompiledRule>>{};
    for (final rule in config.rules) {
      if (!rule.enabled || rule.pattern.trim().isEmpty) continue;
      RegExp? rx;
      if (rule.matchType == FilterMatchType.regex) {
        try {
          rx = RegExp(rule.pattern, caseSensitive: rule.caseSensitive);
        } catch (_) {
          continue; // Skip invalid regex safely.
        }
      }
      final compiled = _CompiledRule(
        rule: rule,
        lowerPattern: rule.pattern.trim().toLowerCase().replaceFirst('@', ''),
        regex: rx,
      );
      if (rule.isGlobal) {
        globalRules.add(compiled);
      } else {
        final ch = rule.channel!.toLowerCase();
        (channelRules[ch] ??= <_CompiledRule>[]).add(compiled);
      }
    }

    final globalBanwords = <_CompiledBanword>[];
    final channelBanwords = <String, List<_CompiledBanword>>{};
    for (final bw in config.banwords) {
      if (!bw.enabled || bw.term.trim().isEmpty) continue;
      RegExp rx;
      try {
        rx = bw.isRegex
            ? RegExp(bw.term, caseSensitive: false)
            : RegExp(RegExp.escape(bw.term.trim()), caseSensitive: false);
      } catch (_) {
        continue;
      }
      final compiled = _CompiledBanword(entry: bw, regex: rx);
      if (bw.isGlobal) {
        globalBanwords.add(compiled);
      } else {
        final ch = bw.channel!.toLowerCase();
        (channelBanwords[ch] ??= <_CompiledBanword>[]).add(compiled);
      }
    }

    return CompiledFilterEngine._(
      ignoredUsers: ignored,
      globalRules: globalRules,
      channelRules: channelRules,
      globalBanwords: globalBanwords,
      channelBanwords: channelBanwords,
    );
  }

  CompiledFilterEngine._({
    required Set<String> ignoredUsers,
    required List<_CompiledRule> globalRules,
    required Map<String, List<_CompiledRule>> channelRules,
    required List<_CompiledBanword> globalBanwords,
    required Map<String, List<_CompiledBanword>> channelBanwords,
  }) : _ignoredUsers = ignoredUsers,
       _globalRules = globalRules,
       _channelRules = channelRules,
       _globalBanwords = globalBanwords,
       _channelBanwords = channelBanwords,
       isEmpty =
           ignoredUsers.isEmpty &&
           globalRules.isEmpty &&
           channelRules.isEmpty &&
           globalBanwords.isEmpty &&
           channelBanwords.isEmpty;

  final Set<String> _ignoredUsers;
  final List<_CompiledRule> _globalRules;
  final Map<String, List<_CompiledRule>> _channelRules;
  final List<_CompiledBanword> _globalBanwords;
  final Map<String, List<_CompiledBanword>> _channelBanwords;
  final bool isEmpty;

  FilterEvaluation evaluate(ChatMessage msg) {
    if (isEmpty || msg.isSystem) return FilterEvaluation.pass;

    final lowerUser = msg.username.toLowerCase();
    if (_ignoredUsers.isNotEmpty && _ignoredUsers.contains(lowerUser)) {
      return const FilterEvaluation(hidden: true);
    }

    final lowerChannel = msg.channel.toLowerCase();
    final chRules = _channelRules[lowerChannel];
    final chBanwords = _channelBanwords[lowerChannel];
    final hasRules = _globalRules.isNotEmpty || (chRules?.isNotEmpty ?? false);
    final hasBanwords =
        _globalBanwords.isNotEmpty || (chBanwords?.isNotEmpty ?? false);

    if (!hasRules && !hasBanwords) return FilterEvaluation.pass;

    // 1. Evaluate banwords first (fast hide or replace with ***).
    List<_CompiledBanword>? activeReplacers;
    if (hasBanwords) {
      for (final bw in _globalBanwords) {
        if (bw.regex.hasMatch(msg.rawText)) {
          if (bw.entry.action == BanwordAction.hide) {
            return const FilterEvaluation(hidden: true);
          }
          (activeReplacers ??= <_CompiledBanword>[]).add(bw);
        }
      }
      if (chBanwords != null) {
        for (final bw in chBanwords) {
          if (bw.regex.hasMatch(msg.rawText)) {
            if (bw.entry.action == BanwordAction.hide) {
              return const FilterEvaluation(hidden: true);
            }
            (activeReplacers ??= <_CompiledBanword>[]).add(bw);
          }
        }
      }
    }

    // 2. Evaluate filter rules.
    Color? highlightColor;
    var playSound = false;
    var muteMention = false;

    if (hasRules) {
      final lowerText = msg.rawText.toLowerCase();

      bool applyRule(_CompiledRule compiled) {
        if (!compiled.matches(msg, lowerText, lowerUser)) return false;
        switch (compiled.rule.action) {
          case FilterAction.hide:
            return true;
          case FilterAction.highlight:
            highlightColor ??=
                compiled.rule.highlightColor ?? const Color(0xFFF59E0B);
          case FilterAction.sound:
            playSound = true;
          case FilterAction.muteMentions:
            muteMention = true;
        }
        return false;
      }

      for (final r in _globalRules) {
        if (applyRule(r)) return const FilterEvaluation(hidden: true);
      }
      if (chRules != null) {
        for (final r in chRules) {
          if (applyRule(r)) return const FilterEvaluation(hidden: true);
        }
      }
    }

    // 3. Apply *** replacement only if a replaceStars banword matched.
    List<MessageSegment>? censoredSegments;
    String? censoredRaw;
    if (activeReplacers != null) {
      censoredRaw = msg.rawText;
      for (final bw in activeReplacers) {
        censoredRaw = censoredRaw!.replaceAll(bw.regex, '***');
      }
      censoredSegments = msg.segments
          .map<MessageSegment>((seg) {
            if (seg is TextSegment) {
              var t = seg.text;
              for (final bw in activeReplacers!) {
                t = t.replaceAll(bw.regex, '***');
              }
              return TextSegment(t);
            }
            return seg;
          })
          .toList(growable: false);
    }

    if (highlightColor == null &&
        !playSound &&
        !muteMention &&
        censoredSegments == null) {
      return FilterEvaluation.pass;
    }

    return FilterEvaluation(
      highlightColor: highlightColor,
      playSound: playSound,
      muteMention: muteMention,
      censoredSegments: censoredSegments,
      censoredRawText: censoredRaw,
    );
  }
}
