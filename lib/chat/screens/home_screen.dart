import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../models/chat_message.dart';
import '../models/chatter_list.dart';
import '../models/emote.dart';
import '../models/moderation.dart';
import '../services/twitch_auth_service.dart';
import '../services/twitch_helix_service.dart';
import '../spike/spike_benchmark_screen.dart';
import '../state/echochat_providers.dart';
import '../widgets/add_channel_dialog.dart';
import '../widgets/automod_queue_banner.dart';
import '../widgets/channel_header.dart';
import '../widgets/channel_tab_bar.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/chat_message_row.dart';
import '../widgets/chat_search_bar.dart';
import '../widgets/chat_view.dart';
import '../widgets/chatter_list_panel.dart';
import '../widgets/emote_picker.dart';
import '../widgets/mod_log_dialog.dart';
import '../widgets/pinned_message_bar.dart';
import '../widgets/poll_prediction_banner.dart';
import '../widgets/quick_switcher_dialog.dart';
import '../widgets/settings_dialog.dart';
import '../widgets/twitch_device_login_dialog.dart';
import '../widgets/user_card_dialog.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.initialChatterListOpen = false});

  final bool initialChatterListOpen;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final Object _emotePickerTapGroupId = Object();
  bool _showEmotePicker = false;
  bool _showSearch = false;
  late bool _showChatterList = widget.initialChatterListOpen;
  late bool _chatterListMounted = widget.initialChatterListOpen;
  List<ChatMessage> _searchMatches = const <ChatMessage>[];
  int _searchMatchIndex = 0;

  void _openUserCard(ChatMessage message, ChannelTabSession tab) {
    // ignore: unawaited_futures
    EchoChatMotion.showAnimatedDialog<void>(
      context: context,
      builder: (_) => UserCardDialog(message: message, tab: tab),
    );
  }

  void _openChatterUserCard(ChatterEntry entry, ChannelTabSession tab) {
    final recent = tab.buffer.messagesByUser(entry.login, limit: 1);
    final msg = recent.isNotEmpty
        ? recent.first
        : ChatMessage(
            id: 'chatter_${entry.login}',
            platform: tab.platform,
            channel: tab.channel,
            userId: entry.userId,
            username: entry.login,
            displayName: entry.effectiveDisplayName,
            rawText: '',
            segments: const <MessageSegment>[],
            timestamp: entry.lastSeen ?? DateTime.now(),
            userColor: entry.userColor,
            isMod: entry.role == ChatterRole.moderator,
          );
    _openUserCard(msg, tab);
  }

  void _toggleChatterList() {
    if (ref.read(chatSessionProvider).activeTab == null) return;
    setState(() {
      _showChatterList = !_showChatterList;
      if (_showChatterList) {
        _chatterListMounted = true;
      }
    });
  }

  void _openChatterList() {
    if (ref.read(chatSessionProvider).activeTab == null) return;
    if (!_showChatterList || !_chatterListMounted) {
      setState(() {
        _showChatterList = true;
        _chatterListMounted = true;
      });
    }
  }

  void _mentionChatter(ChatterEntry entry) {
    final text = _inputCtrl.text;
    final prefix = text.isNotEmpty && !text.endsWith(' ') ? ' ' : '';
    final next = '$text$prefix@${entry.effectiveDisplayName} ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _copyChatterName(ChatterEntry entry) {
    Clipboard.setData(ClipboardData(text: entry.effectiveDisplayName));
    _showToast(context.l10n.copiedToClipboard);
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    final activeTab = ref.read(chatSessionProvider).activeTab;
    if (activeTab == null) return;
    setState(() {
      _showSearch = true;
      _runSearch(_searchCtrl.text);
    });
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    if (!_showSearch) return;
    setState(() {
      _showSearch = false;
      _searchCtrl.clear();
      _searchMatches = const <ChatMessage>[];
      _searchMatchIndex = 0;
    });
  }

  void _runSearch(String query) {
    final activeTab = ref.read(chatSessionProvider).activeTab;
    if (activeTab == null || query.trim().isEmpty) {
      _searchMatches = const <ChatMessage>[];
      _searchMatchIndex = 0;
      return;
    }
    _searchMatches = activeTab.buffer.searchMessages(query);
    _searchMatchIndex = 0;
  }

  void _stepSearch(int delta) {
    if (_searchMatches.isEmpty) return;
    setState(() {
      _searchMatchIndex =
          (_searchMatchIndex + delta + _searchMatches.length) %
          _searchMatches.length;
    });
  }

  Future<void> _openAddChannel() async {
    final result = await EchoChatMotion.showAnimatedDialog<AddChannelResult>(
      context: context,
      builder: (_) => const AddChannelDialog(),
    );
    if (result == null) return;
    ref
        .read(chatSessionProvider.notifier)
        .openChannel(result.channel, platform: result.platform);
  }

  Future<void> _openSettings() async {
    await EchoChatMotion.showAnimatedDialog<void>(
      context: context,
      builder: (_) => const SettingsDialog(),
    );
  }

  Future<void> _addAccountFromHeader() async {
    final l10n = context.l10n;
    final clientId = TwitchAuthService.resolveClientId();
    final account = await EchoChatMotion.showAnimatedDialog<AuthAccount>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TwitchDeviceLoginDialog(clientId: clientId),
    );
    if (!mounted || account == null) return;
    await ref
        .read(authControllerProvider.notifier)
        .addOrUpdateAccount(account, reason: 'header_add');
    if (!mounted) return;
    if (ref.read(settingsProvider).rememberAccountPerChannel) {
      ref
          .read(chatSessionProvider.notifier)
          .rememberActiveTabAccount(account.accountKey);
    }
    _showToast(l10n.signedInAs(account.displayName));
  }

  Future<void> _switchAccountFromHeader(String accountId) async {
    final ok = await ref
        .read(authControllerProvider.notifier)
        .switchAccount(accountId);
    if (!mounted || !ok) return;
    if (ref.read(settingsProvider).rememberAccountPerChannel) {
      ref
          .read(chatSessionProvider.notifier)
          .rememberActiveTabAccount(accountId);
    }
  }

  Future<void> _signOutAccountFromHeader(String accountId) async {
    await ref
        .read(authControllerProvider.notifier)
        .signOutAccount(accountId, reason: 'header_menu_sign_out');
  }

  Future<void> _openModLog() async {
    await EchoChatMotion.showAnimatedDialog<void>(
      context: context,
      builder: (_) => ModLogDialog(onOpenAccountSettings: _openSettings),
    );
  }

  Future<void> _openQuickSwitcher() async {
    final session = ref.read(chatSessionProvider);
    final res = await EchoChatMotion.showAnimatedDialog<QuickSwitcherResult>(
      context: context,
      builder: (_) => QuickSwitcherDialog(
        tabs: session.tabs,
        activeIndex: session.activeIndex,
      ),
    );
    if (res == null || !mounted) return;
    if (res.tabIndex != null) {
      setState(() => _showEmotePicker = false);
      ref.read(chatSessionProvider.notifier).selectTab(res.tabIndex!);
    } else if (res.joinChannel != null && res.joinChannel!.isNotEmpty) {
      ref.read(chatSessionProvider.notifier).openChannel(
            res.joinChannel!,
            platform: res.joinPlatform ?? ChatPlatform.twitch,
          );
    }
  }

  void _openBenchmark() {
    if (kReleaseMode) return;
    // ignore: unawaited_futures
    Navigator.of(
      context,
    ).push(EchoChatMotion.pageRoute<void>((_) => const SpikeBenchmarkScreen()));
  }

  Future<void> _handleModAction(
    ChatMessage message,
    ModActionButton action,
    ChannelTabSession tab,
  ) async {
    final l10n = context.l10n;
    final account = ref.read(authControllerProvider).account;
    if (account == null) {
      _showToast(l10n.signInToModerate);
      return;
    }
    final broadcasterId =
        tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(tab.channel);
    if (broadcasterId == null || broadcasterId.isEmpty) {
      _showToast(l10n.waitingRoomId);
      return;
    }

    final requiredScope = action.type == ModActionType.delete
        ? 'moderator:manage:chat_messages'
        : 'moderator:manage:banned_users';
    if (account.scopes.isNotEmpty && !account.hasScope(requiredScope)) {
      _showToast(
        l10n.reloginRequiredScopes(requiredScope),
        actionLabel: l10n.reloginAction,
        onAction: _openSettings,
      );
      return;
    }

    final helix = ref.read(twitchHelixServiceProvider);
    final ({bool ok, String message}) res;
    if (action.type == ModActionType.delete) {
      res = await helix.deleteMessage(
        account: account,
        broadcasterId: broadcasterId,
        messageId: message.id,
      );
      if (res.ok) tab.buffer.markDeletedById(message.id);
    } else if (action.type == ModActionType.unban) {
      if (message.userId.isEmpty) {
        _showToast(l10n.missingTargetUserId);
        return;
      }
      res = await helix.unbanUser(
        account: account,
        broadcasterId: broadcasterId,
        targetUserId: message.userId,
      );
    } else {
      if (message.userId.isEmpty) {
        _showToast(l10n.missingTargetUserId);
        return;
      }
      final durSec = action.type == ModActionType.ban
          ? null
          : (action.durationSeconds ?? 600);
      res = await helix.banOrTimeoutUser(
        account: account,
        broadcasterId: broadcasterId,
        targetUserId: message.userId,
        durationSeconds: durSec,
      );
      if (res.ok) {
        tab.buffer.markDeletedByUser(
          message.username,
          timeoutDurationSeconds: durSec,
        );
      }
    }

    final friendlyDetail = res.ok
        ? res.message
        : TwitchHelixService.friendlyModError(res.message, l10n);

    final logEntry = ModLogEntry(
      id: 'mod_${DateTime.now().microsecondsSinceEpoch}',
      timestamp: DateTime.now(),
      channel: tab.channel,
      broadcasterId: broadcasterId,
      action: action.type.name,
      targetUser: message.username,
      targetUserId: message.userId,
      durationSeconds: action.durationSeconds,
      ok: res.ok,
      detail: friendlyDetail,
    );
    ref.read(chatSessionProvider.notifier).recordModLog(logEntry);

    if (res.ok && logEntry.canUndo) {
      _showToast(
        friendlyDetail,
        actionLabel: l10n.undoAction,
        onAction: () =>
            ref.read(chatSessionProvider.notifier).undoModLogEntry(logEntry),
      );
    } else {
      _showToast(friendlyDetail, isError: !res.ok);
    }
  }

  void _copyMessage(ChatMessage message) {
    Clipboard.setData(
      ClipboardData(text: '${message.displayName}: ${message.rawText}'),
    );
    _showToast(context.l10n.copiedToClipboard);
  }

  void _showToast(
    String msg, {
    String? actionLabel,
    VoidCallback? onAction,
    bool isError = false,
  }) {
    if (!mounted) return;
    EchoChatMotion.showToast(
      context,
      msg,
      actionLabel: actionLabel,
      onAction: onAction,
      isError: isError,
    );
  }

  void _insertEmote(ChatEmote emote) {
    final text = _inputCtrl.text;
    final prefix = text.isNotEmpty && !text.endsWith(' ') ? ' ' : '';
    final next = '$text$prefix${emote.code} ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(chatSessionProvider);
    final settings = ref.watch(settingsProvider);
    final auth = ref.watch(authControllerProvider);
    final emoteCache = ref.watch(emoteCacheProvider);
    final emoteClock = ref.watch(sharedEmoteClockProvider);
    final registry = ref.watch(emoteRegistryProvider);
    final activeTab = session.activeTab;

    final modButtons = settings.modButtons
        .map((b) => b.toButton())
        .toList(growable: false);
    final hotkeys = settings.hotkeys;

    final shortcutBindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(1),
      const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(2),
      const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(3),
      const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(4),
      const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(5),
      const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(6),
      const SingleActivator(LogicalKeyboardKey.digit7, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(7),
      const SingleActivator(LogicalKeyboardKey.digit8, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(8),
      const SingleActivator(LogicalKeyboardKey.digit9, control: true): () =>
          ref.read(chatSessionProvider.notifier).selectTabByNumber(9),
      hotkeys.bindingFor(HotkeyAction.newChannel).toActivator():
          _openAddChannel,
      hotkeys.bindingFor(HotkeyAction.closeTab).toActivator(): () {
        if (activeTab != null) {
          ref.read(chatSessionProvider.notifier).closeTab(session.activeIndex);
        }
      },
      hotkeys.bindingFor(HotkeyAction.nextTab).toActivator(): () =>
          ref.read(chatSessionProvider.notifier).selectNextTab(),
      hotkeys.bindingFor(HotkeyAction.prevTab).toActivator(): () =>
          ref.read(chatSessionProvider.notifier).selectPreviousTab(),
      hotkeys.bindingFor(HotkeyAction.quickSwitcher).toActivator():
          _openQuickSwitcher,
      hotkeys.bindingFor(HotkeyAction.searchChat).toActivator(): _openSearch,
      hotkeys.bindingFor(HotkeyAction.openSettings).toActivator():
          _openSettings,
      hotkeys.bindingFor(HotkeyAction.emotePicker).toActivator(): () {
        if (activeTab != null) {
          setState(() => _showEmotePicker = !_showEmotePicker);
        }
      },
      hotkeys.bindingFor(HotkeyAction.chatterList).toActivator():
          _toggleChatterList,
      hotkeys.bindingFor(HotkeyAction.closePopups).toActivator(): () {
        if (_showSearch) {
          _closeSearch();
        } else if (_showEmotePicker) {
          setState(() => _showEmotePicker = false);
        } else if (_showChatterList) {
          setState(() => _showChatterList = false);
        } else if (session.replyingTo != null) {
          ref.read(chatSessionProvider.notifier).setReplyingTo(null);
        }
      },
    };

    return CallbackShortcuts(
      bindings: shortcutBindings,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: <Widget>[
              ChannelTabBar(
                tabs: session.tabs,
                activeIndex: session.activeIndex,
                twitchStatus: session.twitchStatus,
                loggedInUser: auth.account?.displayName,
                accounts: auth.accounts,
                activeAccount: auth.account,
                authReconnecting: auth.isReconnecting,
                authSwitching: auth.isSwitching,
                hotkeys: hotkeys,
                inactiveTabStyle: settings.inactiveTabStyle,
                onSwitchAccount: _switchAccountFromHeader,
                onAddAccount: _addAccountFromHeader,
                onSignOutAccount: _signOutAccountFromHeader,
                onSelectTab: (i) {
                  setState(() {
                    _showEmotePicker = false;
                    _showSearch = false;
                    _searchCtrl.clear();
                    _searchMatches = const <ChatMessage>[];
                    _searchMatchIndex = 0;
                  });
                  ref.read(chatSessionProvider.notifier).selectTab(i);
                },
                onCloseTab: (i) =>
                    ref.read(chatSessionProvider.notifier).closeTab(i),
                onReorderTabs: (oldIndex, newIndex) => ref
                    .read(chatSessionProvider.notifier)
                    .reorderTabs(oldIndex, newIndex),
                onOpenQuickSwitcher: _openQuickSwitcher,
                onAddChannel: _openAddChannel,
                onOpenSettings: _openSettings,
                onOpenBenchmark: kReleaseMode ? null : _openBenchmark,
              ),
              Expanded(
                child: EchoChatAnimatedSwitcher(
                  useFastDuration: true,
                  child: activeTab == null
                      ? _EmptyWelcome(
                          key: const ValueKey<String>('empty-welcome'),
                          hotkeys: hotkeys,
                          onAddChannel: _openAddChannel,
                          onOpenSettings: _openSettings,
                          onOpenBenchmark: kReleaseMode ? null : _openBenchmark,
                        )
                      : Stack(
                          key: const ValueKey<String>('active-workspace'),
                          children: <Widget>[
                          Column(
                            children: <Widget>[
                              ChannelHeader(
                                channel: activeTab.channel,
                                platform: activeTab.platform,
                                info: activeTab.streamInfo,
                                modLogCount: session.modLog.length,
                                chatterListOpen: _showChatterList,
                                hotkeys: hotkeys,
                                onToggleChatterList: _toggleChatterList,
                                onOpenModLog:
                                    auth.isSignedIn &&
                                        (activeTab.canModerateChannel ||
                                            session.modLog.isNotEmpty)
                                    ? _openModLog
                                    : null,
                                onOpenStream: () {
                                  final url =
                                      activeTab.platform == ChatPlatform.kick
                                      ? 'https://kick.com/${activeTab.channel}'
                                      : 'https://twitch.tv/${activeTab.channel}';
                                  // ignore: unawaited_futures
                                  _openLink(url);
                                },
                              ),
                              PinnedMessageBar(
                                pinned: activeTab.visiblePinnedMessage,
                                emoteCache: emoteCache,
                                emoteClock: emoteClock,
                                fontSize: (settings.fontSize - 0.5).clamp(
                                  12.0,
                                  15.0,
                                ),
                                onDismiss: () => ref
                                    .read(chatSessionProvider.notifier)
                                    .dismissPinnedMessage(activeTab),
                                onLinkTap: _openLink,
                              ),
                              AutoModQueueBanner(
                                heldMessages: activeTab.heldAutoModMessages,
                                onApprove: (held) async {
                                  final res = await ref
                                      .read(chatSessionProvider.notifier)
                                      .resolveAutoModMessage(
                                        tab: activeTab,
                                        held: held,
                                        allow: true,
                                      );
                                  _showToast(res.message);
                                },
                                onDeny: (held) async {
                                  final res = await ref
                                      .read(chatSessionProvider.notifier)
                                      .resolveAutoModMessage(
                                        tab: activeTab,
                                        held: held,
                                        allow: false,
                                      );
                                  _showToast(res.message);
                                },
                              ),
                              ChatSearchBar(
                                visible: _showSearch,
                                controller: _searchCtrl,
                                focusNode: _searchFocus,
                                matchCount: _searchMatches.length,
                                currentMatchIndex: _searchMatchIndex,
                                hotkeys: hotkeys,
                                onQueryChanged: (q) =>
                                    setState(() => _runSearch(q)),
                                onPrevious: () => _stepSearch(-1),
                                onNext: () => _stepSearch(1),
                                onClose: _closeSearch,
                              ),
                              Expanded(
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: RepaintBoundary(
                                        child: EchoChatAnimatedSwitcher(
                                          useFastDuration: true,
                                          child: ChatView(
                                            key: ValueKey<String>(activeTab.id),
                                            buffer: activeTab.buffer,
                                            emoteCache: emoteCache,
                                            emoteClock: emoteClock,
                                            fontSize: settings.fontSize,
                                            emoteScale: settings.emoteScale,
                                            showTimestamps:
                                                settings.showTimestamps,
                                            timestampFormat:
                                                settings.timestampFormat,
                                            alternatingRows:
                                                settings.alternatingRows,
                                            pauseMode: settings.chatPauseMode,
                                            showBadges: settings.showBadges,
                                            showReplyThreads:
                                                settings.showReplyThreads,
                                            showModButtons:
                                                settings.showModButtons,
                                            modButtons: modButtons,
                                            deletedMessageMode:
                                                settings.deletedMessageMode,
                                            clearedChatMessageMode:
                                                settings.clearedChatMessageMode,
                                            emoteHoverPreview:
                                                settings.emoteHoverPreview,
                                            emotePreviewSize:
                                                settings.emotePreviewSize,
                                            emotePreviewDelay:
                                                settings.emotePreviewDelay,
                                            searchQuery: _showSearch
                                                ? _searchCtrl.text
                                                : null,
                                            highlightedMessageId:
                                                _showSearch &&
                                                    _searchMatches.isNotEmpty
                                                ? _searchMatches[_searchMatchIndex]
                                                      .id
                                                : null,
                                            onUserTap: (msg) =>
                                                _openUserCard(msg, activeTab),
                                            onLinkTap: _openLink,
                                            onModAction:
                                                (activeTab.canModerateChannel ||
                                                    settings.showModButtons)
                                                ? (msg, btn) =>
                                                      _handleModAction(
                                                        msg,
                                                        btn,
                                                        activeTab,
                                                      )
                                                : null,
                                            onReplyTap: (msg) => ref
                                                .read(
                                                  chatSessionProvider.notifier,
                                                )
                                                .setReplyingTo(msg),
                                            onCopyMessage: _copyMessage,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (_chatterListMounted)
                                      ChatterListDrawer(
                                        open: _showChatterList,
                                        animateOnMount:
                                            !widget.initialChatterListOpen,
                                        onDismissed: () {
                                          if (mounted && !_showChatterList) {
                                            setState(
                                              () => _chatterListMounted = false,
                                            );
                                          }
                                        },
                                        child: ChatterListPanel(
                                          tab: activeTab,
                                          onClose: () => setState(
                                            () => _showChatterList = false,
                                          ),
                                          onSelectUser: (entry) =>
                                              _openChatterUserCard(
                                                entry,
                                                activeTab,
                                              ),
                                          onMentionUser: _mentionChatter,
                                          onCopyUsername: _copyChatterName,
                                          onOpenAccountSettings: _openSettings,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              PollPredictionBanner(
                                poll: activeTab.activePoll,
                                prediction: activeTab.activePrediction,
                              ),
                              ListenableBuilder(
                                listenable: registry,
                                builder: (context, _) {
                                  return ChatInputBar(
                                    controller: _inputCtrl,
                                    channelName: activeTab.channel,
                                    platform: activeTab.platform,
                                    isAuthenticated: auth.isSignedIn,
                                    availableEmotes: registry
                                        .allEmotesForChannel(activeTab.channel),
                                    recentUsers: activeTab.recentUsers,
                                    emoteCache: emoteCache,
                                    emoteClock: emoteClock,
                                    replyingTo: session.replyingTo,
                                    channelPoints: activeTab.channelPoints,
                                    ownRole: activeTab.ownChatterRole,
                                    isOwnSubscriber: activeTab.isOwnSubscriber,
                                    hotkeys: hotkeys,
                                    emotePickerTapGroupId:
                                        _emotePickerTapGroupId,
                                    onCancelReply: () => ref
                                        .read(chatSessionProvider.notifier)
                                        .setReplyingTo(null),
                                    onSend: (text) => ref
                                        .read(chatSessionProvider.notifier)
                                        .sendActiveMessage(
                                          text,
                                          l10n: context.l10n,
                                          onOpenChatterList: _openChatterList,
                                        ),
                                    onToggleEmotePicker: () => setState(
                                      () =>
                                          _showEmotePicker = !_showEmotePicker,
                                    ),
                                    onRequestSignIn: _openSettings,
                                  );
                                },
                              ),
                            ],
                          ),
                          // Floating Emote Picker popover with smooth open/close transition
                          Positioned(
                            right: 12,
                            bottom: 72,
                            child: EchoChatAnimatedSwitcher(
                              alignment: Alignment.bottomRight,
                              scaleBegin: 0.93,
                              child: _showEmotePicker
                                  ? ListenableBuilder(
                                      key: const ValueKey<String>(
                                        'emote-picker-open',
                                      ),
                                      listenable: registry,
                                      builder: (context, _) {
                                        return TapRegion(
                                          groupId: _emotePickerTapGroupId,
                                          onTapOutside:
                                              settings
                                                  .closeEmotePickerOnOutsideClick
                                              ? (_) {
                                                  if (_showEmotePicker) {
                                                    setState(
                                                      () => _showEmotePicker =
                                                          false,
                                                    );
                                                  }
                                                }
                                              : null,
                                          child: EmotePicker(
                                            channelEmotes: registry
                                                .channelEmotes(
                                                  activeTab.channel,
                                                ),
                                            globalEmotes: registry.globalEmotes,
                                            personalEmotes:
                                                registry.selfPersonalEmotes,
                                            favorites: settings.favoriteEmotes
                                                .toSet(),
                                            emoteCache: emoteCache,
                                            emoteClock: emoteClock,
                                            emoteHoverPreview:
                                                settings.emoteHoverPreview,
                                            emotePreviewSize:
                                                settings.emotePreviewSize,
                                            emotePreviewDelay:
                                                settings.emotePreviewDelay,
                                            onSelectEmote: _insertEmote,
                                            onToggleFavorite: (code) => ref
                                                .read(settingsProvider.notifier)
                                                .toggleFavoriteEmote(code),
                                            onClose: () => setState(
                                              () => _showEmotePicker = false,
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey<String>(
                                        'emote-picker-closed',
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
      ),
    );
  }
}

class _EmptyWelcome extends StatelessWidget {
  const _EmptyWelcome({
    super.key,
    this.hotkeys = const HotkeyBindings(),
    required this.onAddChannel,
    required this.onOpenSettings,
    this.onOpenBenchmark,
  });

  final HotkeyBindings hotkeys;
  final VoidCallback onAddChannel;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenBenchmark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/icons/echochat.png',
                    width: 60,
                    height: 60,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.welcomeTitle,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.welcomeSubtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onAddChannel,
                  icon: const Icon(FluentIcons.add_20_regular, size: 20),
                  label: Text(
                    EchoChatHotkeys.formatTooltip(
                      l10n.joinChannelShortcut,
                      hotkeys.bindingFor(HotkeyAction.newChannel),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: onOpenSettings,
                      icon: const Icon(
                        FluentIcons.arrow_enter_20_regular,
                        size: 20,
                      ),
                      label: Text(l10n.twitchLogin),
                    ),
                    if (!kReleaseMode && onOpenBenchmark != null)
                      OutlinedButton.icon(
                        onPressed: onOpenBenchmark,
                        icon: const Icon(
                          FluentIcons.top_speed_20_regular,
                          size: 20,
                        ),
                        label: Text(l10n.benchmarkSpike),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
