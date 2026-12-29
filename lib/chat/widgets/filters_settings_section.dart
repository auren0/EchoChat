import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_filters.dart';
import '../models/chat_message.dart';
import '../state/echochat_providers.dart';
import 'echochat_text_field.dart';

/// Complete Filters, Ignore List, Banwords, Blocked Terms Sync, and JSON
/// Import/Export settings page body.
class FiltersSettingsSection extends ConsumerStatefulWidget {
  const FiltersSettingsSection({super.key});

  @override
  ConsumerState<FiltersSettingsSection> createState() =>
      _FiltersSettingsSectionState();
}

class _FiltersSettingsSectionState
    extends ConsumerState<FiltersSettingsSection> {
  final TextEditingController _rulePatternCtrl = TextEditingController();
  final TextEditingController _ruleChannelCtrl = TextEditingController();
  FilterMatchType _ruleMatchType = FilterMatchType.phrase;
  FilterAction _ruleAction = FilterAction.highlight;
  Color _ruleColor = const Color(0xFFF59E0B);

  final TextEditingController _ignoreUserCtrl = TextEditingController();
  final TextEditingController _banwordCtrl = TextEditingController();
  final TextEditingController _banwordChannelCtrl = TextEditingController();
  BanwordAction _banwordAction = BanwordAction.replaceStars;
  bool _banwordRegex = false;

  bool _syncingBlocked = false;
  String? _statusMsg;
  bool _statusError = false;

  static const List<Color> _highlightColors = <Color>[
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFFA855F7),
    Color(0xFFEC4899),
  ];

  @override
  void dispose() {
    _rulePatternCtrl.dispose();
    _ruleChannelCtrl.dispose();
    _ignoreUserCtrl.dispose();
    _banwordCtrl.dispose();
    _banwordChannelCtrl.dispose();
    super.dispose();
  }

  void _addRule(ChatFilterConfig current) {
    final pattern = _rulePatternCtrl.text.trim();
    if (pattern.isEmpty) return;
    if (_ruleMatchType == FilterMatchType.regex) {
      try {
        RegExp(pattern);
      } catch (e) {
        setState(() {
          _statusError = true;
          _statusMsg = 'Invalid regex: $e';
        });
        return;
      }
    }
    final ch = _ruleChannelCtrl.text.trim().toLowerCase().replaceFirst('#', '');
    final rule = ChatFilterRule(
      id: 'rule_${DateTime.now().microsecondsSinceEpoch}',
      pattern: pattern,
      matchType: _ruleMatchType,
      action: _ruleAction,
      highlightColorValue: _ruleAction == FilterAction.highlight
          ? _ruleColor.toARGB32()
          : null,
      channel: ch.isEmpty ? null : ch,
    );
    ref
        .read(settingsProvider.notifier)
        .setFilters(
          current.copyWith(rules: <ChatFilterRule>[rule, ...current.rules]),
        );
    _rulePatternCtrl.clear();
    setState(() {
      _statusError = false;
      _statusMsg = null;
    });
  }

  void _addIgnoredUser(ChatFilterConfig current) {
    final user = _ignoreUserCtrl.text
        .trim()
        .toLowerCase()
        .replaceFirst('@', '');
    if (user.isEmpty || current.ignoredUsers.contains(user)) return;
    ref
        .read(settingsProvider.notifier)
        .setFilters(
          current.copyWith(
            ignoredUsers: <String>[user, ...current.ignoredUsers],
          ),
        );
    _ignoreUserCtrl.clear();
  }

  void _addBanword(ChatFilterConfig current) {
    final term = _banwordCtrl.text.trim();
    if (term.isEmpty) return;
    if (_banwordRegex) {
      try {
        RegExp(term);
      } catch (e) {
        setState(() {
          _statusError = true;
          _statusMsg = 'Invalid regex: $e';
        });
        return;
      }
    }
    final ch = _banwordChannelCtrl.text
        .trim()
        .toLowerCase()
        .replaceFirst('#', '');
    final entry = BanwordEntry(
      id: 'bw_${DateTime.now().microsecondsSinceEpoch}',
      term: term,
      action: _banwordAction,
      isRegex: _banwordRegex,
      channel: ch.isEmpty ? null : ch,
    );
    ref
        .read(settingsProvider.notifier)
        .setFilters(
          current.copyWith(
            banwords: <BanwordEntry>[entry, ...current.banwords],
          ),
        );
    _banwordCtrl.clear();
    setState(() {
      _statusError = false;
      _statusMsg = null;
    });
  }

  Future<void> _syncBlockedTerms() async {
    final activeTab = ref.read(chatSessionProvider).activeTab;
    if (activeTab == null || activeTab.platform != ChatPlatform.twitch) {
      setState(() {
        _statusError = true;
        _statusMsg = context.l10n.filtersOpenTwitchChannelFirst;
      });
      return;
    }
    setState(() {
      _syncingBlocked = true;
      _statusMsg = null;
    });
    final res = await ref
        .read(chatSessionProvider.notifier)
        .syncChannelBlockedTerms(activeTab);
    if (!mounted) return;
    setState(() {
      _syncingBlocked = false;
      _statusError = !res.ok;
      _statusMsg = res.message;
    });
  }

  Future<void> _exportJson(ChatFilterConfig config) async {
    final jsonText = config.exportJson();
    await Clipboard.setData(ClipboardData(text: jsonText));
    if (!mounted) return;
    setState(() {
      _statusError = false;
      _statusMsg = context.l10n.filtersExportedClipboard;
    });
  }

  Future<void> _openImportDialog() async {
    final l10n = context.l10n;
    final ctrl = TextEditingController();
    final imported = await EchoChatMotion.showAnimatedDialog<ChatFilterConfig>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.filtersImportJson),
        content: SizedBox(
          width: 440,
          child: EchoChatTextField(
            controller: ctrl,
            maxLines: 8,
            hintText: '{"rules": [], "ignoredUsers": [], "banwords": []}',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              try {
                final cfg = ChatFilterConfig.importJson(ctrl.text);
                Navigator.of(ctx).pop(cfg);
              } catch (e) {
                EchoChatMotion.showToast(
                  ctx,
                  '${l10n.filtersImportError}: $e',
                  isError: true,
                );
              }
            },
            child: Text(l10n.filtersImportAction),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (imported == null || !mounted) return;
    ref.read(settingsProvider.notifier).setFilters(imported);
    setState(() {
      _statusError = false;
      _statusMsg = l10n.filtersImportedSuccess;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final filters = ref.watch(settingsProvider.select((s) => s.filters));
    final notifier = ref.read(settingsProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoChatAnimatedReveal(
          visible: _statusMsg != null,
          useFastDuration: true,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _statusError
                  ? scheme.errorContainer.withValues(alpha: 0.45)
                  : scheme.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _statusMsg ?? '',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _statusError
                    ? scheme.onErrorContainer
                    : scheme.onPrimaryContainer,
              ),
            ),
          ),
        ),

        // 1. Filter Rules Card
        _SubCard(
          title: l10n.filtersRulesTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  for (final mt in FilterMatchType.values)
                    ChoiceChip(
                      label: Text(_matchTypeLabel(mt, l10n)),
                      selected: _ruleMatchType == mt,
                      onSelected: (_) => setState(() => _ruleMatchType = mt),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  for (final act in FilterAction.values)
                    ChoiceChip(
                      label: Text(_actionLabel(act, l10n)),
                      selected: _ruleAction == act,
                      onSelected: (_) => setState(() => _ruleAction = act),
                    ),
                ],
              ),
              EchoChatAnimatedReveal(
                visible: _ruleAction == FilterAction.highlight,
                useFastDuration: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    children: <Widget>[
                      for (final c in _highlightColors)
                        GestureDetector(
                          onTap: () => setState(() => _ruleColor = c),
                          child: AnimatedContainer(
                            duration: motion.fast,
                            curve: motion.curve,
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _ruleColor.toARGB32() == c.toARGB32()
                                    ? scheme.onSurface
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 2,
                    child: EchoChatTextField(
                      controller: _rulePatternCtrl,
                      hintText: l10n.filtersPatternHint,
                      onSubmitted: (_) => _addRule(filters),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: EchoChatTextField(
                      controller: _ruleChannelCtrl,
                      hintText: l10n.filtersChannelOptionalHint,
                      onSubmitted: (_) => _addRule(filters),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _addRule(filters),
                    style: EchoChatSizing.rowButtonStyle(
                      height: EchoChatSizing.inputHeight,
                      radius: EchoChatSizing.inputRadius,
                    ),
                    icon: const Icon(FluentIcons.add_20_regular, size: 20),
                    label: Text(l10n.addLabel),
                  ),
                ],
              ),
              EchoChatAnimatedSize(
                useFastDuration: true,
                child: filters.rules.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (final rule in filters.rules)
                              EchoChatAnimatedEntrance(
                                key: ValueKey<String>('rule-${rule.id}'),
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: ListTile(
                                    shape: EchoChatSizing.tileShape(),
                                    contentPadding: EchoChatSizing.tilePadding,
                                    tileColor: scheme.surfaceContainerHigh
                                        .withValues(alpha: 0.45),
                                    leading:
                                        rule.action == FilterAction.highlight
                                        ? EchoChatLeadingIcon(
                                            icon: FluentIcons.sparkle_20_filled,
                                            color:
                                                rule.highlightColor ??
                                                const Color(0xFFF59E0B),
                                            backgroundColor:
                                                (rule.highlightColor ??
                                                        const Color(0xFFF59E0B))
                                                    .withValues(alpha: 0.16),
                                          )
                                        : const EchoChatLeadingIcon(
                                            icon: FluentIcons.filter_20_regular,
                                          ),
                                    title: Text(
                                      rule.pattern,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${_matchTypeLabel(rule.matchType, l10n)} · '
                                      '${_actionLabel(rule.action, l10n)} · '
                                      '${rule.isGlobal ? l10n.filtersGlobalScope : "#${rule.channel}"}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Switch(
                                          value: rule.enabled,
                                          onChanged: (v) {
                                            final next = filters.rules
                                                .map(
                                                  (r) => r.id == rule.id
                                                      ? r.copyWith(enabled: v)
                                                      : r,
                                                )
                                                .toList(growable: false);
                                            notifier.setFilters(
                                              filters.copyWith(rules: next),
                                            );
                                          },
                                        ),
                                        IconButton(
                                          onPressed: () {
                                            final next = filters.rules
                                                .where((r) => r.id != rule.id)
                                                .toList(growable: false);
                                            notifier.setFilters(
                                              filters.copyWith(rules: next),
                                            );
                                          },
                                          icon: const Icon(
                                            FluentIcons.delete_20_regular,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Ignore List Card
        _SubCard(
          title: l10n.filtersIgnoreListTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: EchoChatTextField(
                      controller: _ignoreUserCtrl,
                      hintText: l10n.filtersIgnoreHint,
                      onSubmitted: (_) => _addIgnoredUser(filters),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _addIgnoredUser(filters),
                    style: EchoChatSizing.rowButtonStyle(
                      height: EchoChatSizing.inputHeight,
                      radius: EchoChatSizing.inputRadius,
                    ),
                    icon: const Icon(
                      FluentIcons.person_prohibited_20_regular,
                      size: 20,
                    ),
                    label: Text(l10n.addLabel),
                  ),
                ],
              ),
              EchoChatAnimatedSize(
                useFastDuration: true,
                child: filters.ignoredUsers.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final user in filters.ignoredUsers)
                              EchoChatAnimatedEntrance(
                                key: ValueKey<String>('ignored-$user'),
                                scaleBegin: 0.85,
                                slideOffset: null,
                                child: InputChip(
                                  label: Text('@$user'),
                                  onDeleted: () {
                                    final next = filters.ignoredUsers
                                        .where((u) => u != user)
                                        .toList(growable: false);
                                    notifier.setFilters(
                                      filters.copyWith(ignoredUsers: next),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Local Banwords + Mod Blocked Terms Sync Card
        _SubCard(
          title: l10n.filtersBanwordsTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  ChoiceChip(
                    label: Text(l10n.banwordReplaceStars),
                    selected: _banwordAction == BanwordAction.replaceStars,
                    onSelected: (_) => setState(
                      () => _banwordAction = BanwordAction.replaceStars,
                    ),
                  ),
                  ChoiceChip(
                    label: Text(l10n.banwordHideMessage),
                    selected: _banwordAction == BanwordAction.hide,
                    onSelected: (_) =>
                        setState(() => _banwordAction = BanwordAction.hide),
                  ),
                  FilterChip(
                    label: const Text('Regex'),
                    selected: _banwordRegex,
                    onSelected: (v) => setState(() => _banwordRegex = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 2,
                    child: EchoChatTextField(
                      controller: _banwordCtrl,
                      hintText: l10n.filtersBanwordHint,
                      onSubmitted: (_) => _addBanword(filters),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: EchoChatTextField(
                      controller: _banwordChannelCtrl,
                      hintText: l10n.filtersChannelOptionalHint,
                      onSubmitted: (_) => _addBanword(filters),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _addBanword(filters),
                    style: EchoChatSizing.rowButtonStyle(
                      height: EchoChatSizing.inputHeight,
                      radius: EchoChatSizing.inputRadius,
                    ),
                    icon: const Icon(FluentIcons.add_20_regular, size: 20),
                    label: Text(l10n.addLabel),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                shape: EchoChatSizing.tileShape(),
                contentPadding: EchoChatSizing.tilePadding,
                secondary: const EchoChatLeadingIcon(
                  icon: FluentIcons.arrow_sync_20_regular,
                ),
                title: Text(
                  l10n.filtersSyncBlockedTerms,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  l10n.filtersSyncBlockedTermsDesc,
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: filters.syncBlockedTermsForMod,
                onChanged: (v) => notifier.setFilters(
                  filters.copyWith(syncBlockedTermsForMod: v),
                ),
              ),
              EchoChatAnimatedReveal(
                visible: filters.syncBlockedTermsForMod,
                useFastDuration: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: _syncingBlocked ? null : _syncBlockedTerms,
                      icon: EchoChatSpinningIcon(
                        icon: FluentIcons.arrow_sync_20_regular,
                        spinning: _syncingBlocked,
                        size: 20,
                      ),
                      label: Text(l10n.filtersSyncNow),
                    ),
                  ),
                ),
              ),
              EchoChatAnimatedSize(
                useFastDuration: true,
                child: filters.banwords.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (final bw in filters.banwords)
                              EchoChatAnimatedEntrance(
                                key: ValueKey<String>('bw-${bw.id}'),
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: ListTile(
                                    shape: EchoChatSizing.tileShape(),
                                    contentPadding: EchoChatSizing.tilePadding,
                                    tileColor: scheme.surfaceContainerHigh
                                        .withValues(alpha: 0.45),
                                    leading: const EchoChatLeadingIcon(
                                      icon: FluentIcons.prohibited_20_regular,
                                    ),
                                    title: Text(
                                      bw.term,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${bw.action == BanwordAction.hide ? l10n.banwordHideMessage : l10n.banwordReplaceStars}'
                                      '${bw.isRegex ? " · Regex" : ""}'
                                      ' · ${bw.isGlobal ? l10n.filtersGlobalScope : "#${bw.channel}"}'
                                      '${bw.twitchTermId != null ? " · Twitch" : ""}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: IconButton(
                                      onPressed: () {
                                        final next = filters.banwords
                                            .where((b) => b.id != bw.id)
                                            .toList(growable: false);
                                        notifier.setFilters(
                                          filters.copyWith(banwords: next),
                                        );
                                      },
                                      icon: const Icon(
                                        FluentIcons.delete_20_regular,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4. Import / Export JSON Card
        _SubCard(
          title: l10n.filtersJsonTitle,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.tonalIcon(
                onPressed: () => _exportJson(filters),
                icon: const Icon(FluentIcons.arrow_upload_20_regular, size: 20),
                label: Text(l10n.filtersExportJson),
              ),
              OutlinedButton.icon(
                onPressed: _openImportDialog,
                icon: const Icon(
                  FluentIcons.arrow_download_20_regular,
                  size: 20,
                ),
                label: Text(l10n.filtersImportJson),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _matchTypeLabel(FilterMatchType t, AppLocalizations l10n) =>
      switch (t) {
        FilterMatchType.user => l10n.filterTypeUser,
        FilterMatchType.phrase => l10n.filterTypePhrase,
        FilterMatchType.regex => 'Regex',
        FilterMatchType.badge => l10n.filterTypeBadge,
      };

  String _actionLabel(FilterAction a, AppLocalizations l10n) => switch (a) {
    FilterAction.hide => l10n.filterActionHide,
    FilterAction.highlight => l10n.filterActionHighlight,
    FilterAction.sound => l10n.filterActionSound,
    FilterAction.muteMentions => l10n.filterActionMuteMentions,
  };
}

class _SubCard extends StatelessWidget {
  const _SubCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EchoChatSizing.cardRadius),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              title,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
