import 'dart:async';
import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/disk_cache.dart';
import '../../core/storage/secure_token_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../../theme/system_accent.dart';
import '../irc/irc_parser.dart';
import '../irc/twitch_irc_client.dart';
import '../models/chat_filters.dart';
import '../models/chat_message.dart';
import '../models/chatter_list.dart';
import '../models/emote.dart';
import '../models/moderation.dart';
import '../services/emote_registry.dart';
import '../services/filter_engine.dart';
import '../services/kick_chat_service.dart';
import '../services/message_tokenizer.dart';
import '../services/slash_command_service.dart';
import '../services/twitch_auth_service.dart';
import '../services/twitch_eventsub_client.dart';
import '../services/twitch_helix_service.dart';
import 'auth_controller.dart';
import 'message_buffer.dart';

export 'auth_controller.dart';

// -----------------------------------------------------------------------------
// Core singletons
// -----------------------------------------------------------------------------

final appStorageProvider = Provider<AppStorage>((ref) {
  final logger = ref.read(authEventLoggerProvider);
  return AppStorage(
    tokenStorage: SecureTokenStorage(
      onLog: (event, details) => logger.log(event, details: details),
    ),
  );
});

final diskCacheProvider = Provider<DiskCache>((ref) => DiskCache());

final sharedEmoteClockProvider = Provider<SharedEmoteClock>((ref) {
  final clock = SharedEmoteClock();
  ref.onDispose(clock.dispose);
  return clock;
});

final emoteCacheProvider = Provider<EmoteCache>((ref) {
  final cache = EmoteCache(diskCache: ref.watch(diskCacheProvider));
  ref.onDispose(cache.dispose);
  return cache;
});

final emoteRegistryProvider = Provider<EmoteRegistry>((ref) {
  final registry = EmoteRegistry(
    diskCache: ref.watch(diskCacheProvider),
    currentAccountProvider: () => ref.read(authControllerProvider).account,
    onUnauthorized: (failedToken) => ref
        .read(authControllerProvider.notifier)
        .refreshToken(
          force: true,
          failedAccessToken: failedToken,
          reason: 'badges_helix_401',
        ),
  );
  ref.onDispose(registry.dispose);
  return registry;
});

/// Single shared Twitch authentication controller (never recreated on tab switch).
final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  _WiredAuthController.new,
);

class _WiredAuthController extends AuthController {
  @override
  AuthState build() {
    configureDependencies(
      readStorage: () => ref.read(appStorageProvider),
      readAuthService: () => ref.read(twitchAuthServiceProvider),
      readLogger: () => ref.read(authEventLoggerProvider),
      callbacks: AuthSessionCallbacks(
        onAccountChanged: (account) async {
          if (!ref.mounted) return;
          final sessionNotifier = ref.read(chatSessionProvider.notifier);
          sessionNotifier.resetOwnChannelRoles(nextAccount: account);
          ref.read(emoteRegistryProvider).clearPersonalEmotes();

          if (account != null) {
            await ref
                .read(twitchIrcClientProvider)
                .configureAuth(
                  oauthToken: account.accessToken,
                  username: account.login,
                );
            if (!ref.mounted) return;
            unawaited(sessionNotifier.configureEventSubAccount(account));
            unawaited(
              ref
                  .read(emoteRegistryProvider)
                  .loadPersonalForUser(
                    twitchUserId: account.userId,
                    accessToken: account.accessToken,
                    clientId: account.clientId,
                  ),
            );
            final openChannels = ref
                .read(chatSessionProvider)
                .tabs
                .where((t) => t.platform == ChatPlatform.twitch)
                .map((t) => (channel: t.channel, roomId: t.roomId))
                .toList(growable: false);
            unawaited(
              ref
                  .read(emoteRegistryProvider)
                  .reloadBadgesAfterAuthChange(openChannels: openChannels),
            );
            unawaited(sessionNotifier.refreshAllChannelHeaders(force: true));
            unawaited(sessionNotifier.refreshActiveChannelPolls());
          } else {
            await ref.read(twitchIrcClientProvider).configureAuth();
            if (!ref.mounted) return;
            unawaited(sessionNotifier.configureEventSubAccount(null));
          }
        },
      ),
    );
    return super.build();
  }
}

final twitchIrcClientProvider = Provider<TwitchIrcClient>((ref) {
  final client = TwitchIrcClient(
    authProvider: () {
      final acc = ref.read(authControllerProvider).account;
      if (acc == null) return null;
      return (accessToken: acc.accessToken, username: acc.login);
    },
    onAuthFailed: (failedToken) async {
      final refreshed = await ref
          .read(authControllerProvider.notifier)
          .refreshToken(
            force: true,
            failedAccessToken: failedToken,
            reason: 'irc_auth_failed',
          );
      if (refreshed == null) return null;
      return (accessToken: refreshed.accessToken, username: refreshed.login);
    },
    onLog: (event, details) =>
        ref.read(authEventLoggerProvider).log(event, details: details),
  );
  ref.onDispose(client.dispose);
  return client;
});

final twitchAuthServiceProvider = Provider<TwitchAuthService>((ref) {
  final service = TwitchAuthService();
  ref.onDispose(service.dispose);
  return service;
});

final twitchHelixServiceProvider = Provider<TwitchHelixService>((ref) {
  final service = TwitchHelixService(
    currentAccountProvider: () => ref.read(authControllerProvider).account,
    onUnauthorizedWithToken: (failedToken) => ref
        .read(authControllerProvider.notifier)
        .refreshToken(
          force: true,
          failedAccessToken: failedToken,
          reason: 'helix_401',
        ),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// True when automatic Twitch token refresh failed definitively and the user
/// must sign in again.
final authNeedsReloginProvider = Provider<bool>(
  (ref) => ref.watch(authControllerProvider.select((s) => s.needsRelogin)),
);

/// Precompiled filter & banword engine that recompiles only when [AppSettings.filters]
/// changes, keeping per-message ingestion fast at 100+ msg/s.
final filterEngineProvider = Provider<CompiledFilterEngine>((ref) {
  final filters = ref.watch(settingsProvider.select((s) => s.filters));
  return CompiledFilterEngine(filters);
});

// -----------------------------------------------------------------------------
// Settings state (persisted to AppStorage)
// -----------------------------------------------------------------------------

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  bool _loaded = false;

  @override
  AppSettings build() {
    if (!_loaded) {
      _loaded = true;
      // ignore: unawaited_futures
      _hydrate();
    }
    return const AppSettings();
  }

  Future<void> _hydrate() async {
    final results = await Future.wait<Object?>(<Future<Object?>>[
      ref.read(appStorageProvider).load(),
      SystemAccent.read(),
    ]);
    if (!ref.mounted) return;
    final loaded = results[0]! as AppSettings;
    final sysAccent = results[1] as Color?;
    state = loaded;
    ref.read(systemAccentColorProvider.notifier).setColor(sysAccent);
    ref.read(themeChoiceProvider.notifier).setChoice(loaded.themeChoice);
    _applyEffectiveSeed(loaded, sysAccent);
    ref.read(localeCodeProvider.notifier).setLocaleCode(loaded.localeCode);
    ref
        .read(smoothScrollModeProvider.notifier)
        .setMode(loaded.smoothScrollMode);
    ref
        .read(animationLevelProvider.notifier)
        .setLevel(loaded.animationLevel);

    final activeAccount = await ref
        .read(authControllerProvider.notifier)
        .hydrateAccounts(
          accounts: loaded.effectiveAccounts,
          activeAccountId: loaded.activeAccountId,
        );
    if (!ref.mounted) return;
    for (final acc in ref.read(authControllerProvider).accounts) {
      if (acc.avatarUrl == null || acc.avatarUrl!.isEmpty) {
        unawaited(_refreshAccountProfile(acc));
      }
    }
    if (activeAccount != null &&
        (activeAccount.avatarUrl == null || activeAccount.avatarUrl!.isEmpty)) {
      unawaited(_refreshAccountProfile(activeAccount));
    }

    if (loaded.savedTabs.isNotEmpty) {
      ref
          .read(chatSessionProvider.notifier)
          .restoreTabs(
            loaded.savedTabs,
            activeIndex: loaded.savedActiveTabIndex,
          );
    }
  }

  Future<void> _refreshAccountProfile(AuthAccount account) async {
    final profile = await ref
        .read(twitchHelixServiceProvider)
        .fetchUserProfile(login: account.login, account: account);
    if (!ref.mounted || profile == null) return;
    await ref
        .read(authControllerProvider.notifier)
        .updateProfileMetadata(
          login: account.login,
          accountId: account.accountKey,
          displayName: profile.displayName,
          avatarUrl: profile.profileImageUrl,
        );
  }

  void _update(AppSettings next) {
    state = next;
    // Save non-auth settings without ever touching SecureTokenStorage or
    // clobbering stored account credentials.
    // ignore: unawaited_futures
    ref.read(appStorageProvider).saveSettingsOnly(next);
  }

  void _applyEffectiveSeed(AppSettings s, Color? sysAccent) {
    final effective = s.useSystemAccent
        ? (sysAccent ?? EchoChatTheme.defaultSeed)
        : s.seedColor;
    ref.read(seedColorProvider.notifier).setSeed(effective);
  }

  void setThemeChoice(AppThemeChoice choice) {
    ref.read(themeChoiceProvider.notifier).setChoice(choice);
    _update(state.copyWith(themeChoice: choice));
  }

  void setUseSystemAccent() {
    final next = state.copyWith(useSystemAccent: true);
    _applyEffectiveSeed(next, ref.read(systemAccentColorProvider));
    _update(next);
  }

  void setSeedColor(Color color) {
    final next = state.copyWith(
      useSystemAccent: false,
      seedColorValue: color.toARGB32(),
    );
    ref.read(seedColorProvider.notifier).setSeed(color);
    _update(next);
  }

  void setLocaleCode(String? code) {
    ref.read(localeCodeProvider.notifier).setLocaleCode(code);
    _update(
      code == null
          ? state.copyWith(clearLocale: true)
          : state.copyWith(localeCode: code),
    );
  }

  void setFontSize(double size) =>
      _update(state.copyWith(fontSize: size.clamp(11.0, 22.0)));

  void setEmoteScale(double scale) =>
      _update(state.copyWith(emoteScale: scale.clamp(0.75, 1.5)));

  void setTimestampFormat(TimestampFormat format) =>
      _update(state.copyWith(timestampFormat: format));

  void setShowTimestamps(bool v) => _update(state.copyWith(showTimestamps: v));

  void setAlternatingRows(bool v) =>
      _update(state.copyWith(alternatingRows: v));

  void setChatPauseMode(ChatPauseMode mode) =>
      _update(state.copyWith(chatPauseMode: mode));

  void setSmoothScrollMode(SmoothScrollMode mode) {
    ref.read(smoothScrollModeProvider.notifier).setMode(mode);
    _update(state.copyWith(smoothScrollMode: mode));
  }

  void setAnimationLevel(AnimationLevel level) {
    ref.read(animationLevelProvider.notifier).setLevel(level);
    _update(state.copyWith(animationLevel: level));
  }

  void setInactiveTabStyle(InactiveTabStyle style) =>
      _update(state.copyWith(inactiveTabStyle: style));

  void setRememberAccountPerChannel(bool v) =>
      _update(state.copyWith(rememberAccountPerChannel: v));

  void setPauseOnHover(bool v) => _update(state.copyWith(pauseOnHover: v));

  void setShowBadges(bool v) => _update(state.copyWith(showBadges: v));

  void setMessageLimit(int limit) =>
      _update(state.copyWith(messageLimit: limit.clamp(500, 20000)));

  void setShowReplyThreads(bool v) =>
      _update(state.copyWith(showReplyThreads: v));

  void setMentionSoundEnabled(bool v) =>
      _update(state.copyWith(mentionSoundEnabled: v));

  void setCloseEmotePickerOnOutsideClick(bool v) =>
      _update(state.copyWith(closeEmotePickerOnOutsideClick: v));

  void setEmoteHoverPreview(bool v) =>
      _update(state.copyWith(emoteHoverPreview: v));

  void setEmotePreviewSize(EmotePreviewSize size) =>
      _update(state.copyWith(emotePreviewSize: size));

  void setEmotePreviewDelay(EmotePreviewDelay delay) =>
      _update(state.copyWith(emotePreviewDelay: delay));

  void setShowModButtons(bool v) => _update(state.copyWith(showModButtons: v));

  void setDeletedMessageMode(DeletedMessageMode mode) =>
      _update(state.copyWith(deletedMessageMode: mode));

  void setClearedChatMessageMode(DeletedMessageMode mode) =>
      _update(state.copyWith(clearedChatMessageMode: mode));

  void setFilters(ChatFilterConfig filters) =>
      _update(state.copyWith(filters: filters));

  void setHotkey(HotkeyAction action, HotkeyBinding binding) =>
      _update(state.copyWith(hotkeys: state.hotkeys.withBinding(action, binding)));

  void resetHotkey(HotkeyAction action) =>
      _update(state.copyWith(hotkeys: state.hotkeys.resetAction(action)));

  void resetAllHotkeys() =>
      _update(state.copyWith(hotkeys: state.hotkeys.resetAll()));

  void setModButtons(List<PersistedModButton> buttons) =>
      _update(state.copyWith(modButtons: buttons));

  void toggleFavoriteEmote(String code) {
    final next = List<String>.of(state.favoriteEmotes);
    if (next.contains(code)) {
      next.remove(code);
    } else {
      next.insert(0, code);
    }
    _update(state.copyWith(favoriteEmotes: next));
  }

  void saveOpenTabs(List<SavedChannelTab> tabs, {int? activeIndex}) {
    _update(
      state.copyWith(
        savedTabs: tabs,
        savedActiveTabIndex: activeIndex ?? state.savedActiveTabIndex,
      ),
    );
  }

  /// Delegates to the single shared [AuthController].
  Future<AuthAccount?> refreshAuthIfNeeded({bool force = false}) {
    return ref
        .read(authControllerProvider.notifier)
        .refreshToken(force: force, reason: 'settings_delegate');
  }

  Future<void> setAccount(AuthAccount account) async {
    await ref.read(authControllerProvider.notifier).setAccount(account);
  }

  Future<void> signOut() async {
    await ref
        .read(authControllerProvider.notifier)
        .signOut(reason: 'user_sign_out');
  }
}

// -----------------------------------------------------------------------------
// Channel tabs & live chat orchestration
// -----------------------------------------------------------------------------

class ChannelTabSession {
  ChannelTabSession({
    required this.platform,
    required this.channel,
    MessageBuffer? buffer,
  }) : buffer = buffer ?? MessageBuffer();

  final ChatPlatform platform;
  final String channel;
  final MessageBuffer buffer;

  String get id => '${platform.name}:${channel.toLowerCase()}';

  String? roomId;
  int unreadMessages = 0;
  int unreadMentions = 0;
  ChannelStreamInfo? streamInfo;
  ChannelPointsState? channelPoints;
  ChannelPoll? activePoll;
  ChannelPrediction? activePrediction;
  PinnedMessage? pinnedMessage;
  String? dismissedPinnedMessageId;
  UserStateInfo? ownUserState;
  String? ownAccountLogin;
  String? rememberedAccountId;
  final List<AutoModHeldMessage> heldAutoModMessages = <AutoModHeldMessage>[];
  final LinkedHashSet<String> recentUsers = LinkedHashSet<String>();
  final RecentChattersIndex recentChatters = RecentChattersIndex();

  bool get isOwnBroadcaster {
    if (ownUserState?.isBroadcaster == true) return true;
    final login = ownAccountLogin?.toLowerCase();
    return login != null && login.isNotEmpty && login == channel.toLowerCase();
  }

  bool get isOwnModerator => ownUserState?.isModerator == true;
  bool get isOwnVip => ownUserState?.isVip == true;
  bool get isOwnSubscriber => ownUserState?.isSubscriber == true;
  bool get canModerateChannel => isOwnBroadcaster || isOwnModerator;

  ChatterRole get ownChatterRole {
    final u = ownUserState;
    if (u != null) {
      return ChatterRole.fromUserState(
        u,
        login: ownAccountLogin,
        channelLogin: channel,
      );
    }
    return isOwnBroadcaster ? ChatterRole.broadcaster : ChatterRole.chatter;
  }

  PinnedMessage? get visiblePinnedMessage {
    final pin = pinnedMessage;
    if (pin == null) return null;
    if (dismissedPinnedMessageId == pin.id) return null;
    return pin;
  }

  void recordUser(String displayName) {
    recentUsers.remove(displayName);
    recentUsers.add(displayName);
    while (recentUsers.length > 250) {
      recentUsers.remove(recentUsers.first);
    }
  }
}

@immutable
class ChatSessionState {
  const ChatSessionState({
    this.tabs = const <ChannelTabSession>[],
    this.activeIndex = 0,
    this.twitchStatus = ConnectionStatus.disconnected,
    this.replyingTo,
    this.modLog = const <ModLogEntry>[],
    this.revision = 0,
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;
  final ConnectionStatus twitchStatus;
  final ChatMessage? replyingTo;
  final List<ModLogEntry> modLog;
  final int revision;

  ChannelTabSession? get activeTab =>
      (activeIndex >= 0 && activeIndex < tabs.length)
      ? tabs[activeIndex]
      : null;

  ChatSessionState copyWith({
    List<ChannelTabSession>? tabs,
    int? activeIndex,
    ConnectionStatus? twitchStatus,
    ChatMessage? replyingTo,
    bool clearReply = false,
    List<ModLogEntry>? modLog,
    int? revision,
  }) {
    return ChatSessionState(
      tabs: tabs ?? this.tabs,
      activeIndex: activeIndex ?? this.activeIndex,
      twitchStatus: twitchStatus ?? this.twitchStatus,
      replyingTo: clearReply ? null : (replyingTo ?? this.replyingTo),
      modLog: modLog ?? this.modLog,
      revision: revision ?? this.revision,
    );
  }
}

final chatSessionProvider =
    NotifierProvider<ChatSessionNotifier, ChatSessionState>(
      ChatSessionNotifier.new,
    );

class ChatSessionNotifier extends Notifier<ChatSessionState> {
  StreamSubscription<ParsedIrcMessage>? _ircSub;
  StreamSubscription<ConnectionStatus>? _statusSub;
  StreamSubscription<EmoteSetChangeEvent>? _emoteChangeSub;
  StreamSubscription<String?>? _badgeUpdateSub;
  Timer? _pollRefreshTimer;
  Timer? _channelInfoTimer;
  KickChatService? _kickService;
  TwitchEventSubClient? _eventSub;
  UserStateInfo? _globalUserState;
  final Set<ChannelTabSession> _ownedTabs = <ChannelTabSession>{};
  int _localIdSeq = 0;
  int _lastSoundMs = 0;

  UserStateInfo? get globalUserState => _globalUserState;

  @override
  ChatSessionState build() {
    final irc = ref.watch(twitchIrcClientProvider);
    final registry = ref.watch(emoteRegistryProvider);

    _ircSub?.cancel();
    _statusSub?.cancel();
    _emoteChangeSub?.cancel();
    _badgeUpdateSub?.cancel();
    _pollRefreshTimer?.cancel();
    _channelInfoTimer?.cancel();

    _kickService = KickChatService(
      emoteRegistry: registry,
      onMessage: ingestExternalMessage,
      onSystemNotice: (channel, text) => postSystemNotice(
        platform: ChatPlatform.kick,
        channel: channel,
        text: text,
      ),
      onDeleteMessage: (channel, msgId) {
        _findTab(ChatPlatform.kick, channel)?.buffer.markDeletedById(msgId);
      },
      onUserBanned: (channel, user) {
        final tab = _findTab(ChatPlatform.kick, channel);
        tab?.buffer.markDeletedByUser(user);
        postSystemNotice(
          platform: ChatPlatform.kick,
          channel: channel,
          text: '$user was banned.',
        );
      },
      onChannelInfo: (channel, info) {
        final tab = _findTab(ChatPlatform.kick, channel);
        if (tab != null && !info.sameContentAs(tab.streamInfo)) {
          tab.streamInfo = info;
          state = state.copyWith(revision: state.revision + 1);
        }
      },
      onPinnedMessage: (channel, pinned) {
        setPinnedMessage(ChatPlatform.kick, channel, pinned);
      },
    );

    _eventSub = TwitchEventSubClient(
      currentAccountProvider: () => ref.read(authControllerProvider).account,
      onUnauthorized: (failedToken) => ref
          .read(authControllerProvider.notifier)
          .refreshToken(
            force: true,
            failedAccessToken: failedToken,
            reason: 'eventsub_401',
          ),
      onPollUpdate: (broadcasterId, poll) {
        for (final tab in state.tabs) {
          if (tab.platform == ChatPlatform.twitch &&
              (tab.roomId == broadcasterId ||
                  registry.roomIdForChannel(tab.channel) == broadcasterId)) {
            tab.activePoll = poll;
            state = state.copyWith(revision: state.revision + 1);
          }
        }
      },
      onPredictionUpdate: (broadcasterId, prediction) {
        for (final tab in state.tabs) {
          if (tab.platform == ChatPlatform.twitch &&
              (tab.roomId == broadcasterId ||
                  registry.roomIdForChannel(tab.channel) == broadcasterId)) {
            tab.activePrediction = prediction;
            state = state.copyWith(revision: state.revision + 1);
          }
        }
      },
      onAutoModHold: (broadcasterId, held) {
        for (final tab in state.tabs) {
          if (tab.platform == ChatPlatform.twitch &&
              (tab.roomId == broadcasterId ||
                  registry.roomIdForChannel(tab.channel) == broadcasterId)) {
            tab.heldAutoModMessages.removeWhere(
              (m) => m.messageId == held.messageId,
            );
            tab.heldAutoModMessages.insert(0, held);
            if (tab.heldAutoModMessages.length > 50) {
              tab.heldAutoModMessages.removeLast();
            }
            state = state.copyWith(revision: state.revision + 1);
          }
        }
      },
      onAutoModResolved: (broadcasterId, messageId) {
        for (final tab in state.tabs) {
          if (tab.platform == ChatPlatform.twitch &&
              (tab.roomId == broadcasterId ||
                  registry.roomIdForChannel(tab.channel) == broadcasterId)) {
            final before = tab.heldAutoModMessages.length;
            tab.heldAutoModMessages.removeWhere((m) => m.messageId == messageId);
            if (tab.heldAutoModMessages.length != before) {
              state = state.copyWith(revision: state.revision + 1);
            }
          }
        }
      },
    );

    _ircSub = irc.messages.listen(_handleTwitchIrcMessage);
    _statusSub = irc.statusStream.listen((status) {
      state = state.copyWith(twitchStatus: status);
    });
    _emoteChangeSub = registry.changeEvents.listen(_handleEmoteSetChange);
    _badgeUpdateSub = registry.badgeUpdates.listen(_handleBadgeSetUpdated);

    // Periodically refresh active polls/predictions for authenticated Twitch tab.
    _pollRefreshTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => refreshActiveChannelPolls(),
    );

    // Periodically refresh channel stream headers & avatars (Helix cached).
    _channelInfoTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => refreshAllChannelHeaders(),
    );

    // Preload global emotes & badges immediately on startup.
    // ignore: unawaited_futures
    registry.ensureGlobalsLoaded();

    ref.onDispose(() {
      _ircSub?.cancel();
      _statusSub?.cancel();
      _emoteChangeSub?.cancel();
      _badgeUpdateSub?.cancel();
      _pollRefreshTimer?.cancel();
      _channelInfoTimer?.cancel();
      // ignore: unawaited_futures
      _kickService?.dispose();
      // ignore: unawaited_futures
      _eventSub?.dispose();
      for (final tab in _ownedTabs) {
        tab.buffer.dispose();
      }
      _ownedTabs.clear();
    });

    return ChatSessionState(twitchStatus: irc.status);
  }

  Future<void> configureEventSubAccount(AuthAccount? account) async {
    await _eventSub?.configureAccount(account);
  }

  void restoreTabs(List<SavedChannelTab> saved, {int activeIndex = 0}) {
    if (state.tabs.isNotEmpty) return;
    for (final s in saved) {
      openChannel(
        s.channel,
        platform: s.platform,
        persist: false,
        rememberedAccountId: s.accountId,
      );
    }
    if (state.tabs.isNotEmpty) {
      final target = activeIndex.clamp(0, state.tabs.length - 1);
      if (target != state.activeIndex) {
        selectTab(target, persist: false);
      } else {
        _syncRememberedAccountForTab(state.tabs[target]);
      }
    }
  }

  void openChannel(
    String rawChannel, {
    ChatPlatform platform = ChatPlatform.twitch,
    bool persist = true,
    String? rememberedAccountId,
  }) {
    final channel = rawChannel.trim().toLowerCase().replaceFirst('#', '');
    if (channel.isEmpty) return;
    final id = '${platform.name}:$channel';

    final existingIdx = state.tabs.indexWhere((t) => t.id == id);
    if (existingIdx >= 0) {
      selectTab(existingIdx);
      return;
    }

    final limit = ref.read(settingsProvider).messageLimit;
    final activeAuth = ref.read(authControllerProvider);
    final session = ChannelTabSession(
      platform: platform,
      channel: channel,
      buffer: MessageBuffer(capacity: limit),
    )
      ..ownAccountLogin = activeAuth.account?.login
      ..rememberedAccountId = rememberedAccountId ?? activeAuth.activeAccountId;
    _ownedTabs.add(session);
    session.buffer.enqueue(
      _systemMessage(
        platform: platform,
        channel: channel,
        text: 'Joining #$channel (${platform.name})…',
      ),
    );

    final nextTabs = <ChannelTabSession>[...state.tabs, session];
    state = state.copyWith(
      tabs: nextTabs,
      activeIndex: nextTabs.length - 1,
      clearReply: true,
    );

    if (platform == ChatPlatform.twitch) {
      ref.read(twitchIrcClientProvider).joinChannel(channel);
      unawaited(_refreshChannelHeader(session));
      unawaited(
        ref.read(emoteRegistryProvider).loadTwitchChannel(channel).then((_) {
          if (!ref.mounted) return;
          final registry = ref.read(emoteRegistryProvider);
          final roomId = registry.roomIdForChannel(channel);
          if (roomId != null && roomId.isNotEmpty) {
            session.roomId ??= roomId;
            _eventSub?.watchBroadcaster(roomId);
          }
          // Warm-prefetch top channel + global emotes into EmoteCache.
          final cache = ref.read(emoteCacheProvider);
          cache.prefetchEmotes(registry.channelEmotes(channel), limit: 48);
          cache.prefetchEmotes(registry.globalEmotes, limit: 24);
        }),
      );
      // ignore: unawaited_futures
      refreshActiveChannelPolls();
    } else {
      // ignore: unawaited_futures
      _kickService?.joinChannel(channel);
    }

    if (persist) _persistTabs();
  }

  void closeTab(int index) {
    if (index < 0 || index >= state.tabs.length) return;
    final removed = state.tabs[index];
    if (removed.platform == ChatPlatform.twitch) {
      ref.read(twitchIrcClientProvider).partChannel(removed.channel);
    } else {
      _kickService?.leaveChannel(removed.channel);
    }
    _ownedTabs.remove(removed);
    removed.buffer.dispose();

    final nextTabs = List<ChannelTabSession>.of(state.tabs)..removeAt(index);
    final nextActive = nextTabs.isEmpty
        ? 0
        : state.activeIndex.clamp(0, nextTabs.length - 1);
    state = state.copyWith(
      tabs: nextTabs,
      activeIndex: nextActive,
      clearReply: true,
    );
    _persistTabs();
  }

  void selectTab(int index, {bool persist = true}) {
    if (index < 0 || index >= state.tabs.length) return;
    final tab = state.tabs[index];
    tab.unreadMessages = 0;
    tab.unreadMentions = 0;
    state = state.copyWith(
      activeIndex: index,
      clearReply: true,
      revision: state.revision + 1,
    );
    if (persist) _persistTabs();
    _syncRememberedAccountForTab(tab);
    // ignore: unawaited_futures
    refreshActiveChannelPolls();
    if (tab.platform == ChatPlatform.twitch) {
      unawaited(_refreshChannelHeader(tab));
    }
  }

  void _syncRememberedAccountForTab(ChannelTabSession tab) {
    if (tab.platform != ChatPlatform.twitch) return;
    if (!ref.read(settingsProvider).rememberAccountPerChannel) return;
    final targetId = tab.rememberedAccountId;
    if (targetId == null || targetId.isEmpty) return;
    final auth = ref.read(authControllerProvider);
    if (auth.activeAccountId == targetId) return;
    if (auth.accountById(targetId) == null) return;
    unawaited(ref.read(authControllerProvider.notifier).switchAccount(targetId));
  }

  /// Associates the active Twitch tab with [accountId] when the user switches
  /// accounts manually so per-tab account memory remembers the choice.
  void rememberActiveTabAccount(String? accountId) {
    final tab = state.activeTab;
    if (tab == null || tab.platform != ChatPlatform.twitch) return;
    if (tab.rememberedAccountId == accountId) return;
    tab.rememberedAccountId = accountId;
    _persistTabs();
  }

  void reorderTabs(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.tabs.length) return;
    final target = newIndex.clamp(0, state.tabs.length - 1);
    if (oldIndex == target) return;

    final activeTab = state.activeTab;
    final nextTabs = List<ChannelTabSession>.of(state.tabs);
    final moved = nextTabs.removeAt(oldIndex);
    nextTabs.insert(target, moved);
    final nextActive = activeTab != null
        ? nextTabs.indexOf(activeTab).clamp(0, nextTabs.length - 1)
        : state.activeIndex.clamp(0, nextTabs.length - 1);
    state = state.copyWith(
      tabs: nextTabs,
      activeIndex: nextActive,
      revision: state.revision + 1,
    );
    _persistTabs();
  }

  void selectNextTab() {
    if (state.tabs.length < 2) return;
    selectTab((state.activeIndex + 1) % state.tabs.length);
  }

  void selectPreviousTab() {
    if (state.tabs.length < 2) return;
    selectTab((state.activeIndex - 1 + state.tabs.length) % state.tabs.length);
  }

  /// Selects a 1-based tab shortcut (Ctrl+1..8 exact tab, Ctrl+9 = last tab).
  void selectTabByNumber(int number) {
    if (state.tabs.isEmpty || number < 1) return;
    if (number == 9) {
      selectTab(state.tabs.length - 1);
      return;
    }
    final idx = number - 1;
    if (idx < state.tabs.length) {
      selectTab(idx);
    }
  }

  Future<void> refreshAllChannelHeaders({bool force = false}) async {
    for (final tab in state.tabs) {
      if (tab.platform == ChatPlatform.twitch) {
        unawaited(_refreshChannelHeader(tab, forceRefresh: force));
      }
    }
  }

  Future<void> _refreshChannelHeader(
    ChannelTabSession tab, {
    bool forceRefresh = false,
  }) async {
    if (!ref.mounted || tab.platform != ChatPlatform.twitch) return;
    final account = ref.read(authControllerProvider).account;
    final helix = ref.read(twitchHelixServiceProvider);
    final info = await helix.fetchChannelStreamInfo(
      login: tab.channel,
      broadcasterId: tab.roomId,
      account: account,
      forceRefresh: forceRefresh,
    );
    if (!ref.mounted || !_ownedTabs.contains(tab)) return;
    var changed = false;
    if (info != null && !info.sameContentAs(tab.streamInfo)) {
      tab.streamInfo = info;
      if (info.broadcasterId != null && info.broadcasterId!.isNotEmpty) {
        tab.roomId ??= info.broadcasterId;
      }
      changed = true;
    }
    if (account != null &&
        EchoChatFeatureFlags.enableExperimentalGqlChannelPoints) {
      final pts = await helix.fetchExperimentalChannelPoints(
        channelLogin: tab.channel,
        account: account,
      );
      if (!ref.mounted || !_ownedTabs.contains(tab)) return;
      if (pts?.balance != tab.channelPoints?.balance ||
          pts?.availableClaimId != tab.channelPoints?.availableClaimId) {
        tab.channelPoints = pts;
        changed = true;
      }
    } else if (tab.channelPoints != null) {
      tab.channelPoints = null;
      changed = true;
    }
    if (changed) {
      state = state.copyWith(revision: state.revision + 1);
    }
  }

  void setReplyingTo(ChatMessage? message) {
    state = state.copyWith(
      replyingTo: message,
      clearReply: message == null,
    );
  }

  void _persistTabs() {
    final saved = state.tabs
        .map(
          (t) => SavedChannelTab(
            platform: t.platform,
            channel: t.channel,
            accountId: t.rememberedAccountId,
          ),
        )
        .toList(growable: false);
    ref
        .read(settingsProvider.notifier)
        .saveOpenTabs(saved, activeIndex: state.activeIndex);
  }

  /// Sends a message or executes a slash command in the active tab.
  bool sendActiveMessage(
    String text, {
    AppLocalizations? l10n,
    VoidCallback? onOpenChatterList,
  }) {
    final tab = state.activeTab;
    if (tab == null) return false;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;

    if (trimmed.toLowerCase() == '/chatters' ||
        trimmed.toLowerCase().startsWith('/chatters ')) {
      onOpenChatterList?.call();
      return true;
    }

    if (trimmed.startsWith('/') && l10n != null) {
      // ignore: unawaited_futures
      _executeSlashCommand(trimmed, tab, l10n);
      return true;
    }

    if (tab.platform == ChatPlatform.kick) {
      tab.buffer.enqueue(
        _systemMessage(
          platform: ChatPlatform.kick,
          channel: tab.channel,
          text: 'Kick chat is currently read-only.',
        ),
      );
      return false;
    }

    return _sendTwitchIrcMessage(tab, trimmed, isAction: false);
  }

  Future<void> _executeSlashCommand(
    String input,
    ChannelTabSession tab,
    AppLocalizations l10n,
  ) async {
    final account = ref.read(authControllerProvider).account;
    final broadcasterId =
        tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(tab.channel);
    final res = await SlashCommandService.execute(
      input: input,
      platform: tab.platform,
      channel: tab.channel,
      broadcasterId: broadcasterId,
      account: account,
      helix: ref.read(twitchHelixServiceProvider),
      l10n: l10n,
      onSendAction: (actionText) =>
          _sendTwitchIrcMessage(tab, actionText, isAction: true),
      onLocalDeleteMessage: tab.buffer.markDeletedById,
      onLocalDeleteUser: tab.buffer.markDeletedByUser,
    );
    if (!ref.mounted) return;
    if (res.modLogEntry != null) {
      recordModLog(res.modLogEntry!);
    }
    if (res.chatFeedback.isNotEmpty) {
      tab.buffer.enqueue(
        _systemMessage(
          platform: tab.platform,
          channel: tab.channel,
          text: res.chatFeedback,
        ),
      );
    }
  }

  bool _sendTwitchIrcMessage(
    ChannelTabSession tab,
    String trimmed, {
    required bool isAction,
  }) {
    final irc = ref.read(twitchIrcClientProvider);
    final reply = isAction ? null : state.replyingTo;
    final wireText = isAction ? '\u0001ACTION $trimmed\u0001' : trimmed;
    final sent = irc.sendMessage(
      tab.channel,
      wireText,
      replyParentMsgId: reply?.id,
    );
    if (!sent) return false;

    // Local echo (Twitch IRC does not echo your own PRIVMSG back).
    final account = ref.read(authControllerProvider).account;
    final login = account?.login ?? irc.authenticatedLogin ?? 'you';
    final registry = ref.read(emoteRegistryProvider);
    final userState = tab.ownUserState ?? _globalUserState;
    final badgeRefs = userState?.badges ?? const <BadgeRef>[];
    final badgeInfo = userState?.badgeInfo ?? const <String, String>{};
    final resolvedBadges = registry.resolveMessageBadges(
      channel: tab.channel,
      badgeRefs: badgeRefs,
      badgeInfo: badgeInfo,
      userId: account?.userId,
    );
    final tokenized = MessageTokenizer.tokenize(
      text: trimmed,
      resolveEmote: (w) =>
          registry.resolveEmote(tab.channel, w, senderUserId: account?.userId),
      selfUsername: login,
    );
    final localMsg = ChatMessage(
      id: 'local_${DateTime.now().microsecondsSinceEpoch}_${_localIdSeq++}',
      platform: ChatPlatform.twitch,
      channel: tab.channel,
      userId: account?.userId ?? '',
      username: login,
      displayName: userState?.displayName ?? account?.displayName ?? login,
      rawText: trimmed,
      segments: tokenized.segments,
      timestamp: DateTime.now(),
      userColor: _parseHexColor(
        userState?.colorHex ?? _globalUserState?.colorHex,
      ),
      badges: resolvedBadges,
      rawBadgeRefs: badgeRefs,
      badgeInfo: badgeInfo,
      isAction: isAction,
      isMod: tab.isOwnModerator,
      isSub: tab.isOwnSubscriber,
      subMonths: userState?.subMonths,
      paint: account != null ? registry.resolvePaint(account.userId) : null,
      reply: reply == null
          ? null
          : ReplyContext(
              parentMsgId: reply.id,
              parentUserLogin: reply.username,
              parentDisplayName: reply.displayName,
              parentMsgBody: reply.rawText,
            ),
    );
    ref.read(emoteCacheProvider).prefetchMessage(localMsg);
    tab.recentChatters.recordMessage(localMsg, channelLogin: tab.channel);
    tab.buffer.enqueue(localMsg);
    state = state.copyWith(clearReply: true);
    return true;
  }

  /// Ingests a message from an external platform service (e.g. Kick Pusher).
  void ingestExternalMessage(ChatMessage message) {
    final tab = _findTab(message.platform, message.channel);
    if (tab == null) return;
    final filtered = _applyFilters(message);
    if (filtered == null) return;
    ref.read(emoteCacheProvider).prefetchMessage(filtered);
    tab.recordUser(filtered.displayName);
    tab.recentChatters.recordMessage(filtered, channelLogin: tab.channel);
    tab.buffer.enqueue(filtered);
    _bumpUnreadIfInactive(tab, isMention: filtered.isMention);
  }

  /// Evaluates precompiled filters/banwords/ignores on an incoming message.
  /// Returns `null` if hidden, or the (possibly highlighted/censored) message.
  ChatMessage? _applyFilters(ChatMessage msg) {
    final engine = ref.read(filterEngineProvider);
    final eval = engine.evaluate(msg);
    if (eval.hidden) return null;

    var out = msg;
    if (eval.censoredSegments != null ||
        eval.highlightColor != null ||
        eval.muteMention) {
      out = msg.copyWith(
        segments: eval.censoredSegments,
        rawText: eval.censoredRawText,
        isHighlight: eval.highlightColor != null ? true : msg.isHighlight,
        highlightColor: eval.highlightColor,
        isMention: eval.muteMention ? false : msg.isMention,
      );
    }

    final mentionSound = ref.read(settingsProvider).mentionSoundEnabled;
    if (eval.playSound || (out.isMention && mentionSound)) {
      _playAlertSoundThrottled();
    }
    return out;
  }

  void _playAlertSoundThrottled() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSoundMs < 1500) return;
    _lastSoundMs = now;
    // ignore: unawaited_futures
    SystemSound.play(SystemSoundType.alert);
  }

  /// Syncs the active Twitch channel's Blocked Terms into local banwords (for mods).
  Future<({bool ok, String message})> syncChannelBlockedTerms(
    ChannelTabSession tab,
  ) async {
    final account = ref.read(authControllerProvider).account;
    if (account == null) {
      return (ok: false, message: 'Sign in to Twitch to sync Blocked Terms.');
    }
    if (account.scopes.isNotEmpty &&
        !account.hasScope('moderator:manage:blocked_terms')) {
      return (
        ok: false,
        message: 'Re-login required: missing moderator:manage:blocked_terms',
      );
    }
    final broadcasterId =
        tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(tab.channel);
    if (broadcasterId == null || broadcasterId.isEmpty) {
      return (ok: false, message: 'Waiting for channel room ID…');
    }

    final res = await ref
        .read(twitchHelixServiceProvider)
        .fetchBlockedTerms(account: account, broadcasterId: broadcasterId);
    if (!res.ok) return (ok: false, message: res.message);

    final current = ref.read(settingsProvider).filters;
    final existing = List<BanwordEntry>.of(current.banwords);
    final existingByTwitchId = <String>{
      for (final b in existing)
        if (b.twitchTermId != null) b.twitchTermId!,
    };
    var added = 0;
    for (final term in res.terms) {
      if (existingByTwitchId.contains(term.id)) continue;
      existing.add(
        BanwordEntry(
          id: 'tw_bt_${term.id}',
          term: term.text,
          action: BanwordAction.hide,
          channel: tab.channel.toLowerCase(),
          twitchTermId: term.id,
        ),
      );
      added++;
    }
    ref
        .read(settingsProvider.notifier)
        .setFilters(current.copyWith(banwords: existing));
    return (
      ok: true,
      message: 'Synced ${res.terms.length} channel Blocked Terms ($added new).',
    );
  }

  void postSystemNotice({
    required ChatPlatform platform,
    required String channel,
    required String text,
  }) {
    final tab = _findTab(platform, channel);
    if (tab == null) return;
    tab.buffer.enqueue(
      _systemMessage(platform: platform, channel: channel, text: text),
    );
  }

  /// Updates active poll/prediction state on a channel (Helix or EventSub).
  void updateChannelPoll(String channel, ChannelPoll? poll) {
    final tab = _findTab(ChatPlatform.twitch, channel);
    if (tab == null) return;
    tab.activePoll = poll;
    state = state.copyWith(revision: state.revision + 1);
  }

  void updateChannelPrediction(String channel, ChannelPrediction? prediction) {
    final tab = _findTab(ChatPlatform.twitch, channel);
    if (tab == null) return;
    tab.activePrediction = prediction;
    state = state.copyWith(revision: state.revision + 1);
  }

  void setPinnedMessage(
    ChatPlatform platform,
    String channel,
    PinnedMessage? pinned,
  ) {
    final tab = _findTab(platform, channel);
    if (tab == null) return;
    if (pinned == null) {
      if (tab.pinnedMessage == null) return;
      tab.pinnedMessage = null;
      tab.dismissedPinnedMessageId = null;
      state = state.copyWith(revision: state.revision + 1);
      return;
    }
    if (tab.pinnedMessage?.id == pinned.id &&
        tab.pinnedMessage?.rawText == pinned.rawText) {
      return;
    }
    tab.pinnedMessage = pinned;
    if (tab.dismissedPinnedMessageId != pinned.id) {
      tab.dismissedPinnedMessageId = null;
    }
    state = state.copyWith(revision: state.revision + 1);
  }

  void dismissPinnedMessage(ChannelTabSession tab) {
    final pin = tab.pinnedMessage;
    if (pin == null) return;
    tab.dismissedPinnedMessageId = pin.id;
    state = state.copyWith(revision: state.revision + 1);
  }

  void recordModLog(ModLogEntry entry) {
    final next = <ModLogEntry>[entry, ...state.modLog];
    if (next.length > 200) next.removeLast();
    state = state.copyWith(modLog: next, revision: state.revision + 1);
  }

  void clearModLog() {
    state = state.copyWith(
      modLog: const <ModLogEntry>[],
      revision: state.revision + 1,
    );
  }

  Future<({bool ok, String message})> resolveAutoModMessage({
    required ChannelTabSession tab,
    required AutoModHeldMessage held,
    required bool allow,
  }) async {
    final account = ref.read(authControllerProvider).account;
    if (account == null) {
      return (ok: false, message: 'Sign in to Twitch to manage AutoMod.');
    }
    final res = await ref
        .read(twitchHelixServiceProvider)
        .manageAutoModMessage(
          account: account,
          msgId: held.messageId,
          allow: allow,
        );
    if (res.ok) {
      tab.heldAutoModMessages.removeWhere((m) => m.messageId == held.messageId);
      state = state.copyWith(revision: state.revision + 1);
    }
    recordModLog(
      ModLogEntry(
        id: 'mod_${DateTime.now().microsecondsSinceEpoch}_${_localIdSeq++}',
        timestamp: DateTime.now(),
        channel: tab.channel,
        broadcasterId: held.broadcasterId,
        action: allow ? 'automod_allow' : 'automod_deny',
        targetUser: held.username,
        targetUserId: held.userId,
        ok: res.ok,
        detail: res.message,
      ),
    );
    return res;
  }

  Future<({bool ok, String message})> undoModLogEntry(ModLogEntry entry) async {
    final account = ref.read(authControllerProvider).account;
    if (account == null) {
      return (ok: false, message: 'Sign in to Twitch to undo moderation.');
    }
    final res = await ref
        .read(twitchHelixServiceProvider)
        .unbanUser(
          account: account,
          broadcasterId: entry.broadcasterId,
          targetUserId: entry.targetUserId,
        );
    if (res.ok) {
      final updated = state.modLog
          .map((e) => e.id == entry.id ? e.copyWith(undone: true) : e)
          .toList(growable: false);
      state = state.copyWith(modLog: updated, revision: state.revision + 1);
    }
    recordModLog(
      ModLogEntry(
        id: 'mod_${DateTime.now().microsecondsSinceEpoch}_${_localIdSeq++}',
        timestamp: DateTime.now(),
        channel: entry.channel,
        broadcasterId: entry.broadcasterId,
        action: 'unban',
        targetUser: entry.targetUser,
        targetUserId: entry.targetUserId,
        ok: res.ok,
        detail: res.message,
      ),
    );
    return res;
  }

  Future<void> refreshActiveChannelPolls() async {
    final tab = state.activeTab;
    final account = ref.read(authControllerProvider).account;
    if (tab == null ||
        tab.platform != ChatPlatform.twitch ||
        account == null ||
        account.clientId.isEmpty) {
      return;
    }
    final roomId =
        tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(tab.channel);
    if (roomId == null || roomId.isEmpty) return;

    final helix = ref.read(twitchHelixServiceProvider);
    // Twitch Helix /helix/polls and /helix/predictions strictly require
    // broadcaster_id == token user_id; skip them on other channels to avoid
    // unnecessary 401 traffic on every tab switch.
    final isBroadcaster =
        account.userId.isNotEmpty && account.userId == roomId;
    final results = await Future.wait<Object?>(<Future<Object?>>[
      isBroadcaster
          ? helix.fetchActivePoll(account: account, broadcasterId: roomId)
          : Future<ChannelPoll?>.value(),
      isBroadcaster
          ? helix.fetchActivePrediction(account: account, broadcasterId: roomId)
          : Future<ChannelPrediction?>.value(),
      helix.fetchPinnedMessage(account: account, broadcasterId: roomId),
    ]);
    if (!ref.mounted || !_ownedTabs.contains(tab)) return;
    final poll = results[0] as ChannelPoll?;
    final pred = results[1] as ChannelPrediction?;
    final rawPin = results[2] as TwitchPinnedMessageData?;

    PinnedMessage? nextPin;
    if (rawPin != null) {
      final registry = ref.read(emoteRegistryProvider);
      final tokenized = MessageTokenizer.tokenize(
        text: rawPin.text,
        resolveEmote: (word) {
          final twitchId = rawPin.twitchEmoteIdsByText[word];
          if (twitchId != null && twitchId.isNotEmpty) {
            return ChatEmote(
              id: twitchId,
              code: word,
              url:
                  'https://static-cdn.jtvnw.net/emoticons/v2/$twitchId/default/dark/2.0',
              provider: EmoteProvider.twitch,
              animated: true,
            );
          }
          return registry.resolveEmote(
            tab.channel,
            word,
            senderUserId: rawPin.senderUserId,
          );
        },
        selfUsername: account.login,
      );
      nextPin = PinnedMessage(
        id: rawPin.messageId.isNotEmpty ? rawPin.messageId : rawPin.text,
        senderLogin: rawPin.senderLogin,
        senderDisplayName: rawPin.senderDisplayName,
        rawText: rawPin.text,
        segments: tokenized.segments,
        pinnedBy: rawPin.pinnedByDisplayName,
      );
    }

    var changed = false;
    if (tab.activePoll?.id != poll?.id ||
        tab.activePoll?.totalVotes != poll?.totalVotes ||
        tab.activePrediction?.id != pred?.id ||
        tab.activePrediction?.totalPoints != pred?.totalPoints) {
      tab.activePoll = poll;
      tab.activePrediction = pred;
      changed = true;
    }
    if (tab.pinnedMessage?.id != nextPin?.id ||
        tab.pinnedMessage?.rawText != nextPin?.rawText) {
      tab.pinnedMessage = nextPin;
      if (nextPin == null) {
        tab.dismissedPinnedMessageId = null;
      }
      changed = true;
    }
    if (changed) {
      state = state.copyWith(revision: state.revision + 1);
    }
  }

  // ---------------------------------------------------------------------------
  // Twitch IRC message handling
  // ---------------------------------------------------------------------------

  void _handleBadgeSetUpdated(String? channel) {
    if (!ref.mounted) return;
    final registry = ref.read(emoteRegistryProvider);
    final cache = ref.read(emoteCacheProvider);
    for (final tab in state.tabs) {
      if (tab.platform != ChatPlatform.twitch) continue;
      if (channel != null && tab.channel != channel.toLowerCase()) continue;
      tab.buffer.rehydrateBadges((msg) {
        final resolved = registry.resolveMessageBadges(
          channel: tab.channel,
          badgeRefs: msg.rawBadgeRefs,
          badgeInfo: msg.badgeInfo,
          userId: msg.userId,
        );
        if (resolved.isNotEmpty) {
          cache.prefetchMessage(msg.copyWith(badges: resolved));
        }
        return resolved;
      });
    }
  }

  /// Clears per-channel own-role state (called when switching or signing out
  /// accounts so roles re-evaluate cleanly from fresh `USERSTATE` events).
  void resetOwnChannelRoles({AuthAccount? nextAccount}) {
    _globalUserState = null;
    for (final tab in state.tabs) {
      if (tab.platform != ChatPlatform.twitch) continue;
      tab.ownUserState = null;
      tab.ownAccountLogin = nextAccount?.login;
      tab.activePoll = null;
      tab.activePrediction = null;
      tab.heldAutoModMessages.clear();
    }
    ref.read(twitchHelixServiceProvider).invalidateChatterCache();
    state = state.copyWith(revision: state.revision + 1);
  }

  void _handleTwitchIrcMessage(ParsedIrcMessage irc) {
    if (irc.command == 'GLOBALUSERSTATE') {
      _globalUserState = UserStateInfo.fromTags(irc.tags);
      return;
    }

    final ch = irc.channel;
    if (ch == null) return;
    final tab = _findTab(ChatPlatform.twitch, ch);
    if (tab == null) return;

    final registry = ref.read(emoteRegistryProvider);

    switch (irc.command) {
      case 'ROOMSTATE':
        final roomId = irc.tags['room-id'];
        if (roomId != null && roomId.isNotEmpty && tab.roomId != roomId) {
          tab.roomId = roomId;
          _eventSub?.watchBroadcaster(roomId);
          // ignore: unawaited_futures
          registry.loadTwitchChannel(ch, roomId: roomId);
        }

      case 'USERSTATE':
        final nextUserState = UserStateInfo.fromTags(irc.tags);
        final account = ref.read(authControllerProvider).account;
        final prevState = tab.ownUserState;
        tab.ownUserState = nextUserState;
        tab.ownAccountLogin = account?.login;
        final selfLogin =
            account?.login ?? ref.read(twitchIrcClientProvider).authenticatedLogin;
        if (selfLogin != null && selfLogin.isNotEmpty) {
          final role = ChatterRole.fromUserState(
            nextUserState,
            login: selfLogin,
            channelLogin: tab.channel,
          );
          tab.recentChatters.upsertRole(
            login: selfLogin,
            displayName:
                nextUserState.displayName ?? account?.displayName ?? selfLogin,
            userId: account?.userId ?? '',
            role: role,
            userColor: _parseHexColor(
              nextUserState.colorHex ?? _globalUserState?.colorHex,
            ),
          );
        }
        if (!nextUserState.hasSameRolesAs(prevState)) {
          ref.read(twitchHelixServiceProvider).invalidateChatterCache(ch);
          state = state.copyWith(revision: state.revision + 1);
        }

      case 'PRIVMSG':
        final rawMsg = _buildTwitchChatMessage(irc, ch, registry);
        final msg = _applyFilters(rawMsg);
        if (msg == null) return;
        ref.read(emoteCacheProvider).prefetchMessage(msg);
        tab.recordUser(msg.displayName);
        tab.recentChatters.recordMessage(msg, channelLogin: tab.channel);
        tab.buffer.enqueue(msg);
        _bumpUnreadIfInactive(tab, isMention: msg.isMention);

      case 'USERNOTICE':
        final sysMsg = irc.tags['system-msg'] ?? '';
        final body = irc.trailing;
        if (body.isNotEmpty) {
          final msg = _buildTwitchChatMessage(
            irc,
            ch,
            registry,
            systemNotice: sysMsg.isNotEmpty ? sysMsg : null,
            forceHighlight: true,
          );
          ref.read(emoteCacheProvider).prefetchMessage(msg);
          tab.buffer.enqueue(msg);
        } else if (sysMsg.isNotEmpty) {
          tab.buffer.enqueue(
            _systemMessage(
              platform: ChatPlatform.twitch,
              channel: ch,
              text: sysMsg,
            ),
          );
        }

      case 'CLEARMSG':
        final targetId = irc.tags['target-msg-id'];
        if (targetId != null && targetId.isNotEmpty) {
          tab.buffer.markDeletedById(targetId);
        }

      case 'CLEARCHAT':
        final targetUser = irc.trailing.trim();
        if (targetUser.isEmpty) {
          tab.buffer.enqueue(
            _systemMessage(
              platform: ChatPlatform.twitch,
              channel: ch,
              text: 'Chat was cleared by a moderator.',
            ),
          );
        } else {
          final dur = irc.tags['ban-duration'];
          final durSec = dur != null ? int.tryParse(dur) : null;
          tab.buffer.markDeletedByUser(
            targetUser,
            timeoutDurationSeconds: durSec,
          );
          tab.buffer.enqueue(
            _systemMessage(
              platform: ChatPlatform.twitch,
              channel: ch,
              text: dur != null && dur.isNotEmpty
                  ? '$targetUser was timed out for ${dur}s.'
                  : '$targetUser was banned.',
            ),
          );
        }

      case 'NOTICE':
        if (irc.trailing.isNotEmpty) {
          tab.buffer.enqueue(
            _systemMessage(
              platform: ChatPlatform.twitch,
              channel: ch,
              text: irc.trailing,
            ),
          );
        }
    }
  }

  ChatMessage _buildTwitchChatMessage(
    ParsedIrcMessage irc,
    String channel,
    EmoteRegistry registry, {
    String? systemNotice,
    bool forceHighlight = false,
  }) {
    final tags = irc.tags;
    final userId = tags['user-id'] ?? '';
    final login = (tags['login'] ?? irc.senderLogin ?? 'anonymous')
        .toLowerCase();
    final displayName = (tags['display-name']?.isNotEmpty ?? false)
        ? tags['display-name']!
        : login;

    var text = irc.trailing;
    var isAction = false;
    if (text.startsWith('\u0001ACTION ') && text.endsWith('\u0001')) {
      text = text.substring(8, text.length - 1);
      isAction = true;
    }

    final selfLogin = ref.read(authControllerProvider).account?.login;
    final twitchEmotes = IrcParser.parseEmotesTag(tags['emotes']);
    final tokenized = MessageTokenizer.tokenize(
      text: text,
      twitchEmotes: twitchEmotes,
      resolveEmote: (w) =>
          registry.resolveEmote(channel, w, senderUserId: userId),
      selfUsername: selfLogin,
    );

    final badgeRefs = IrcParser.parseBadgesTag(tags['badges']);
    final badgeInfo = IrcParser.parseBadgeInfoTag(tags['badge-info']);
    final badges = registry.resolveMessageBadges(
      channel: channel,
      badgeRefs: badgeRefs,
      badgeInfo: badgeInfo,
      userId: userId,
    );

    final subMonths = int.tryParse(
      badgeInfo['subscriber'] ?? badgeInfo['founder'] ?? '',
    );

    ReplyContext? reply;
    final replyParentId = tags['reply-parent-msg-id'];
    if (replyParentId != null && replyParentId.isNotEmpty) {
      reply = ReplyContext(
        parentMsgId: replyParentId,
        parentUserLogin: tags['reply-parent-user-login'] ?? '',
        parentDisplayName: tags['reply-parent-display-name'] ?? '',
        parentMsgBody: tags['reply-parent-msg-body'] ?? '',
      );
    }

    final tsMs = int.tryParse(tags['tmi-sent-ts'] ?? '');
    final timestamp = tsMs != null
        ? DateTime.fromMillisecondsSinceEpoch(tsMs)
        : DateTime.now();

    return ChatMessage(
      id: tags['id'] ?? 'irc_${timestamp.microsecondsSinceEpoch}_${_localIdSeq++}',
      platform: ChatPlatform.twitch,
      channel: channel,
      userId: userId,
      username: login,
      displayName: displayName,
      rawText: text,
      segments: tokenized.segments,
      timestamp: timestamp,
      userColor: _parseHexColor(tags['color']),
      badges: badges,
      rawBadgeRefs: badgeRefs,
      badgeInfo: badgeInfo,
      paint: userId.isNotEmpty ? registry.resolvePaint(userId) : null,
      reply: reply,
      isAction: isAction,
      isFirstMessage: tags['first-msg'] == '1',
      isHighlight: forceHighlight || tags['msg-id'] == 'highlighted-message',
      isMention: tokenized.mentionsSelf,
      isMod: tags['mod'] == '1',
      isSub: tags['subscriber'] == '1',
      subMonths: subMonths,
      systemNotice: systemNotice,
    );
  }

  void _handleEmoteSetChange(EmoteSetChangeEvent event) {
    final tab = _findTab(ChatPlatform.twitch, event.channel);
    if (tab == null) return;
    tab.buffer.enqueue(
      _systemMessage(
        platform: ChatPlatform.twitch,
        channel: event.channel,
        text: event.summary,
      ),
    );
  }

  void _bumpUnreadIfInactive(
    ChannelTabSession tab, {
    required bool isMention,
  }) {
    if (identical(tab, state.activeTab)) return;
    final hadUnread = tab.unreadMessages > 0;
    final prevMentions = tab.unreadMentions;
    tab.unreadMessages++;
    if (isMention) tab.unreadMentions++;
    // Only rebuild tab strip on 0->1 unread or new mention to keep 100 msg/s cheap!
    if (!hadUnread || tab.unreadMentions != prevMentions) {
      state = state.copyWith(revision: state.revision + 1);
    }
  }

  ChannelTabSession? _findTab(ChatPlatform platform, String channel) {
    final lower = channel.toLowerCase();
    for (final t in state.tabs) {
      if (t.platform == platform && t.channel == lower) return t;
    }
    return null;
  }

  ChatMessage _systemMessage({
    required ChatPlatform platform,
    required String channel,
    required String text,
  }) {
    return ChatMessage(
      id: 'sys_${DateTime.now().microsecondsSinceEpoch}_${_localIdSeq++}',
      platform: platform,
      channel: channel,
      userId: '',
      username: 'system',
      displayName: 'System',
      rawText: text,
      segments: <MessageSegment>[TextSegment(text)],
      timestamp: DateTime.now(),
      isSystem: true,
    );
  }

  static Color? _parseHexColor(String? hex) {
    if (hex == null || hex.length != 7 || !hex.startsWith('#')) return null;
    final v = int.tryParse(hex.substring(1), radix: 16);
    if (v == null) return null;
    return Color(0xFF000000 | v);
  }
}
