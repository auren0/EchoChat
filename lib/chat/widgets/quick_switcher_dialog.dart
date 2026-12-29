import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../state/echochat_providers.dart';
import 'echochat_text_field.dart';

/// Result returned by [QuickSwitcherDialog].
@immutable
class QuickSwitcherResult {
  const QuickSwitcherResult.selectTab(this.tabIndex)
    : joinChannel = null,
      joinPlatform = null;

  const QuickSwitcherResult.joinChannel(
    this.joinChannel, {
    ChatPlatform platform = ChatPlatform.twitch,
  }) : tabIndex = null,
       joinPlatform = platform;

  final int? tabIndex;
  final String? joinChannel;
  final ChatPlatform? joinPlatform;
}

/// Pure fuzzy matching scorer for channel quick-switcher.
/// Returns a positive score when [query] matches [target] as a subsequence,
/// or `null` when it does not match.
int? fuzzyMatchScore(String query, String target) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return 1;
  final t = target.toLowerCase();
  if (t == q) return 1000;
  if (t.startsWith(q)) return 500 + (100 - (t.length - q.length).clamp(0, 99));

  var qi = 0;
  var score = 0;
  var streak = 0;
  for (var ti = 0; ti < t.length && qi < q.length; ti++) {
    if (t.codeUnitAt(ti) == q.codeUnitAt(qi)) {
      qi++;
      streak++;
      score += 10 + streak * 6;
      if (ti == 0 ||
          t.codeUnitAt(ti - 1) == 0x5F ||
          t.codeUnitAt(ti - 1) == 0x20 ||
          t.codeUnitAt(ti - 1) == 0x2D) {
        score += 15;
      }
    } else {
      streak = 0;
    }
  }
  if (qi < q.length) return null;
  return score - (t.length - q.length);
}

/// Ctrl+K fuzzy quick switcher over open channel tabs (with quick join option).
class QuickSwitcherDialog extends StatefulWidget {
  const QuickSwitcherDialog({
    super.key,
    required this.tabs,
    required this.activeIndex,
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;

  @override
  State<QuickSwitcherDialog> createState() => _QuickSwitcherDialogState();
}

class _QuickSwitcherDialogState extends State<QuickSwitcherDialog> {
  final TextEditingController _queryCtrl = TextEditingController();
  final SmoothScrollController _listScrollCtrl = SmoothScrollController();
  final FocusNode _inputFocus = FocusNode();
  int _selected = 0;

  @override
  void initState() {
    super.initState();
    _queryCtrl.addListener(() {
      setState(() => _selected = 0);
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _listScrollCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  List<({int tabIndex, ChannelTabSession tab, int score})> _filteredTabs() {
    final q = _queryCtrl.text.trim();
    final matches = <({int tabIndex, ChannelTabSession tab, int score})>[];
    for (var i = 0; i < widget.tabs.length; i++) {
      final tab = widget.tabs[i];
      final display = tab.streamInfo?.displayName ?? tab.channel;
      final s1 = fuzzyMatchScore(q, tab.channel);
      final s2 = fuzzyMatchScore(q, display);
      final s3 = fuzzyMatchScore(q, '${tab.platform.name} ${tab.channel}');
      final best = <int>[?s1, ?s2, ?s3];
      if (best.isEmpty) continue;
      best.sort();
      var score = best.last;
      if (q.isEmpty) {
        // Favor tabs with mentions/unread/live when query is empty.
        if (tab.unreadMentions > 0) score += 200;
        if (tab.unreadMessages > 0) score += 80;
        if (tab.streamInfo?.isLive == true) score += 40;
      }
      matches.add((tabIndex: i, tab: tab, score: score));
    }
    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches;
  }

  void _confirm(
    List<({int tabIndex, ChannelTabSession tab, int score})> items,
  ) {
    final q = _queryCtrl.text.trim().replaceFirst('#', '');
    if (items.isNotEmpty && _selected < items.length) {
      Navigator.of(
        context,
      ).pop(QuickSwitcherResult.selectTab(items[_selected].tabIndex));
      return;
    }
    if (q.isNotEmpty) {
      Navigator.of(context).pop(QuickSwitcherResult.joinChannel(q));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;
    final items = _filteredTabs();
    final q = _queryCtrl.text.trim().replaceFirst('#', '');
    final showQuickJoin =
        q.isNotEmpty &&
        !items.any(
          (e) => e.tab.channel.toLowerCase() == q.toLowerCase(),
        );
    final totalOptions = items.length + (showQuickJoin ? 1 : 0);

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 460),
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
            if (totalOptions > 0 &&
                event.logicalKey == LogicalKeyboardKey.arrowDown) {
              setState(() => _selected = (_selected + 1) % totalOptions);
              return KeyEventResult.handled;
            }
            if (totalOptions > 0 &&
                event.logicalKey == LogicalKeyboardKey.arrowUp) {
              setState(
                () => _selected = (_selected - 1 + totalOptions) % totalOptions,
              );
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter) {
              _confirm(items);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                child: EchoChatTextField(
                  controller: _queryCtrl,
                  focusNode: _inputFocus,
                  autofocus: true,
                  hintText: l10n.quickSwitcherHint,
                  prefixIcon: const Icon(
                    FluentIcons.search_20_regular,
                    size: 20,
                  ),
                  suffixIcon: EchoChatAnimatedSwitcher(
                    useFastDuration: true,
                    scaleBegin: 0.7,
                    child: _queryCtrl.text.isNotEmpty
                        ? IconButton(
                            key: const ValueKey<bool>(true),
                            onPressed: _queryCtrl.clear,
                            icon: const Icon(
                              FluentIcons.dismiss_16_regular,
                              size: 16,
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                ),
              ),
              Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
              Flexible(
                child: EchoChatAnimatedSize(
                  useFastDuration: true,
                  child: EchoChatAnimatedSwitcher(
                    useFastDuration: true,
                    alignment: Alignment.topCenter,
                    child: totalOptions == 0
                        ? Padding(
                            key: const ValueKey<String>('qs-empty'),
                            padding: const EdgeInsets.all(24),
                            child: Center(
                              child: Text(
                                l10n.quickSwitcherEmpty,
                                style: TextStyle(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          )
                        : ListView.builder(
                            key: const ValueKey<String>('qs-list'),
                            controller: _listScrollCtrl,
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(8),
                            itemCount: totalOptions,
                            itemBuilder: (context, index) {
                              final selected = index == _selected;
                              if (index >= items.length) {
                                return ListTile(
                                  selected: selected,
                                  selectedTileColor: scheme.secondaryContainer
                                      .withValues(alpha: 0.7),
                                  shape: EchoChatSizing.tileShape(),
                                  contentPadding: EchoChatSizing.tilePadding,
                                  leading: const EchoChatLeadingIcon(
                                    icon: FluentIcons.add_circle_20_regular,
                                  ),
                                  title: Text(
                                    l10n.quickSwitcherJoinChannel(q),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onTap: () => Navigator.of(
                                    context,
                                  ).pop(QuickSwitcherResult.joinChannel(q)),
                                );
                              }

                              final entry = items[index];
                              final tab = entry.tab;
                              final isLive = tab.streamInfo?.isLive ?? false;
                              final isActive =
                                  entry.tabIndex == widget.activeIndex;
                              final accent = tab.platform == ChatPlatform.kick
                                  ? ext.kickAccent
                                  : ext.twitchAccent;
                              final displayName =
                                  tab.streamInfo?.displayName.isNotEmpty == true
                                  ? tab.streamInfo!.displayName
                                  : tab.channel;
                              final avatarUrl = tab.streamInfo?.avatarUrl;

                              return ListTile(
                                key: ValueKey<String>('qs-${tab.id}'),
                                selected: selected,
                                selectedTileColor: scheme.secondaryContainer
                                    .withValues(alpha: 0.7),
                                shape: EchoChatSizing.tileShape(),
                                contentPadding: EchoChatSizing.tilePadding,
                                  leading: Stack(
                                    clipBehavior: Clip.none,
                                    children: <Widget>[
                                      CircleAvatar(
                                        radius: 15,
                                        backgroundColor: accent.withValues(
                                          alpha: 0.2,
                                        ),
                                        backgroundImage:
                                            avatarUrl != null &&
                                                avatarUrl.isNotEmpty
                                            ? NetworkImage(avatarUrl)
                                            : null,
                                        child:
                                            avatarUrl == null ||
                                                avatarUrl.isEmpty
                                            ? Text(
                                                displayName[0].toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: accent,
                                                ),
                                              )
                                            : null,
                                      ),
                                      if (isLive)
                                        Positioned(
                                          right: -1,
                                          bottom: -1,
                                          child: Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFF3B30),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: scheme.surface,
                                                width: 1.2,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  title: Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          displayName,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: isActive
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          tab.platform == ChatPlatform.kick
                                              ? 'Kick'
                                              : 'Twitch',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  subtitle:
                                      tab.streamInfo?.title.isNotEmpty == true
                                      ? Text(
                                          tab.streamInfo!.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                          ),
                                        )
                                      : null,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      if (tab.unreadMentions > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.error,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            '@${tab.unreadMentions}',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: scheme.onError,
                                            ),
                                          ),
                                        )
                                      else if (tab.unreadMessages > 0)
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: scheme.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      if (entry.tabIndex < 9) ...<Widget>[
                                        const SizedBox(width: 8),
                                        Text(
                                          'Ctrl+${entry.tabIndex + 1}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: scheme.onSurfaceVariant,
                                            fontFeatures: const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  onTap: () => Navigator.of(context).pop(
                                    QuickSwitcherResult.selectTab(
                                      entry.tabIndex,
                                    ),
                                  ),
                              );
                            },
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
