import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/auth_event_logger.dart';
import '../../core/storage/app_storage.dart';
import '../services/twitch_auth_service.dart';

/// Connection/session health of a signed-in Twitch account.
enum AuthStatus {
  /// No account signed in.
  signedOut,

  /// Account signed in and healthy.
  signedIn,

  /// Account is still signed in, but a transient network/Twitch error occurred
  /// while refreshing the token; EchoChat is retrying with exponential backoff.
  reconnecting,
}

/// Immutable auth state owned by the single shared [AuthController].
@immutable
class AuthState {
  const AuthState({
    this.account,
    this.accounts = const <AuthAccount>[],
    this.activeAccountId,
    this.perAccountStatus = const <String, AuthStatus>{},
    this.status = AuthStatus.signedOut,
    this.isSwitching = false,
    this.needsRelogin = false,
    this.lastError,
    this.hydrated = false,
  });

  final AuthAccount? account;
  final List<AuthAccount> accounts;
  final String? activeAccountId;
  final Map<String, AuthStatus> perAccountStatus;
  final AuthStatus status;
  final bool isSwitching;
  final bool needsRelogin;
  final String? lastError;
  final bool hydrated;

  bool get isSignedIn => account != null;
  bool get isReconnecting =>
      account != null && status == AuthStatus.reconnecting;
  bool get hasMultipleAccounts => accounts.length > 1;

  AuthAccount? accountById(String id) {
    for (final a in accounts) {
      if (a.accountKey == id) return a;
    }
    return null;
  }

  AuthStatus statusForAccount(String id) =>
      perAccountStatus[id] ?? AuthStatus.signedIn;

  AuthState copyWith({
    AuthAccount? account,
    bool clearAccount = false,
    List<AuthAccount>? accounts,
    String? activeAccountId,
    bool clearActiveAccountId = false,
    Map<String, AuthStatus>? perAccountStatus,
    AuthStatus? status,
    bool? isSwitching,
    bool? needsRelogin,
    String? lastError,
    bool clearLastError = false,
    bool? hydrated,
  }) {
    final nextAccounts = accounts ?? this.accounts;
    final nextAccount = clearAccount ? null : (account ?? this.account);
    final nextActiveId = clearActiveAccountId || clearAccount
        ? null
        : (activeAccountId ?? nextAccount?.accountKey ?? this.activeAccountId);
    final nextPerAccountStatus = perAccountStatus ?? this.perAccountStatus;
    final nextStatus =
        status ??
        (nextAccount == null
            ? AuthStatus.signedOut
            : (nextPerAccountStatus[nextAccount.accountKey] ?? this.status));
    return AuthState(
      account: nextAccount,
      accounts: nextAccounts,
      activeAccountId: nextActiveId,
      perAccountStatus: nextPerAccountStatus,
      status: nextAccount == null ? AuthStatus.signedOut : nextStatus,
      isSwitching: isSwitching ?? this.isSwitching,
      needsRelogin: needsRelogin ?? this.needsRelogin,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      hydrated: hydrated ?? this.hydrated,
    );
  }
}

/// Global redacted auth event logger singleton.
final authEventLoggerProvider = Provider<AuthEventLogger>((ref) {
  return AuthEventLogger();
});

/// Optional hooks invoked when [AuthController] updates, switches, or clears
/// the active account, allowing IRC, EventSub, and EmoteRegistry to stay
/// synchronized without circular provider watches.
@immutable
class AuthSessionCallbacks {
  const AuthSessionCallbacks({
    this.onAccountChanged,
    this.onProfileEnriched,
  });

  final Future<void> Function(AuthAccount? account)? onAccountChanged;
  final Future<void> Function(AuthAccount account)? onProfileEnriched;
}

/// Single shared multi-account authentication controller for EchoChat.
///
/// Guarantees:
/// - Single source of truth, never recreated on channel tab switch.
/// - Per-account single-flight token refresh: concurrent callers for the same
///   account share ONE HTTP refresh, while concurrent refreshes for different
///   accounts execute independently with zero token mixing.
/// - Persists rotated refresh tokens atomically per-account BEFORE exposing or
///   using the new access token.
/// - On a failed refresh (e.g. `invalid_grant`), re-reads that account's token
///   storage ONCE in case another instance/call already rotated it, and retries
///   once with the latest refresh token.
/// - Removing or signing out one account never affects other stored accounts;
///   removing the active account seamlessly switches to another stored account
///   or falls back to anonymous read-only mode.
class AuthController extends Notifier<AuthState> {
  AuthController({
    this._storageOverride,
    this._authServiceOverride,
    this._loggerOverride,
    DateTime Function()? clock,
    this._initialRetryDelay = const Duration(seconds: 5),
    this._maxRetryDelay = const Duration(minutes: 5),
    this._autoSyncIntegrations = true,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  final AppStorage? _storageOverride;
  final TwitchAuthService? _authServiceOverride;
  final AuthEventLogger? _loggerOverride;
  final DateTime Function() _clock;
  final Duration _initialRetryDelay;
  final Duration _maxRetryDelay;
  final bool _autoSyncIntegrations;

  final Map<String, Timer> _proactiveRefreshTimers = <String, Timer>{};
  final Map<String, Timer> _retryBackoffTimers = <String, Timer>{};
  final Map<String, int> _retryAttempts = <String, int>{};
  final Map<String, Future<AuthAccount?>> _refreshInFlightByAccount =
      <String, Future<AuthAccount?>>{};

  AppStorage Function()? _storageReader;
  TwitchAuthService Function()? _authServiceReader;
  AuthEventLogger Function()? _loggerReader;
  AuthSessionCallbacks _callbacks = const AuthSessionCallbacks();

  /// Configures integration callbacks and dependency readers (wired by
  /// `echochat_providers.dart`).
  void configureDependencies({
    required AppStorage Function() readStorage,
    required TwitchAuthService Function() readAuthService,
    required AuthEventLogger Function() readLogger,
    AuthSessionCallbacks callbacks = const AuthSessionCallbacks(),
  }) {
    _storageReader = readStorage;
    _authServiceReader = readAuthService;
    _loggerReader = readLogger;
    _callbacks = callbacks;
  }

  AppStorage get _storage => _storageOverride ?? _storageReader!();
  TwitchAuthService get _authService =>
      _authServiceOverride ?? _authServiceReader!();
  AuthEventLogger get _logger => _loggerOverride ?? _loggerReader!();

  AuthAccount? get currentAccount => state.account;

  @override
  AuthState build() {
    ref.onDispose(() {
      for (final t in _proactiveRefreshTimers.values) {
        t.cancel();
      }
      _proactiveRefreshTimers.clear();
      for (final t in _retryBackoffTimers.values) {
        t.cancel();
      }
      _retryBackoffTimers.clear();
      _retryAttempts.clear();
    });
    return const AuthState();
  }

  static String _normalizeToken(String raw) =>
      raw.replaceFirst(RegExp(r'^oauth:', caseSensitive: false), '').trim();

  static AuthAccount _normalizeAccount(AuthAccount account) =>
      account.copyWith(accessToken: _normalizeToken(account.accessToken));

  /// Hydrates a single legacy account (backwards-compatible entry point).
  Future<AuthAccount?> hydrate(AuthAccount? loadedAccount) {
    return hydrateAccounts(
      accounts: loadedAccount != null
          ? <AuthAccount>[loadedAccount]
          : const <AuthAccount>[],
      activeAccountId: loadedAccount?.accountKey,
    );
  }

  /// Hydrates all stored accounts and activates [activeAccountId] on startup.
  Future<AuthAccount?> hydrateAccounts({
    required List<AuthAccount> accounts,
    String? activeAccountId,
  }) async {
    // Never overwrite an active account if the user signed in before startup
    // hydration completed.
    if (state.account != null || state.accounts.isNotEmpty) {
      if (!state.hydrated) {
        state = state.copyWith(hydrated: true);
      }
      return state.account;
    }

    if (accounts.isEmpty) {
      state = state.copyWith(
        clearAccount: true,
        accounts: const <AuthAccount>[],
        clearActiveAccountId: true,
        perAccountStatus: const <String, AuthStatus>{},
        status: AuthStatus.signedOut,
        hydrated: true,
      );
      _logger.log('auth_hydrated', details: 'signed_out');
      return null;
    }

    final normalizedList = <AuthAccount>[];
    final seen = <String>{};
    for (final raw in accounts) {
      final norm = _normalizeAccount(raw);
      if (seen.add(norm.accountKey)) {
        normalizedList.add(norm);
      }
    }

    AuthAccount active = normalizedList.first;
    if (activeAccountId != null && activeAccountId.isNotEmpty) {
      for (final a in normalizedList) {
        if (a.accountKey == activeAccountId) {
          active = a;
          break;
        }
      }
    }

    final statuses = <String, AuthStatus>{
      for (final a in normalizedList) a.accountKey: AuthStatus.signedIn,
    };

    state = state.copyWith(
      account: active,
      accounts: List<AuthAccount>.unmodifiable(normalizedList),
      activeAccountId: active.accountKey,
      perAccountStatus: Map<String, AuthStatus>.unmodifiable(statuses),
      status: AuthStatus.signedIn,
      needsRelogin: false,
      clearLastError: true,
      hydrated: true,
    );
    _logger.log(
      'auth_hydrated',
      details:
          'count=${normalizedList.length} activeLogin=${active.login} hasRefresh=${active.canRefresh}',
    );

    // Schedule proactive refresh for all inactive accounts.
    for (final a in normalizedList) {
      if (a.accountKey != active.accountKey) {
        _scheduleProactiveRefresh(a);
      }
    }

    AuthAccount activeAccount = active;
    if (active.canRefresh && active.isExpiringSoon(now: _clock())) {
      final refreshed = await refreshToken(
        accountId: active.accountKey,
        force: true,
        reason: 'startup_expiring_soon',
      );
      if (!ref.mounted) return null;
      if (refreshed != null) {
        activeAccount = refreshed;
      } else if (state.account == null) {
        // Definitive refresh failure signed out the only account.
        return null;
      } else {
        // Either transient error kept session in reconnecting mode, or we fell
        // back to another healthy stored account.
        activeAccount = state.account!;
      }
    } else {
      _scheduleProactiveRefresh(activeAccount);
    }

    if (_autoSyncIntegrations) {
      await _callbacks.onAccountChanged?.call(activeAccount);
    }
    return activeAccount;
  }

  /// Adds or updates a Twitch account and optionally makes it active.
  /// Persists tokens atomically BEFORE updating state or notifying clients.
  Future<void> addOrUpdateAccount(
    AuthAccount account, {
    bool makeActive = true,
    String reason = 'sign_in',
  }) async {
    final normalized = _normalizeAccount(account);
    final key = normalized.accountKey;
    _cancelRetryTimer(key);

    final nextList = <AuthAccount>[];
    var replaced = false;
    for (final existing in state.accounts) {
      if (existing.accountKey == key) {
        nextList.add(normalized);
        replaced = true;
      } else {
        nextList.add(existing);
      }
    }
    if (!replaced) {
      nextList.add(normalized);
    }

    final shouldActivate = makeActive || state.account == null;
    final nextActive = shouldActivate ? normalized : state.account!;
    final nextActiveId = nextActive.accountKey;

    await _storage.saveAccount(normalized);
    if (shouldActivate && nextList.length > 1) {
      await _storage.setActiveAccountId(
        nextActiveId,
        allAccounts: nextList,
      );
    }
    if (!ref.mounted) return;

    final nextStatuses = Map<String, AuthStatus>.from(state.perAccountStatus)
      ..[key] = AuthStatus.signedIn;

    state = state.copyWith(
      account: nextActive,
      accounts: List<AuthAccount>.unmodifiable(nextList),
      activeAccountId: nextActiveId,
      perAccountStatus: Map<String, AuthStatus>.unmodifiable(nextStatuses),
      status: nextStatuses[nextActiveId] ?? AuthStatus.signedIn,
      needsRelogin: false,
      clearLastError: true,
      hydrated: true,
    );
    _scheduleProactiveRefresh(normalized);
    _logger.log(
      'auth_account_set',
      details:
          'reason=$reason login=${normalized.login} active=$shouldActivate total=${nextList.length} hasRefresh=${normalized.canRefresh}',
    );
    if (shouldActivate && _autoSyncIntegrations) {
      await _callbacks.onAccountChanged?.call(normalized);
    }
  }

  /// Signs in (or replaces) the active Twitch account (backwards-compatible).
  Future<void> setAccount(
    AuthAccount account, {
    String reason = 'sign_in',
  }) {
    return addOrUpdateAccount(account, reason: reason);
  }

  /// Switches the active account to [accountId], reconnecting IRC, EventSub,
  /// Helix, and re-evaluating channel roles without losing open tabs or chat
  /// history.
  Future<bool> switchAccount(String accountId) async {
    final target = state.accountById(accountId);
    if (target == null) return false;
    if (state.activeAccountId == target.accountKey && !state.isSwitching) {
      return true;
    }

    state = state.copyWith(isSwitching: true, clearLastError: true);
    _logger.log(
      'auth_account_switch_started',
      details: 'targetLogin=${target.login}',
    );

    try {
      AuthAccount effectiveTarget = target;
      if (effectiveTarget.canRefresh &&
          effectiveTarget.isExpiringSoon(now: _clock())) {
        final refreshed = await refreshToken(
          accountId: effectiveTarget.accountKey,
          force: true,
          reason: 'account_switch_expiring',
        );
        if (!ref.mounted) return false;
        if (refreshed != null) {
          effectiveTarget = refreshed;
        } else {
          // If definitive refresh failure removed the target account, abort switch.
          final stillPresent = state.accountById(accountId);
          if (stillPresent == null) {
            state = state.copyWith(isSwitching: false);
            return false;
          }
          effectiveTarget = stillPresent;
        }
      }

      await _storage.setActiveAccountId(
        effectiveTarget.accountKey,
        allAccounts: state.accounts,
      );
      if (!ref.mounted) return false;

      final targetStatus =
          state.perAccountStatus[effectiveTarget.accountKey] ??
          AuthStatus.signedIn;
      state = state.copyWith(
        account: effectiveTarget,
        activeAccountId: effectiveTarget.accountKey,
        status: targetStatus,
        needsRelogin: false,
      );

      if (_autoSyncIntegrations) {
        await _callbacks.onAccountChanged?.call(effectiveTarget);
      }
      if (!ref.mounted) return false;

      _scheduleProactiveRefresh(effectiveTarget);
      _logger.log(
        'auth_account_switched',
        details: 'activeLogin=${effectiveTarget.login}',
      );
      return true;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isSwitching: false);
      }
    }
  }

  /// Updates non-secret profile metadata (e.g. avatarUrl/displayName) for the
  /// matching account without overwriting any newer access/refresh token that
  /// rotated concurrently.
  Future<void> updateProfileMetadata({
    required String login,
    String? accountId,
    String? displayName,
    String? avatarUrl,
  }) async {
    AuthAccount? current;
    if (accountId != null && accountId.isNotEmpty) {
      current = state.accountById(accountId);
    } else {
      for (final a in state.accounts) {
        if (a.login.toLowerCase() == login.toLowerCase()) {
          current = a;
          break;
        }
      }
    }
    if (current == null) return;

    final updated = current.copyWith(
      displayName: (displayName != null && displayName.isNotEmpty)
          ? displayName
          : current.displayName,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty)
          ? avatarUrl
          : current.avatarUrl,
    );
    if (updated.displayName == current.displayName &&
        updated.avatarUrl == current.avatarUrl) {
      return;
    }
    _replaceAccountInState(updated);
    await _storage.saveAccount(updated);
  }

  /// Per-account single-flight token refresh.
  ///
  /// Concurrent callers for the same [accountId] (defaulting to the active
  /// account) share the exact same in-flight Future and trigger at most ONE
  /// HTTP `POST /oauth2/token` refresh request. Concurrent refreshes for two
  /// different accounts run independently and produce exactly one request each.
  Future<AuthAccount?> refreshToken({
    String? accountId,
    bool force = false,
    String? failedAccessToken,
    String reason = 'manual',
  }) {
    final targetId = accountId ?? state.activeAccountId;
    if (targetId == null || targetId.isEmpty) {
      return Future<AuthAccount?>.value();
    }

    final normalizedFailed = failedAccessToken != null
        ? _normalizeToken(failedAccessToken)
        : null;
    final existing = state.accountById(targetId);
    if (existing != null &&
        normalizedFailed != null &&
        normalizedFailed.isNotEmpty &&
        _normalizeToken(existing.accessToken) != normalizedFailed) {
      _logger.log(
        'refresh_skipped_already_rotated',
        details: 'reason=$reason login=${existing.login}',
      );
      return Future<AuthAccount?>.value(existing);
    }

    final inFlight = _refreshInFlightByAccount[targetId];
    if (inFlight != null) {
      _logger.log(
        'refresh_coalesced',
        details: 'reason=$reason login=${existing?.login ?? targetId}',
      );
      return inFlight;
    }

    final future = _performRefresh(
      targetAccountId: targetId,
      force: force,
      failedAccessToken: normalizedFailed,
      reason: reason,
    );
    _refreshInFlightByAccount[targetId] = future;
    future.whenComplete(() {
      if (identical(_refreshInFlightByAccount[targetId], future)) {
        _refreshInFlightByAccount.remove(targetId);
      }
    });
    return future;
  }

  Future<AuthAccount?> _performRefresh({
    required String targetAccountId,
    required bool force,
    required String? failedAccessToken,
    required String reason,
  }) async {
    var account = state.accountById(targetAccountId);
    if (account == null) return null;

    if (failedAccessToken != null &&
        failedAccessToken.isNotEmpty &&
        account.accessToken != failedAccessToken) {
      _logger.log(
        'refresh_skipped_already_rotated',
        details: 'reason=$reason login=${account.login}',
      );
      return account;
    }

    if (!force && !account.isExpiringSoon(now: _clock())) {
      return account;
    }

    var refreshToken = account.refreshToken?.trim() ?? '';
    if (refreshToken.isEmpty) {
      // Re-read storage once for THIS account in case a refresh token was
      // persisted on disk.
      final stored = await _storage.readTokensForAccount(targetAccountId);
      if (!ref.mounted) return null;
      if (stored != null &&
          stored.refreshToken != null &&
          stored.refreshToken!.isNotEmpty) {
        account = account.copyWith(
          accessToken: stored.accessToken,
          refreshToken: stored.refreshToken,
          expiresAt: stored.expiresAt ?? account.expiresAt,
        );
        _replaceAccountInState(account);
        refreshToken = stored.refreshToken!;
      } else {
        if (force) {
          _logger.log(
            'refresh_failed_definitive',
            details:
                'reason=$reason login=${account.login} cause=no_refresh_token',
          );
          await signOutAccount(
            targetAccountId,
            userInitiated: false,
            needsRelogin: true,
            reason: 'no_refresh_token',
          );
        }
        return null;
      }
    }

    _logger.log(
      'refresh_started',
      details: 'reason=$reason login=${account.login}',
    );

    try {
      return await _exchangeAndPersist(
        account: account,
        refreshTokenToUse: refreshToken,
        reason: reason,
      );
    } on TwitchAuthException catch (e) {
      if (!ref.mounted) return null;

      if (e.isTransient) {
        _handleTransientRefreshError(targetAccountId, e, reason: reason);
        return null;
      }

      if (e.isDefinitiveRefreshFailure) {
        return _recoverViaStorageRereadOrSignOut(
          account: account,
          triedRefreshToken: refreshToken,
          failedAccessToken: failedAccessToken,
          initialError: e,
          reason: reason,
        );
      }

      _handleTransientRefreshError(targetAccountId, e, reason: reason);
      return null;
    } catch (e) {
      if (!ref.mounted) return null;
      _logger.log(
        'refresh_failed_transient',
        details: 'reason=$reason login=${account.login} unexpected=$e',
      );
      _setAccountStatus(
        targetAccountId,
        AuthStatus.reconnecting,
        lastError: 'transientError',
      );
      _scheduleRetryBackoff(targetAccountId);
      return null;
    }
  }

  /// Exchanges [refreshTokenToUse] via `POST /oauth2/token`, atomically
  /// persists the NEW refresh + access tokens to storage for THIS account
  /// BEFORE updating in-memory state or notifying consumers.
  Future<AuthAccount> _exchangeAndPersist({
    required AuthAccount account,
    required String refreshTokenToUse,
    required String reason,
  }) async {
    final targetId = account.accountKey;
    final tokens = await _authService.exchangeRefreshToken(
      clientId: account.clientId,
      refreshToken: refreshTokenToUse,
    );

    final nextRefresh =
        (tokens.refreshToken != null && tokens.refreshToken!.isNotEmpty)
        ? tokens.refreshToken!
        : refreshTokenToUse;
    final nextExpiresAt = tokens.expiresIn != null
        ? _clock().add(tokens.expiresIn!)
        : account.expiresAt;

    final updated = account.copyWith(
      accessToken: tokens.accessToken,
      refreshToken: nextRefresh,
      expiresAt: nextExpiresAt,
      scopes: tokens.scopes.isNotEmpty ? tokens.scopes : account.scopes,
    );

    // Ensure the account wasn't signed out while the HTTP refresh was in flight.
    if (!ref.mounted || state.accountById(targetId) == null) {
      return updated;
    }

    // CRITICAL: Persist the rotated refresh token atomically BEFORE using or
    // returning the new access token.
    await _storage.saveAccount(updated);
    if (!ref.mounted || state.accountById(targetId) == null) return updated;

    _cancelRetryTimer(targetId);
    _replaceAccountInState(
      updated,
      status: AuthStatus.signedIn,
      clearLastErrorIfActive: true,
    );
    _scheduleProactiveRefresh(updated);
    _logger.log(
      'refresh_succeeded',
      details:
          'reason=$reason login=${updated.login} rotated=${nextRefresh != refreshTokenToUse} expiresAt=${nextExpiresAt?.toUtc().toIso8601String() ?? "unknown"}',
    );

    final isActive = state.activeAccountId == targetId;
    if (isActive && _autoSyncIntegrations) {
      unawaited(_callbacks.onAccountChanged?.call(updated));
    }
    unawaited(_revalidateSilently(updated));
    return updated;
  }

  /// After a definitive refresh error (`invalid_grant` / 400 / 401), re-reads
  /// token storage for THIS account ONCE. Retries once with the latest refresh
  /// token; only signs out THIS account if no newer token exists or the retry
  /// also fails definitively.
  Future<AuthAccount?> _recoverViaStorageRereadOrSignOut({
    required AuthAccount account,
    required String triedRefreshToken,
    required String? failedAccessToken,
    required TwitchAuthException initialError,
    required String reason,
  }) async {
    final targetId = account.accountKey;
    _logger.log(
      'refresh_failed_definitive_rereading_storage',
      details:
          'reason=$reason login=${account.login} httpStatus=${initialError.httpStatus} oauthError=${initialError.oauthError ?? initialError.code.name}',
    );

    final stored = await _storage.readTokensForAccount(targetId);
    if (!ref.mounted || state.accountById(targetId) == null) return null;

    if (stored != null) {
      final storedRefresh = stored.refreshToken?.trim() ?? '';
      if (storedRefresh.isNotEmpty && storedRefresh != triedRefreshToken) {
        _logger.log(
          'refresh_reread_found_newer_token',
          details: 'reason=$reason login=${account.login} retrying_once',
        );
        try {
          return await _exchangeAndPersist(
            account: account.copyWith(
              accessToken: stored.accessToken,
              refreshToken: storedRefresh,
              expiresAt: stored.expiresAt ?? account.expiresAt,
            ),
            refreshTokenToUse: storedRefresh,
            reason: '${reason}_reread_retry',
          );
        } on TwitchAuthException catch (retryErr) {
          if (!ref.mounted) return null;
          if (retryErr.isTransient) {
            _handleTransientRefreshError(
              targetId,
              retryErr,
              reason: '${reason}_reread_retry',
            );
            return null;
          }
          _logger.log(
            'refresh_reread_retry_failed_definitive',
            details:
                'login=${account.login} httpStatus=${retryErr.httpStatus} oauthError=${retryErr.oauthError ?? retryErr.code.name}',
          );
        } catch (e) {
          if (!ref.mounted) return null;
          _logger.log(
            'refresh_reread_retry_failed_transient',
            details: 'login=${account.login} $e',
          );
          _setAccountStatus(
            targetId,
            AuthStatus.reconnecting,
            lastError: 'transientError',
          );
          _scheduleRetryBackoff(targetId);
          return null;
        }
      } else if (stored.accessToken.isNotEmpty &&
          stored.accessToken != account.accessToken &&
          (failedAccessToken == null ||
              stored.accessToken != failedAccessToken) &&
          (stored.expiresAt == null ||
              stored.expiresAt!.toUtc().isAfter(_clock()))) {
        final adopted = account.copyWith(
          accessToken: stored.accessToken,
          refreshToken: storedRefresh.isNotEmpty
              ? storedRefresh
              : account.refreshToken,
          expiresAt: stored.expiresAt ?? account.expiresAt,
        );
        _cancelRetryTimer(targetId);
        _replaceAccountInState(
          adopted,
          status: AuthStatus.signedIn,
          clearLastErrorIfActive: true,
        );
        _scheduleProactiveRefresh(adopted);
        _logger.log(
          'refresh_reread_adopted_access_token',
          details: 'reason=$reason login=${adopted.login}',
        );
        if (state.activeAccountId == targetId && _autoSyncIntegrations) {
          unawaited(_callbacks.onAccountChanged?.call(adopted));
        }
        return adopted;
      }
    }

    _logger.log(
      'refresh_failed_definitive_signing_out',
      details:
          'reason=$reason login=${account.login} httpStatus=${initialError.httpStatus} code=${initialError.code.name}',
    );
    await signOutAccount(
      targetId,
      userInitiated: false,
      needsRelogin: true,
      reason: 'definitive_${initialError.code.name}',
    );
    return null;
  }

  void _replaceAccountInState(
    AuthAccount updated, {
    AuthStatus? status,
    bool clearLastErrorIfActive = false,
  }) {
    final targetId = updated.accountKey;
    final nextAccounts = state.accounts
        .map((a) => a.accountKey == targetId ? updated : a)
        .toList(growable: false);
    final isActive = state.activeAccountId == targetId;
    final nextStatuses = Map<String, AuthStatus>.from(state.perAccountStatus);
    if (status != null) {
      nextStatuses[targetId] = status;
    }
    state = state.copyWith(
      account: isActive ? updated : state.account,
      accounts: List<AuthAccount>.unmodifiable(nextAccounts),
      perAccountStatus: Map<String, AuthStatus>.unmodifiable(nextStatuses),
      status: isActive ? (status ?? state.status) : state.status,
      needsRelogin: isActive && clearLastErrorIfActive
          ? false
          : state.needsRelogin,
      clearLastError: isActive && clearLastErrorIfActive,
    );
  }

  void _setAccountStatus(
    String accountId,
    AuthStatus status, {
    String? lastError,
  }) {
    final nextStatuses = Map<String, AuthStatus>.from(state.perAccountStatus)
      ..[accountId] = status;
    final isActive = state.activeAccountId == accountId;
    state = state.copyWith(
      perAccountStatus: Map<String, AuthStatus>.unmodifiable(nextStatuses),
      status: isActive ? status : state.status,
      lastError: isActive ? lastError : state.lastError,
    );
  }

  void _handleTransientRefreshError(
    String accountId,
    TwitchAuthException error, {
    required String reason,
  }) {
    _logger.log(
      'refresh_failed_transient',
      details:
          'reason=$reason accountId=$accountId code=${error.code.name} httpStatus=${error.httpStatus}',
    );
    _setAccountStatus(
      accountId,
      AuthStatus.reconnecting,
      lastError: error.code.name,
    );
    _scheduleRetryBackoff(accountId);
  }

  void _scheduleRetryBackoff(String accountId) {
    _retryBackoffTimers.remove(accountId)?.cancel();
    final attempt = _retryAttempts[accountId] ?? 0;
    final exponent = math.min(attempt, 6);
    final delayMs = math.min(
      _initialRetryDelay.inMilliseconds * (1 << exponent),
      _maxRetryDelay.inMilliseconds,
    );
    final nextAttempt = attempt + 1;
    _retryAttempts[accountId] = nextAttempt;
    final delay = Duration(milliseconds: delayMs);
    _logger.log(
      'refresh_retry_scheduled',
      details: 'accountId=$accountId attempt=$nextAttempt delayMs=$delayMs',
    );
    _retryBackoffTimers[accountId] = Timer(delay, () {
      if (!ref.mounted || state.accountById(accountId) == null) return;
      // ignore: unawaited_futures
      refreshToken(
        accountId: accountId,
        force: true,
        reason: 'backoff_retry_$nextAttempt',
      );
    });
  }

  void _cancelRetryTimer(String accountId) {
    _retryBackoffTimers.remove(accountId)?.cancel();
    _retryAttempts.remove(accountId);
  }

  void _scheduleProactiveRefresh(AuthAccount account) {
    final key = account.accountKey;
    _proactiveRefreshTimers.remove(key)?.cancel();
    if (!account.canRefresh || account.expiresAt == null) return;
    final now = _clock();
    const leadTime = Duration(minutes: 5);
    final refreshAt = account.expiresAt!.toUtc().subtract(leadTime);
    final delay = refreshAt.isAfter(now)
        ? refreshAt.difference(now)
        : const Duration(seconds: 1);
    _proactiveRefreshTimers[key] = Timer(delay, () {
      if (!ref.mounted || state.accountById(key) == null) return;
      // ignore: unawaited_futures
      refreshToken(
        accountId: key,
        force: true,
        reason: 'proactive_expiry',
      );
    });
  }

  /// Non-fatal background metadata sync after a refresh succeeds.
  Future<void> _revalidateSilently(AuthAccount refreshed) async {
    try {
      final validated = await _authService.validateToken(
        refreshed.accessToken,
        refreshToken: refreshed.refreshToken,
      );
      if (!ref.mounted) return;
      final current = state.accountById(refreshed.accountKey);
      // Only merge if this account still exists and hasn't rotated again.
      if (current == null || current.accessToken != refreshed.accessToken) {
        return;
      }
      final merged = current.copyWith(
        clientId: validated.clientId.isNotEmpty
            ? validated.clientId
            : current.clientId,
        userId: validated.userId.isNotEmpty ? validated.userId : current.userId,
        login: validated.login.isNotEmpty ? validated.login : current.login,
        displayName: validated.displayName.isNotEmpty
            ? validated.displayName
            : current.displayName,
        avatarUrl: validated.avatarUrl ?? current.avatarUrl,
        scopes: validated.scopes.isNotEmpty ? validated.scopes : current.scopes,
        expiresAt: validated.expiresAt ?? current.expiresAt,
      );
      _replaceAccountInState(merged);
      await _storage.saveAccount(merged);
      if (_autoSyncIntegrations) {
        await _callbacks.onProfileEnriched?.call(merged);
      }
    } catch (_) {
      // Never sign out or disrupt the already-persisted refreshed session.
    }
  }

  /// Signs out a specific account [accountId].
  ///
  /// - Never affects any other stored account's tokens or timers.
  /// - If [accountId] was active, switches to another stored account or to
  ///   anonymous (read-only) mode when no accounts remain.
  Future<void> signOutAccount(
    String accountId, {
    bool userInitiated = true,
    bool needsRelogin = false,
    String? reason,
  }) async {
    final removed = state.accountById(accountId);
    _proactiveRefreshTimers.remove(accountId)?.cancel();
    _cancelRetryTimer(accountId);

    final wasActive = state.activeAccountId == accountId;
    final remaining = state.accounts
        .where((a) => a.accountKey != accountId)
        .toList(growable: false);
    final nextStatuses = Map<String, AuthStatus>.from(state.perAccountStatus)
      ..remove(accountId);

    final AuthAccount? nextActive = wasActive
        ? (remaining.isNotEmpty ? remaining.first : null)
        : state.account;

    state = state.copyWith(
      account: nextActive,
      clearAccount: nextActive == null,
      accounts: List<AuthAccount>.unmodifiable(remaining),
      activeAccountId: nextActive?.accountKey,
      clearActiveAccountId: nextActive == null,
      perAccountStatus: Map<String, AuthStatus>.unmodifiable(nextStatuses),
      status: nextActive == null
          ? AuthStatus.signedOut
          : (nextStatuses[nextActive.accountKey] ?? AuthStatus.signedIn),
      needsRelogin: nextActive == null && !userInitiated ? needsRelogin : false,
      clearLastError: true,
    );

    if (remaining.isEmpty) {
      await _storage.clearAccount();
    } else {
      await _storage.removeAccount(
        accountId,
        remainingAccounts: remaining,
        nextActiveAccountId: nextActive?.accountKey,
      );
    }

    _logger.log(
      'auth_signed_out',
      details:
          'userInitiated=$userInitiated needsRelogin=$needsRelogin reason=${reason ?? (userInitiated ? "user_action" : "unknown")} prevLogin=${removed?.login ?? "(none)"} remaining=${remaining.length}',
    );

    if (wasActive && _autoSyncIntegrations) {
      await _callbacks.onAccountChanged?.call(nextActive);
    }
  }

  /// Signs out the currently active account (backwards-compatible).
  Future<void> signOut({
    bool userInitiated = true,
    bool needsRelogin = false,
    String? reason,
  }) async {
    final activeId = state.activeAccountId;
    if (activeId == null || activeId.isEmpty) {
      state = state.copyWith(
        clearAccount: true,
        accounts: const <AuthAccount>[],
        clearActiveAccountId: true,
        perAccountStatus: const <String, AuthStatus>{},
        status: AuthStatus.signedOut,
        needsRelogin: userInitiated ? false : needsRelogin,
        clearLastError: true,
      );
      await _storage.clearAccount();
      if (_autoSyncIntegrations) {
        await _callbacks.onAccountChanged?.call(null);
      }
      return;
    }
    await signOutAccount(
      activeId,
      userInitiated: userInitiated,
      needsRelogin: needsRelogin,
      reason: reason,
    );
  }

  /// Formats a redacted diagnostic log safe to copy to clipboard for support.
  Future<String> buildDiagnosticLog() {
    final acc = state.account;
    final clientId = (acc != null && acc.clientId.isNotEmpty)
        ? acc.clientId
        : TwitchAuthService.resolveClientId();
    return _logger.buildSupportReport(
      clientIdMasked: TwitchAuthService.maskClientId(clientId),
      authStatus: state.status.name,
      accountLogin: acc?.login,
      hasRefreshToken: acc?.canRefresh ?? false,
      expiresAt: acc?.expiresAt,
      needsRelogin: state.needsRelogin,
      lastError: state.lastError,
    );
  }
}
