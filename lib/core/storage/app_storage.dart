import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../chat/models/chat_filters.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/widgets/chat_message_row.dart';
import '../../theme/echochat_theme.dart';
import '../hotkeys/echochat_hotkeys.dart';
import 'secure_token_storage.dart';

enum DeletedMessageMode { hide, strikeThrough, showNormally }

enum TimestampFormat { off, hhmm, hhmmss, h12mm }

enum ChatPauseMode { onHover, onlyWhenScrolledUp }

enum SmoothScrollMode { off, smooth, verySmooth }

enum AnimationLevel { full, reduced, off }

enum InactiveTabStyle { full, avatarOnly }

enum EmotePreviewSize { small, medium, large }

enum EmotePreviewDelay { instant, short, normal }

@immutable
class AuthAccount {
  const AuthAccount({
    required this.accessToken,
    required this.clientId,
    required this.userId,
    required this.login,
    required this.displayName,
    this.avatarUrl,
    this.scopes = const <String>[],
    this.refreshToken,
    this.expiresAt,
  });

  final String accessToken;
  final String clientId;
  final String userId;
  final String login;
  final String displayName;
  final String? avatarUrl;
  final List<String> scopes;
  final String? refreshToken;
  final DateTime? expiresAt;

  /// Stable unique key identifying this account across storage & refresh locks.
  String get accountKey =>
      userId.trim().isNotEmpty ? userId.trim() : login.trim().toLowerCase();

  bool get canRefresh => refreshToken != null && refreshToken!.isNotEmpty;

  bool isExpiringSoon({
    Duration threshold = const Duration(minutes: 5),
    DateTime? now,
  }) {
    final exp = expiresAt;
    if (exp == null) return false;
    final current = now ?? DateTime.now().toUtc();
    return !exp.toUtc().isAfter(current.add(threshold));
  }

  bool hasScope(String scope) => scopes.contains(scope);

  List<String> missingScopes(Iterable<String> required) {
    final granted = scopes.toSet();
    return required.where((s) => !granted.contains(s)).toList(growable: false);
  }

  AuthAccount copyWith({
    String? accessToken,
    String? clientId,
    String? userId,
    String? login,
    String? displayName,
    String? avatarUrl,
    List<String>? scopes,
    String? refreshToken,
    DateTime? expiresAt,
    bool clearRefreshToken = false,
    bool clearExpiresAt = false,
  }) {
    return AuthAccount(
      accessToken: accessToken ?? this.accessToken,
      clientId: clientId ?? this.clientId,
      userId: userId ?? this.userId,
      login: login ?? this.login,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      scopes: scopes ?? this.scopes,
      refreshToken: clearRefreshToken
          ? null
          : (refreshToken ?? this.refreshToken),
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
    );
  }

  /// Serializes public account metadata. Secrets (`accessToken`, `refreshToken`)
  /// are omitted by default so they are never written in plaintext to settings JSON.
  Map<String, Object?> toJson({bool includeSecrets = false}) =>
      <String, Object?>{
        if (includeSecrets) 'accessToken': accessToken,
        if (includeSecrets && refreshToken != null && refreshToken!.isNotEmpty)
          'refreshToken': refreshToken,
        'clientId': clientId,
        'userId': userId,
        'login': login,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'scopes': scopes,
        if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
      };

  static AuthAccount? fromJson(Object? raw, {SecureTokens? secureTokens}) {
    if (raw is! Map<String, dynamic>) return null;
    final token = secureTokens?.accessToken ?? (raw['accessToken'] as String?);
    final login = raw['login'] as String?;
    if (token == null || token.isEmpty || login == null || login.isEmpty) {
      return null;
    }
    final rawScopes = raw['scopes'] as List<dynamic>?;
    final refresh =
        secureTokens?.refreshToken ?? (raw['refreshToken'] as String?);
    final expiresAt =
        secureTokens?.expiresAt ??
        (raw['expiresAt'] is String
            ? DateTime.tryParse(raw['expiresAt'] as String)
            : null);
    return AuthAccount(
      accessToken: token,
      clientId: (raw['clientId'] as String?) ?? '',
      userId: (raw['userId'] as String?) ?? '',
      login: login,
      displayName: (raw['displayName'] as String?) ?? login,
      avatarUrl: raw['avatarUrl'] as String?,
      scopes: rawScopes?.whereType<String>().toList() ?? const <String>[],
      refreshToken: (refresh == null || refresh.isEmpty) ? null : refresh,
      expiresAt: expiresAt,
    );
  }
}

@immutable
class SavedChannelTab {
  const SavedChannelTab({
    required this.platform,
    required this.channel,
    this.accountId,
  });

  final ChatPlatform platform;
  final String channel;
  final String? accountId;

  String get id => '${platform.name}:${channel.toLowerCase()}';

  Map<String, Object?> toJson() => <String, Object?>{
    'platform': platform.name,
    'channel': channel.toLowerCase(),
    if (accountId != null && accountId!.isNotEmpty) 'accountId': accountId,
  };

  static SavedChannelTab? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final channel = (raw['channel'] as String?)?.trim().toLowerCase();
    if (channel == null || channel.isEmpty) return null;
    final platformName = raw['platform'] as String?;
    final platform = platformName == ChatPlatform.kick.name
        ? ChatPlatform.kick
        : ChatPlatform.twitch;
    final rawAccountId = (raw['accountId'] as String?)?.trim();
    return SavedChannelTab(
      platform: platform,
      channel: channel,
      accountId: (rawAccountId != null && rawAccountId.isNotEmpty)
          ? rawAccountId
          : null,
    );
  }
}

@immutable
class PersistedModButton {
  const PersistedModButton({
    required this.label,
    required this.type,
    this.durationSeconds,
  });

  final String label;
  final ModActionType type;
  final int? durationSeconds;

  ModActionButton toButton() => ModActionButton(
    label: label,
    type: type,
    durationSeconds: durationSeconds,
    icon: switch (type) {
      ModActionType.delete => FluentIcons.delete_20_regular,
      ModActionType.timeout => FluentIcons.timer_20_regular,
      ModActionType.ban => FluentIcons.gavel_20_regular,
      ModActionType.unban => FluentIcons.arrow_undo_20_regular,
    },
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'label': label,
    'type': type.name,
    'durationSeconds': durationSeconds,
  };

  static PersistedModButton? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final label = raw['label'] as String?;
    final typeName = raw['type'] as String?;
    if (label == null || typeName == null) return null;
    final type = ModActionType.values.firstWhere(
      (v) => v.name == typeName,
      orElse: () => ModActionType.timeout,
    );
    return PersistedModButton(
      label: label,
      type: type,
      durationSeconds: (raw['durationSeconds'] as num?)?.toInt(),
    );
  }
}

@immutable
class AppSettings {
  const AppSettings({
    this.themeChoice = AppThemeChoice.system,
    this.useSystemAccent = true,
    this.seedColorValue = 0xFF7C5CFF,
    this.localeCode,
    this.fontSize = 14.0,
    this.emoteScale = 1.0,
    this.timestampFormat = TimestampFormat.hhmm,
    this.alternatingRows = true,
    this.chatPauseMode = ChatPauseMode.onHover,
    this.smoothScrollMode = SmoothScrollMode.smooth,
    this.animationLevel = AnimationLevel.full,
    this.inactiveTabStyle = InactiveTabStyle.full,
    this.showBadges = true,
    this.messageLimit = 5000,
    this.showReplyThreads = true,
    this.mentionSoundEnabled = true,
    this.closeEmotePickerOnOutsideClick = false,
    this.emoteHoverPreview = true,
    this.emotePreviewSize = EmotePreviewSize.medium,
    this.emotePreviewDelay = EmotePreviewDelay.short,
    this.showModButtons = false,
    this.deletedMessageMode = DeletedMessageMode.strikeThrough,
    this.clearedChatMessageMode = DeletedMessageMode.strikeThrough,
    this.modButtons = defaultModButtons,
    this.favoriteEmotes = const <String>[],
    this.savedTabs = const <SavedChannelTab>[],
    this.savedActiveTabIndex = 0,
    this.filters = const ChatFilterConfig(),
    this.hotkeys = const HotkeyBindings(),
    this.rememberAccountPerChannel = false,
    this.accounts = const <AuthAccount>[],
    this.activeAccountId,
    this.account,
  });

  static const List<PersistedModButton> defaultModButtons =
      <PersistedModButton>[
        PersistedModButton(label: 'Delete', type: ModActionType.delete),
        PersistedModButton(
          label: '1m',
          type: ModActionType.timeout,
          durationSeconds: 60,
        ),
        PersistedModButton(
          label: '10m',
          type: ModActionType.timeout,
          durationSeconds: 600,
        ),
        PersistedModButton(label: 'Ban', type: ModActionType.ban),
      ];

  final AppThemeChoice themeChoice;
  final bool useSystemAccent;
  final int seedColorValue;
  /// `null` means follow System locale (falling back to English).
  final String? localeCode;
  final double fontSize;
  final double emoteScale;
  final TimestampFormat timestampFormat;
  final bool alternatingRows;
  final ChatPauseMode chatPauseMode;
  final SmoothScrollMode smoothScrollMode;
  final AnimationLevel animationLevel;
  final InactiveTabStyle inactiveTabStyle;
  final bool showBadges;
  final int messageLimit;
  final bool showReplyThreads;
  final bool mentionSoundEnabled;
  final bool closeEmotePickerOnOutsideClick;
  final bool emoteHoverPreview;
  final EmotePreviewSize emotePreviewSize;
  final EmotePreviewDelay emotePreviewDelay;
  final bool showModButtons;
  final DeletedMessageMode deletedMessageMode;
  final DeletedMessageMode clearedChatMessageMode;

  bool get showTimestamps => timestampFormat != TimestampFormat.off;
  bool get pauseOnHover => chatPauseMode == ChatPauseMode.onHover;
  final List<PersistedModButton> modButtons;
  final List<String> favoriteEmotes;
  final List<SavedChannelTab> savedTabs;
  final int savedActiveTabIndex;
  final ChatFilterConfig filters;
  final HotkeyBindings hotkeys;
  final bool rememberAccountPerChannel;
  final List<AuthAccount> accounts;
  final String? activeAccountId;
  final AuthAccount? account;

  /// Effective list of stored accounts (automatically includes legacy [account]
  /// when [accounts] is empty).
  List<AuthAccount> get effectiveAccounts {
    if (accounts.isNotEmpty) return accounts;
    final single = account;
    return single != null ? <AuthAccount>[single] : const <AuthAccount>[];
  }

  /// Effective active account resolved by [activeAccountId], falling back to
  /// legacy [account] or the first stored account.
  AuthAccount? get effectiveActiveAccount {
    final list = effectiveAccounts;
    if (list.isEmpty) return null;
    final id = activeAccountId;
    if (id != null && id.isNotEmpty) {
      for (final a in list) {
        if (a.accountKey == id) return a;
      }
    }
    return account ?? list.first;
  }

  ThemeMode get themeMode => themeChoice.themeMode;
  Color get seedColor => Color(seedColorValue);

  AppSettings copyWith({
    AppThemeChoice? themeChoice,
    bool? useSystemAccent,
    int? seedColorValue,
    String? localeCode,
    bool clearLocale = false,
    double? fontSize,
    double? emoteScale,
    TimestampFormat? timestampFormat,
    bool? showTimestamps,
    bool? alternatingRows,
    ChatPauseMode? chatPauseMode,
    bool? pauseOnHover,
    SmoothScrollMode? smoothScrollMode,
    AnimationLevel? animationLevel,
    InactiveTabStyle? inactiveTabStyle,
    bool? showBadges,
    int? messageLimit,
    bool? showReplyThreads,
    bool? mentionSoundEnabled,
    bool? closeEmotePickerOnOutsideClick,
    bool? emoteHoverPreview,
    EmotePreviewSize? emotePreviewSize,
    EmotePreviewDelay? emotePreviewDelay,
    bool? showModButtons,
    DeletedMessageMode? deletedMessageMode,
    DeletedMessageMode? clearedChatMessageMode,
    List<PersistedModButton>? modButtons,
    List<String>? favoriteEmotes,
    List<SavedChannelTab>? savedTabs,
    int? savedActiveTabIndex,
    ChatFilterConfig? filters,
    HotkeyBindings? hotkeys,
    bool? rememberAccountPerChannel,
    List<AuthAccount>? accounts,
    String? activeAccountId,
    bool clearActiveAccountId = false,
    AuthAccount? account,
    bool clearAccount = false,
  }) {
    final nextAccount = clearAccount ? null : (account ?? this.account);
    final nextAccounts = accounts ?? this.accounts;
    final nextActiveId = clearActiveAccountId
        ? null
        : (activeAccountId ?? this.activeAccountId);
    return AppSettings(
      themeChoice: themeChoice ?? this.themeChoice,
      useSystemAccent: useSystemAccent ?? this.useSystemAccent,
      seedColorValue: seedColorValue ?? this.seedColorValue,
      localeCode: clearLocale ? null : (localeCode ?? this.localeCode),
      fontSize: fontSize ?? this.fontSize,
      emoteScale: emoteScale ?? this.emoteScale,
      timestampFormat:
          timestampFormat ??
          (showTimestamps == null
              ? this.timestampFormat
              : (showTimestamps ? TimestampFormat.hhmm : TimestampFormat.off)),
      alternatingRows: alternatingRows ?? this.alternatingRows,
      chatPauseMode:
          chatPauseMode ??
          (pauseOnHover == null
              ? this.chatPauseMode
              : (pauseOnHover
                    ? ChatPauseMode.onHover
                    : ChatPauseMode.onlyWhenScrolledUp)),
      smoothScrollMode: smoothScrollMode ?? this.smoothScrollMode,
      animationLevel: animationLevel ?? this.animationLevel,
      inactiveTabStyle: inactiveTabStyle ?? this.inactiveTabStyle,
      showBadges: showBadges ?? this.showBadges,
      messageLimit: messageLimit ?? this.messageLimit,
      showReplyThreads: showReplyThreads ?? this.showReplyThreads,
      mentionSoundEnabled: mentionSoundEnabled ?? this.mentionSoundEnabled,
      closeEmotePickerOnOutsideClick:
          closeEmotePickerOnOutsideClick ?? this.closeEmotePickerOnOutsideClick,
      emoteHoverPreview: emoteHoverPreview ?? this.emoteHoverPreview,
      emotePreviewSize: emotePreviewSize ?? this.emotePreviewSize,
      emotePreviewDelay: emotePreviewDelay ?? this.emotePreviewDelay,
      showModButtons: showModButtons ?? this.showModButtons,
      deletedMessageMode: deletedMessageMode ?? this.deletedMessageMode,
      clearedChatMessageMode:
          clearedChatMessageMode ?? this.clearedChatMessageMode,
      modButtons: modButtons ?? this.modButtons,
      favoriteEmotes: favoriteEmotes ?? this.favoriteEmotes,
      savedTabs: savedTabs ?? this.savedTabs,
      savedActiveTabIndex: savedActiveTabIndex ?? this.savedActiveTabIndex,
      filters: filters ?? this.filters,
      hotkeys: hotkeys ?? this.hotkeys,
      rememberAccountPerChannel:
          rememberAccountPerChannel ?? this.rememberAccountPerChannel,
      accounts: nextAccounts,
      activeAccountId: nextActiveId,
      account: nextAccount,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'themeChoice': themeChoice.name,
    'themeMode': themeMode.name,
    'useSystemAccent': useSystemAccent,
    'seedColorValue': seedColorValue,
    'localeCode': localeCode,
    'fontSize': fontSize,
    'emoteScale': emoteScale,
    'timestampFormat': timestampFormat.name,
    'showTimestamps': showTimestamps,
    'alternatingRows': alternatingRows,
    'chatPauseMode': chatPauseMode.name,
    'pauseOnHover': pauseOnHover,
    'smoothScrollMode': smoothScrollMode.name,
    'animationLevel': animationLevel.name,
    'inactiveTabStyle': inactiveTabStyle.name,
    'showBadges': showBadges,
    'messageLimit': messageLimit,
    'showReplyThreads': showReplyThreads,
    'mentionSoundEnabled': mentionSoundEnabled,
    'closeEmotePickerOnOutsideClick': closeEmotePickerOnOutsideClick,
    'emoteHoverPreview': emoteHoverPreview,
    'emotePreviewSize': emotePreviewSize.name,
    'emotePreviewDelay': emotePreviewDelay.name,
    'showModButtons': showModButtons,
    'deletedMessageMode': deletedMessageMode.name,
    'clearedChatMessageMode': clearedChatMessageMode.name,
    'modButtons': modButtons.map((b) => b.toJson()).toList(),
    'favoriteEmotes': favoriteEmotes,
    'savedTabs': savedTabs.map((t) => t.toJson()).toList(),
    'savedActiveTabIndex': savedActiveTabIndex,
    'filters': filters.toJson(),
    'hotkeys': hotkeys.toJson(),
    'rememberAccountPerChannel': rememberAccountPerChannel,
    'accounts': effectiveAccounts.map((a) => a.toJson()).toList(),
    'activeAccountId':
        activeAccountId ?? effectiveActiveAccount?.accountKey,
    'account': effectiveActiveAccount?.toJson(),
  };

  static AppSettings fromJson(
    Map<String, dynamic> json, {
    SecureTokens? secureTokens,
    Map<String, SecureTokens>? secureAccountTokens,
  }) {
    final choiceName =
        (json['themeChoice'] as String?) ?? (json['themeMode'] as String?);
    final choice = AppThemeChoice.values.firstWhere(
      (c) => c.name == choiceName,
      orElse: () => AppThemeChoice.system,
    );
    final rawModButtons = json['modButtons'] as List<dynamic>?;
    final parsedMod = rawModButtons
        ?.map(PersistedModButton.fromJson)
        .whereType<PersistedModButton>()
        .toList();
    final rawTabs = json['savedTabs'] as List<dynamic>?;
    final parsedTabs =
        rawTabs
            ?.map(SavedChannelTab.fromJson)
            .whereType<SavedChannelTab>()
            .toList() ??
        const <SavedChannelTab>[];
    final rawFavs = json['favoriteEmotes'] as List<dynamic>?;
    final favs = rawFavs?.whereType<String>().toList() ?? const <String>[];

    // Hydrate multi-account list (or migrate legacy single `account` field).
    final parsedAccounts = <AuthAccount>[];
    final seenAccountKeys = <String>{};
    final rawAccounts = json['accounts'] as List<dynamic>?;
    if (rawAccounts != null) {
      for (final rawItem in rawAccounts) {
        if (rawItem is! Map<String, dynamic>) continue;
        final rawUid = (rawItem['userId'] as String?)?.trim() ?? '';
        final rawLogin = (rawItem['login'] as String?)?.trim().toLowerCase() ?? '';
        final key = rawUid.isNotEmpty ? rawUid : rawLogin;
        final tok =
            secureAccountTokens?[key] ??
            (rawAccounts.length == 1
                ? (secureAccountTokens?[SecureTokenStorage.legacyAccountKey] ??
                      secureTokens)
                : null);
        final parsed = AuthAccount.fromJson(rawItem, secureTokens: tok);
        if (parsed != null && seenAccountKeys.add(parsed.accountKey)) {
          parsedAccounts.add(parsed);
        }
      }
    }

    if (parsedAccounts.isEmpty && json['account'] is Map<String, dynamic>) {
      final rawLegacy = json['account'] as Map<String, dynamic>;
      final rawUid = (rawLegacy['userId'] as String?)?.trim() ?? '';
      final rawLogin =
          (rawLegacy['login'] as String?)?.trim().toLowerCase() ?? '';
      final key = rawUid.isNotEmpty ? rawUid : rawLogin;
      final tok =
          secureAccountTokens?[key] ??
          secureAccountTokens?[SecureTokenStorage.legacyAccountKey] ??
          secureTokens;
      final legacyAcc = AuthAccount.fromJson(rawLegacy, secureTokens: tok);
      if (legacyAcc != null) {
        parsedAccounts.add(legacyAcc);
      }
    }

    final rawActiveId = (json['activeAccountId'] as String?)?.trim();
    AuthAccount? activeAccount;
    if (rawActiveId != null && rawActiveId.isNotEmpty) {
      for (final a in parsedAccounts) {
        if (a.accountKey == rawActiveId) {
          activeAccount = a;
          break;
        }
      }
    }
    activeAccount ??= parsedAccounts.isNotEmpty ? parsedAccounts.first : null;
    final resolvedActiveId = activeAccount?.accountKey;

    return AppSettings(
      themeChoice: choice,
      useSystemAccent: (json['useSystemAccent'] as bool?) ?? true,
      seedColorValue:
          (json['seedColorValue'] as num?)?.toInt() ??
          EchoChatTheme.defaultSeed.toARGB32(),
      localeCode: (json['localeCode'] as String?)?.trim().isEmpty == true
          ? null
          : json['localeCode'] as String?,
      fontSize: ((json['fontSize'] as num?)?.toDouble() ?? 14.0).clamp(11, 22),
      emoteScale: ((json['emoteScale'] as num?)?.toDouble() ?? 1.0).clamp(
        0.75,
        1.5,
      ),
      timestampFormat: json['timestampFormat'] is String
          ? TimestampFormat.values.firstWhere(
              (f) => f.name == json['timestampFormat'],
              orElse: () => TimestampFormat.hhmm,
            )
          : ((json['showTimestamps'] as bool?) ?? true)
          ? TimestampFormat.hhmm
          : TimestampFormat.off,
      alternatingRows: (json['alternatingRows'] as bool?) ?? true,
      chatPauseMode: json['chatPauseMode'] is String
          ? ChatPauseMode.values.firstWhere(
              (m) => m.name == json['chatPauseMode'],
              orElse: () => ChatPauseMode.onHover,
            )
          : ((json['pauseOnHover'] as bool?) ?? true)
          ? ChatPauseMode.onHover
          : ChatPauseMode.onlyWhenScrolledUp,
      smoothScrollMode: SmoothScrollMode.values.firstWhere(
        (m) => m.name == json['smoothScrollMode'],
        orElse: () => SmoothScrollMode.smooth,
      ),
      animationLevel: AnimationLevel.values.firstWhere(
        (m) => m.name == json['animationLevel'],
        orElse: () => AnimationLevel.full,
      ),
      inactiveTabStyle: InactiveTabStyle.values.firstWhere(
        (m) => m.name == json['inactiveTabStyle'],
        orElse: () => InactiveTabStyle.full,
      ),
      showBadges: (json['showBadges'] as bool?) ?? true,
      messageLimit: ((json['messageLimit'] as num?)?.toInt() ?? 5000).clamp(
        500,
        20000,
      ),
      showReplyThreads: (json['showReplyThreads'] as bool?) ?? true,
      mentionSoundEnabled: (json['mentionSoundEnabled'] as bool?) ?? true,
      closeEmotePickerOnOutsideClick:
          (json['closeEmotePickerOnOutsideClick'] as bool?) ?? false,
      emoteHoverPreview: (json['emoteHoverPreview'] as bool?) ?? true,
      emotePreviewSize: EmotePreviewSize.values.firstWhere(
        (s) => s.name == json['emotePreviewSize'],
        orElse: () => EmotePreviewSize.medium,
      ),
      emotePreviewDelay: EmotePreviewDelay.values.firstWhere(
        (d) => d.name == json['emotePreviewDelay'],
        orElse: () => EmotePreviewDelay.short,
      ),
      showModButtons: (json['showModButtons'] as bool?) ?? false,
      deletedMessageMode: DeletedMessageMode.values.firstWhere(
        (m) => m.name == json['deletedMessageMode'],
        orElse: () => DeletedMessageMode.strikeThrough,
      ),
      clearedChatMessageMode: DeletedMessageMode.values.firstWhere(
        (m) => m.name == json['clearedChatMessageMode'],
        orElse: () => DeletedMessageMode.strikeThrough,
      ),
      modButtons: (parsedMod != null && parsedMod.isNotEmpty)
          ? parsedMod
          : defaultModButtons,
      favoriteEmotes: favs,
      savedTabs: parsedTabs,
      savedActiveTabIndex: (json['savedActiveTabIndex'] as num?)?.toInt() ?? 0,
      filters: ChatFilterConfig.fromJson(json['filters']),
      hotkeys: HotkeyBindings.fromJson(json['hotkeys']),
      rememberAccountPerChannel:
          (json['rememberAccountPerChannel'] as bool?) ?? false,
      accounts: parsedAccounts,
      activeAccountId: resolvedActiveId,
      account: activeAccount,
    );
  }
}

/// Simple desktop JSON persistence for settings, auth, tabs, and favorites.
///
/// Includes a one-time non-destructive migration from the legacy `Ripple`
/// app-data directory (`dev.ripple/ripple` on Windows, `dev.ripple.ripple` on
/// Linux) so existing settings, tabs, and OAuth tokens carry over seamlessly.
class AppStorage {
  AppStorage({
    this._file,
    this._legacyFiles,
    SecureTokenStorage? tokenStorage,
  }) : _tokenStorage = tokenStorage ?? SecureTokenStorage();

  File? _file;
  final List<File>? _legacyFiles;
  final SecureTokenStorage _tokenStorage;
  Future<void> _ioMutex = Future<void>.value();
  int _tempSeq = 0;

  SecureTokenStorage get tokenStorage => _tokenStorage;

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _ioMutex = _ioMutex.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File> _resolveFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _file = File('${dir.path}${Platform.pathSeparator}echochat_state.json');
    return _file!;
  }

  File _backupFileFor(File mainFile) => File('${mainFile.path}.bak');

  Future<Map<String, dynamic>?> _tryReadJsonMap(File file) async {
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _atomicWriteString(File target, String content) async {
    if (!await target.parent.exists()) {
      await target.parent.create(recursive: true);
    }
    final bytes = utf8.encode(content);
    final tmp = File('${target.path}.tmp.$pid.${++_tempSeq}');
    try {
      final raf = await tmp.open(mode: FileMode.write);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
      } finally {
        await raf.close();
      }
      for (var attempt = 0; attempt < 4; attempt++) {
        try {
          await tmp.rename(target.path);
          return;
        } on FileSystemException {
          if (attempt == 3) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 20 * (attempt + 1)));
        }
      }
    } finally {
      try {
        if (await tmp.exists()) {
          await tmp.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> _writeStateMapAtomic(Map<String, Object?> payload) async {
    final file = await _resolveFile();
    final bak = _backupFileFor(file);
    final encoded = jsonEncode(payload);
    await _atomicWriteString(file, encoded);
    try {
      await _atomicWriteString(bak, encoded);
    } catch (_) {}
  }

  List<File> _defaultLegacyCandidates(Directory newDir) {
    final sep = Platform.pathSeparator;
    final candidates = <File>[
      File('${newDir.path}${sep}ripple_state.json'),
    ];
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        candidates.add(File('$appData\\dev.ripple\\ripple\\ripple_state.json'));
      }
      final grandParent = newDir.parent.parent;
      candidates.add(
        File('${grandParent.path}\\dev.ripple\\ripple\\ripple_state.json'),
      );
    } else if (Platform.isLinux) {
      final xdgData = Platform.environment['XDG_DATA_HOME'];
      if (xdgData != null && xdgData.isNotEmpty) {
        candidates.add(File('$xdgData/dev.ripple.ripple/ripple_state.json'));
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(
          File('$home/.local/share/dev.ripple.ripple/ripple_state.json'),
        );
      }
      candidates.add(
        File('${newDir.parent.path}/dev.ripple.ripple/ripple_state.json'),
      );
    }
    return candidates;
  }

  Future<void> _migrateLegacyIfNeeded(File target) async {
    if (await target.exists()) return;
    final candidates = _legacyFiles ?? _defaultLegacyCandidates(target.parent);
    for (final legacy in candidates) {
      try {
        if (legacy.path == target.path) continue;
        if (await legacy.exists()) {
          if (!await target.parent.exists()) {
            await target.parent.create(recursive: true);
          }
          await legacy.copy(target.path);
          return;
        }
      } catch (_) {
        // Ignore unreadable legacy paths and try the next candidate.
      }
    }
  }

  Future<SecureTokens?> readTokens() => _tokenStorage.read();

  Future<SecureTokens?> readTokensForAccount(String accountId) =>
      _tokenStorage.readForAccount(accountId);

  Future<void> writeTokens(SecureTokens tokens) => _tokenStorage.write(tokens);

  Future<AppSettings> load() {
    return _synchronized<AppSettings>(() async {
      try {
        final file = await _resolveFile();
        await _migrateLegacyIfNeeded(file);
        var decoded = await _tryReadJsonMap(file);
        decoded ??= await _tryReadJsonMap(_backupFileFor(file));
        if (decoded != null) {
          final secureMap = await _tokenStorage.readAllAccounts();
          final settings = AppSettings.fromJson(
            decoded,
            secureAccountTokens: secureMap,
          );

          // Automatic one-time migration from legacy single-account storage
          // (either plaintext token in JSON or v1 single-token file) into
          // per-account v2 secure storage + `accounts`/`activeAccountId` JSON.
          final hasLegacySingleToken = secureMap.containsKey(
            SecureTokenStorage.legacyAccountKey,
          );
          final hasLegacyPlaintext =
              decoded['account'] is Map &&
              (decoded['account'] as Map)['accessToken'] != null;
          final missingAccountsList =
              decoded['accounts'] == null &&
              settings.effectiveAccounts.isNotEmpty;

          if (settings.effectiveAccounts.isNotEmpty &&
              (hasLegacySingleToken ||
                  hasLegacyPlaintext ||
                  missingAccountsList)) {
            final migratedTokens = <String, SecureTokens>{
              for (final acc in settings.effectiveAccounts)
                acc.accountKey: SecureTokens(
                  accessToken: acc.accessToken,
                  refreshToken: acc.refreshToken,
                  expiresAt: acc.expiresAt,
                ),
            };
            await _tokenStorage.writeAllAccounts(migratedTokens);
            await _writeStateMapAtomic(settings.toJson());
          }
          return settings;
        }
      } catch (_) {
        // Fallback to defaults on corrupted file.
      }
      return const AppSettings();
    });
  }

  /// Saves non-auth settings (tabs, theme, filters, hotkeys, etc.) WITHOUT
  /// touching [SecureTokenStorage] and preserving persisted account metadata.
  Future<void> saveSettingsOnly(AppSettings settings) {
    return _synchronized<void>(() async {
      try {
        final file = await _resolveFile();
        final existing =
            await _tryReadJsonMap(file) ??
            await _tryReadJsonMap(_backupFileFor(file));
        final payload = settings.toJson();
        // Always preserve account metadata stored on disk; only dedicated
        // account persistence methods may modify auth state.
        if (existing != null) {
          if (existing.containsKey('account')) {
            payload['account'] = existing['account'];
          }
          if (existing.containsKey('accounts')) {
            payload['accounts'] = existing['accounts'];
          }
          if (existing.containsKey('activeAccountId')) {
            payload['activeAccountId'] = existing['activeAccountId'];
          }
        }
        await _writeStateMapAtomic(payload);
      } catch (_) {
        // Non-fatal persistence failure.
      }
    });
  }

  /// Atomically persists OAuth secrets for [account] to [SecureTokenStorage]
  /// FIRST (scoped strictly to `account.accountKey`), then upserts the
  /// non-secret account metadata in `echochat_state.json`.
  Future<void> saveAccount(AuthAccount account) {
    return _synchronized<void>(() async {
      await _tokenStorage.writeForAccount(
        account.accountKey,
        SecureTokens(
          accessToken: account.accessToken,
          refreshToken: account.refreshToken,
          expiresAt: account.expiresAt,
        ),
      );
      try {
        final file = await _resolveFile();
        final existing =
            await _tryReadJsonMap(file) ??
            await _tryReadJsonMap(_backupFileFor(file)) ??
            const AppSettings().toJson();
        final payload = Map<String, Object?>.from(existing);
        final existingList =
            (existing['accounts'] as List<dynamic>?)
                ?.whereType<Map<String, dynamic>>()
                .toList() ??
            <Map<String, dynamic>>[];
        final nextList = <Map<String, Object?>>[];
        var replaced = false;
        for (final item in existingList) {
          final uid = (item['userId'] as String?)?.trim() ?? '';
          final login = (item['login'] as String?)?.trim().toLowerCase() ?? '';
          final key = uid.isNotEmpty ? uid : login;
          if (key == account.accountKey) {
            nextList.add(account.toJson());
            replaced = true;
          } else {
            nextList.add(Map<String, Object?>.from(item));
          }
        }
        if (!replaced) {
          nextList.add(account.toJson());
        }
        final existingActiveId = (existing['activeAccountId'] as String?)
            ?.trim();
        final resolvedActiveId =
            (existingActiveId != null && existingActiveId.isNotEmpty)
            ? existingActiveId
            : account.accountKey;
        payload['accounts'] = nextList;
        payload['activeAccountId'] = resolvedActiveId;
        if (resolvedActiveId == account.accountKey) {
          payload['account'] = account.toJson();
        }
        await _writeStateMapAtomic(payload);
      } catch (_) {
        // Tokens are already durably persisted in SecureTokenStorage.
      }
    });
  }

  /// Updates only the active account pointer in metadata JSON without touching
  /// any stored tokens.
  Future<void> setActiveAccountId(
    String? activeAccountId, {
    required List<AuthAccount> allAccounts,
  }) {
    return _synchronized<void>(() async {
      try {
        final file = await _resolveFile();
        final existing =
            await _tryReadJsonMap(file) ??
            await _tryReadJsonMap(_backupFileFor(file)) ??
            const AppSettings().toJson();
        final payload = Map<String, Object?>.from(existing);
        AuthAccount? activeObj;
        if (activeAccountId != null) {
          for (final a in allAccounts) {
            if (a.accountKey == activeAccountId) {
              activeObj = a;
              break;
            }
          }
        }
        payload['accounts'] = allAccounts.map((a) => a.toJson()).toList();
        payload['activeAccountId'] = activeAccountId;
        payload['account'] = activeObj?.toJson();
        await _writeStateMapAtomic(payload);
      } catch (_) {}
    });
  }

  /// Removes ONLY [accountId]'s secrets & metadata without affecting other
  /// stored accounts.
  Future<void> removeAccount(
    String accountId, {
    required List<AuthAccount> remainingAccounts,
    String? nextActiveAccountId,
  }) {
    return _synchronized<void>(() async {
      await _tokenStorage.removeAccount(accountId);
      try {
        final file = await _resolveFile();
        final existing =
            await _tryReadJsonMap(file) ??
            await _tryReadJsonMap(_backupFileFor(file));
        if (existing != null) {
          final payload = Map<String, Object?>.from(existing);
          AuthAccount? activeObj;
          if (nextActiveAccountId != null) {
            for (final a in remainingAccounts) {
              if (a.accountKey == nextActiveAccountId) {
                activeObj = a;
                break;
              }
            }
          }
          payload['accounts'] = remainingAccounts
              .map((a) => a.toJson())
              .toList();
          payload['activeAccountId'] = nextActiveAccountId;
          payload['account'] = activeObj?.toJson();
          await _writeStateMapAtomic(payload);
        }
      } catch (_) {}
    });
  }

  /// Clears all stored OAuth secrets and removes account metadata from state JSON.
  Future<void> clearAccount() {
    return _synchronized<void>(() async {
      await _tokenStorage.clear();
      try {
        final file = await _resolveFile();
        final existing =
            await _tryReadJsonMap(file) ??
            await _tryReadJsonMap(_backupFileFor(file));
        if (existing != null) {
          final payload = Map<String, Object?>.from(existing);
          payload['account'] = null;
          payload['accounts'] = const <Object?>[];
          payload['activeAccountId'] = null;
          await _writeStateMapAtomic(payload);
        }
      } catch (_) {}
    });
  }

  Future<void> save(AppSettings settings) {
    return _synchronized<void>(() async {
      try {
        final all = settings.effectiveAccounts;
        if (all.isNotEmpty) {
          final map = <String, SecureTokens>{
            for (final a in all)
              a.accountKey: SecureTokens(
                accessToken: a.accessToken,
                refreshToken: a.refreshToken,
                expiresAt: a.expiresAt,
              ),
          };
          await _tokenStorage.writeAllAccounts(map);
        } else {
          await _tokenStorage.clear();
        }
        await _writeStateMapAtomic(settings.toJson());
      } catch (_) {
        // Non-fatal persistence failure.
      }
    });
  }
}
