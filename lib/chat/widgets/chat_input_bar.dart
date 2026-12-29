import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../models/chatter_list.dart';
import '../models/emote.dart';
import '../services/slash_command_service.dart';
import '../services/twitch_helix_service.dart';
import 'echochat_text_field.dart';

class _AutocompleteItem {
  const _AutocompleteItem.emote(this.emote) : username = null, command = null;
  const _AutocompleteItem.user(this.username) : emote = null, command = null;
  const _AutocompleteItem.command(this.command) : emote = null, username = null;

  final ChatEmote? emote;
  final String? username;
  final SlashCommandSpec? command;

  String get insertText => emote != null
      ? emote!.code
      : command != null
      ? '/${command!.name}'
      : '@$username';
}

/// Chat input bar with live Tab/arrow autocomplete for emotes & `@users`,
/// reply preview banner, emote picker trigger, and sign-in prompt when anonymous.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.channelName,
    required this.platform,
    required this.isAuthenticated,
    required this.availableEmotes,
    required this.recentUsers,
    required this.emoteCache,
    required this.emoteClock,
    required this.onSend,
    required this.onToggleEmotePicker,
    required this.onRequestSignIn,
    this.replyingTo,
    this.onCancelReply,
    this.channelPoints,
    this.onClaimBonusPoints,
    this.ownRole = ChatterRole.chatter,
    this.isOwnSubscriber = false,
    this.controller,
    this.hotkeys = const HotkeyBindings(),
    this.emotePickerTapGroupId,
  });

  final String channelName;
  final ChatPlatform platform;
  final bool isAuthenticated;
  final List<ChatEmote> availableEmotes;
  final Iterable<String> recentUsers;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final ValueChanged<String> onSend;
  final VoidCallback onToggleEmotePicker;
  final VoidCallback onRequestSignIn;
  final ChatMessage? replyingTo;
  final VoidCallback? onCancelReply;
  final ChannelPointsState? channelPoints;
  final VoidCallback? onClaimBonusPoints;
  final ChatterRole ownRole;
  final bool isOwnSubscriber;
  final TextEditingController? controller;
  final HotkeyBindings hotkeys;
  final Object? emotePickerTapGroupId;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  late final TextEditingController _ctrl =
      widget.controller ?? TextEditingController();
  final FocusNode _focusNode = FocusNode();

  List<_AutocompleteItem> _suggestions = const <_AutocompleteItem>[];
  int _selectedSuggestion = 0;

  // Sent-message history recall (Up/Down)
  final List<String> _sentHistory = <String>[];
  int _historyIndex = -1; // -1 = editing live draft
  String _draftBeforeHistory = '';

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_updateSuggestions);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_updateSuggestions);
    if (widget.controller == null) _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  ({int start, int end, String token})? _currentWordSpan() {
    final text = _ctrl.text;
    final sel = _ctrl.selection;
    final cursor = sel.isValid ? sel.baseOffset : text.length;
    if (cursor <= 0 || cursor > text.length) return null;
    var start = cursor;
    while (start > 0 && text.codeUnitAt(start - 1) != 0x20) {
      start--;
    }
    final token = text.substring(start, cursor);
    if (token.isEmpty) return null;
    return (start: start, end: cursor, token: token);
  }

  void _updateSuggestions() {
    final span = _currentWordSpan();
    if (span == null) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = const <_AutocompleteItem>[]);
      }
      return;
    }

    final token = span.token;
    final results = <_AutocompleteItem>[];

    if (span.start == 0 && token.startsWith('/')) {
      for (final cmd in SlashCommandService.match(token)) {
        results.add(_AutocompleteItem.command(cmd));
      }
    } else if (token.startsWith('@')) {
      final q = token.substring(1).toLowerCase();
      for (final user in widget.recentUsers) {
        if (q.isEmpty || user.toLowerCase().startsWith(q)) {
          results.add(_AutocompleteItem.user(user));
          if (results.length >= 8) break;
        }
      }
    } else if (token.length >= 2) {
      final q = token.toLowerCase();
      final prefixMatches = <ChatEmote>[];
      final containsMatches = <ChatEmote>[];
      for (final e in widget.availableEmotes) {
        final lower = e.code.toLowerCase();
        if (lower.startsWith(q)) {
          prefixMatches.add(e);
        } else if (lower.contains(q)) {
          containsMatches.add(e);
        }
      }
      for (final e in prefixMatches) {
        results.add(_AutocompleteItem.emote(e));
        if (results.length >= 8) break;
      }
      for (final e in containsMatches) {
        if (results.length >= 8) break;
        results.add(_AutocompleteItem.emote(e));
      }
    }

    setState(() {
      _suggestions = results;
      _selectedSuggestion = 0;
    });
  }

  void _applySuggestion(_AutocompleteItem item) {
    final span = _currentWordSpan();
    if (span == null) return;
    final text = _ctrl.text;
    final inserted = '${item.insertText} ';
    final updated =
        text.substring(0, span.start) + inserted + text.substring(span.end);
    _ctrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: span.start + inserted.length),
    );
    setState(() => _suggestions = const <_AutocompleteItem>[]);
    _focusNode.requestFocus();
  }

  void _submit() {
    if (_suggestions.isNotEmpty && _selectedSuggestion < _suggestions.length) {
      // Allow Enter to send directly; Tab completes!
    }
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    if (_sentHistory.isEmpty || _sentHistory.last != text) {
      _sentHistory.add(text);
      if (_sentHistory.length > 100) _sentHistory.removeAt(0);
    }
    _historyIndex = -1;
    _draftBeforeHistory = '';
    widget.onSend(text);
    _ctrl.clear();
    setState(() => _suggestions = const <_AutocompleteItem>[]);
    _focusNode.requestFocus();
  }

  bool _recallHistory({required bool older}) {
    if (_sentHistory.isEmpty) return false;
    final sel = _ctrl.selection;
    final text = _ctrl.text;
    // Only intercept Up on first line, Down on last line so multiline editing works.
    if (sel.isValid && text.contains('\n')) {
      final cursor = sel.baseOffset.clamp(0, text.length);
      if (older && text.substring(0, cursor).contains('\n')) return false;
      if (!older && text.substring(cursor).contains('\n')) return false;
    }

    if (older) {
      if (_historyIndex == -1) {
        _draftBeforeHistory = text;
        _historyIndex = _sentHistory.length - 1;
      } else if (_historyIndex > 0) {
        _historyIndex--;
      } else {
        return true;
      }
      final recalled = _sentHistory[_historyIndex];
      _ctrl.value = TextEditingValue(
        text: recalled,
        selection: TextSelection.collapsed(offset: recalled.length),
      );
      return true;
    } else {
      if (_historyIndex == -1) return false;
      if (_historyIndex < _sentHistory.length - 1) {
        _historyIndex++;
        final recalled = _sentHistory[_historyIndex];
        _ctrl.value = TextEditingValue(
          text: recalled,
          selection: TextSelection.collapsed(offset: recalled.length),
        );
      } else {
        _historyIndex = -1;
        _ctrl.value = TextEditingValue(
          text: _draftBeforeHistory,
          selection: TextSelection.collapsed(
            offset: _draftBeforeHistory.length,
          ),
        );
      }
      return true;
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    // Let Ctrl/Alt/Meta global shortcuts bubble up to HomeScreen.
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_suggestions.isNotEmpty) {
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        _applySuggestion(_suggestions[_selectedSuggestion]);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        setState(
          () => _selectedSuggestion =
              (_selectedSuggestion + 1) % _suggestions.length,
        );
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        setState(
          () => _selectedSuggestion =
              (_selectedSuggestion - 1 + _suggestions.length) %
              _suggestions.length,
        );
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() => _suggestions = const <_AutocompleteItem>[]);
        return KeyEventResult.handled;
      }
    } else {
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        if (_recallHistory(older: true)) return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        if (_recallHistory(older: false)) return KeyEventResult.handled;
      }
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (!HardwareKeyboard.instance.isShiftPressed) {
        _submit();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final canSend =
        widget.platform == ChatPlatform.twitch && widget.isAuthenticated;

    return Container(
      decoration: BoxDecoration(
        color: ripple.tabBarSurface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Live autocomplete popup (vertical list for /commands, compact row for emotes/@users)
          EchoChatAnimatedSize(
            useFastDuration: true,
            alignment: Alignment.bottomCenter,
            child: _suggestions.isNotEmpty && _suggestions.first.command != null
                ? Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(maxHeight: 240),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: SmoothScrollControllerBuilder(
                      builder: (context, scrollCtrl) => ListView.builder(
                        controller: scrollCtrl,
                        shrinkWrap: true,
                        itemCount: _suggestions.length,
                      itemBuilder: (context, i) {
                        final cmd = _suggestions[i].command!;
                        final selected = i == _selectedSuggestion;
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _applySuggestion(_suggestions[i]),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? scheme.primaryContainer
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: <Widget>[
                                Text(
                                  cmd.usage,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: selected
                                        ? scheme.onPrimaryContainer
                                        : scheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    cmd.description(l10n),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: selected
                                          ? scheme.onPrimaryContainer
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      ),
                    ),
                  )
                : _suggestions.isNotEmpty
                ? Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (var i = 0; i < _suggestions.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _applySuggestion(_suggestions[i]),
                                child: AnimatedContainer(
                                  duration: motion.fast,
                                  curve: motion.curve,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: i == _selectedSuggestion
                                        ? scheme.primaryContainer
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      if (_suggestions[i].emote != null) ...<Widget>[
                                        CachedEmoteWidget(
                                          url: _suggestions[i].emote!.url,
                                          cacheKey:
                                              _suggestions[i].emote!.cacheKey,
                                          fallbackCode:
                                              _suggestions[i].emote!.code,
                                          cache: widget.emoteCache,
                                          clock: widget.emoteClock,
                                          height: 20,
                                          aspectRatio:
                                              _suggestions[i].emote!.aspectRatio,
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      Text(
                                        _suggestions[i].insertText,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: i == _selectedSuggestion
                                              ? scheme.onPrimaryContainer
                                              : scheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            l10n.tabToComplete,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          // Reply banner (animated expand/collapse)
          EchoChatAnimatedReveal(
            visible: widget.replyingTo != null,
            useFastDuration: true,
            alignment: Alignment.bottomCenter,
            slideOffset: const Offset(0, 0.15),
            child: widget.replyingTo == null
                ? const SizedBox.shrink()
                : Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FluentIcons.arrow_reply_20_regular,
                          size: 16,
                          color: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.replyingTo(
                              widget.replyingTo!.displayName,
                              widget.replyingTo!.rawText,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: widget.onCancelReply,
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(
                              FluentIcons.dismiss_20_regular,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          // Input row — uniform 48px height, r=14, aligned centers; grows up to 4 lines
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (widget.channelPoints != null) ...<Widget>[
                _ChannelPointsChip(
                  points: widget.channelPoints!,
                  onClaimBonus: widget.onClaimBonusPoints,
                ),
                const SizedBox(width: 8),
              ],
              if (canSend &&
                  (widget.ownRole != ChatterRole.chatter ||
                      widget.isOwnSubscriber)) ...<Widget>[
                _OwnRoleChip(
                  role: widget.ownRole,
                  isSubscriber: widget.isOwnSubscriber,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Focus(
                  onKeyEvent: _handleKey,
                  child: EchoChatTextField(
                    controller: _ctrl,
                    focusNode: _focusNode,
                    enabled: canSend,
                    maxLength: 500,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    hintText: widget.platform == ChatPlatform.kick
                        ? l10n.kickReadOnlyHint
                        : canSend
                        ? l10n.sendMessageHint(widget.channelName)
                        : l10n.readOnlySignInHint(widget.channelName),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TapRegion(
                groupId: widget.emotePickerTapGroupId,
                child: IconButton.filledTonal(
                  onPressed: widget.onToggleEmotePicker,
                  tooltip: EchoChatHotkeys.formatTooltip(
                    l10n.emotePickerTooltip,
                    widget.hotkeys.bindingFor(HotkeyAction.emotePicker),
                  ),
                  style: EchoChatSizing.rowIconButtonStyle(
                    size: EchoChatSizing.inputHeight,
                    radius: EchoChatSizing.inputRadius,
                  ),
                  icon: const Icon(FluentIcons.emoji_20_regular, size: 22),
                ),
              ),
              const SizedBox(width: 8),
              if (canSend)
                FilledButton.icon(
                  onPressed: _submit,
                  style: EchoChatSizing.rowButtonStyle(
                    height: EchoChatSizing.inputHeight,
                    radius: EchoChatSizing.inputRadius,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  icon: const Icon(FluentIcons.send_20_regular, size: 20),
                  label: Text(l10n.send),
                )
              else if (widget.platform == ChatPlatform.twitch)
                FilledButton.tonalIcon(
                  onPressed: widget.onRequestSignIn,
                  style: EchoChatSizing.rowButtonStyle(
                    height: EchoChatSizing.inputHeight,
                    radius: EchoChatSizing.inputRadius,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  icon: const Icon(FluentIcons.arrow_enter_20_regular, size: 20),
                  label: Text(l10n.signIn),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OwnRoleChip extends StatelessWidget {
  const _OwnRoleChip({required this.role, required this.isSubscriber});

  final ChatterRole role;
  final bool isSubscriber;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (IconData icon, Color color, String tooltip) = switch (role) {
      ChatterRole.broadcaster => (
        FluentIcons.video_person_20_filled,
        const Color(0xFFFF453A),
        l10n.chattersRoleBroadcaster,
      ),
      ChatterRole.staff => (
        FluentIcons.wrench_20_filled,
        const Color(0xFFFF9F0A),
        l10n.chattersRoleStaff,
      ),
      ChatterRole.moderator => (
        FluentIcons.shield_20_filled,
        const Color(0xFF30D158),
        l10n.chattersRoleModerators,
      ),
      ChatterRole.vip => (
        FluentIcons.diamond_20_filled,
        const Color(0xFFFF375F),
        l10n.chattersRoleVips,
      ),
      ChatterRole.chatter => (
        FluentIcons.star_20_filled,
        Theme.of(context).colorScheme.primary,
        'Subscriber',
      ),
    };
    return Tooltip(
      message: tooltip,
      child: Container(
        key: ValueKey<String>('input-role-${role.name}'),
        width: EchoChatSizing.inputHeight,
        height: EchoChatSizing.inputHeight,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
          border: Border.all(color: color.withValues(alpha: 0.42)),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 20, color: color),
      ),
    );
  }
}

class _ChannelPointsChip extends StatelessWidget {
  const _ChannelPointsChip({required this.points, this.onClaimBonus});

  final ChannelPointsState points;
  final VoidCallback? onClaimBonus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final formatted = points.balance >= 1000
        ? '${(points.balance / 1000).toStringAsFixed(1)}k'
        : '${points.balance}';
    return Tooltip(
      message: points.hasBonusChest
          ? l10n.claimBonusTooltip
          : l10n.channelPointsTooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
        onTap: points.hasBonusChest ? onClaimBonus : null,
        child: Container(
          height: EchoChatSizing.inputHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: points.hasBonusChest
                ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(EchoChatSizing.inputRadius),
            border: Border.all(
              color: points.hasBonusChest
                  ? const Color(0xFF22C55E).withValues(alpha: 0.65)
                  : scheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                points.hasBonusChest
                    ? FluentIcons.gift_20_filled
                    : FluentIcons.coin_multiple_20_regular,
                size: 20,
                color: points.hasBonusChest
                    ? const Color(0xFF22C55E)
                    : scheme.primary,
              ),
              const SizedBox(width: 5),
              Text(
                formatted,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
