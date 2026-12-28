import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/auth_event_logger.dart';
import '../../core/storage/app_storage.dart';
import '../services/twitch_auth_service.dart';

/// Connection/session health of the signed-in Twitch account.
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
    this.status = AuthStatus.signedOut,
    this.needsRelogin = false,
    this.lastError,
    this.hydrated = false,
  });

  final AuthAccount? account;
  final AuthStatus status;
  final bool needsRelogin;
  final String? lastError;
  final bool hydrated;

  bool get isSignedIn => account != null;
  bool get isReconnecting =>
      account != null && status == AuthStatus.reconnecting;

  AuthState copyWith({
    AuthAccount? account,
    bool clearAccount = false,
    AuthStatus? status,
    bool? needsRelogin,
    String? lastError,
    bool clearLastError = false,
    bool? hydrated,
  }) {
    final nextAccount = clearAccount ? null : (account ?? this.account);
    final nextStatus =
        status ??
        (nextAccount == null ? AuthStatus.signedOut : this.status);
    return AuthState(
      account: nextAccount,
      status: nextAccount == null ? AuthStatus.signedOut : nextStatus,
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

/// Optional hooks invoked when [AuthController] updates or clears the active
/// account, allowing IRC, EventSub, and EmoteRegistry to stay synchronized
/// without circular provider watches.
@immutable
class AuthSessionCallbacks {
  const AuthSessionCallbacks({
    this.onAccountChanged,
    this.onProfileEnriched,
  });

  final Future<void> Function(AuthAccount? account)? onAccountChanged;
  final Future<void> Function(AuthAccount account)? onProfileEnriched;
}

/// Single shared authentication controller for EchoChat.
///
/// Guarantees:
/// - Single source of truth, never recreated on channel tab switch.
/// - Single-flight token refresh: concurrent callers share one HTTP refresh.
/// - Persists the rotated refresh token atomically BEFORE exposing or using
///   the new access token.
/// - On a failed refresh (e.g. `invalid_grant`), re-reads token storage ONCE
///   in case another instance/call already rotated it, and retries once with
///   the latest refresh token.
/// - Only signs out on definitive auth rejection (after re-read retry) or
///   explicit user Sign out; preserves session and retries with exponential
///   backoff on transient network/timeout/5xx/429 errors.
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

  Timer? _proactiveRefreshTimer;
  Timer? _retryBackoffTimer;
  int _retryAttempt = 0;
  Future<AuthAccount?>? _refreshInFlight;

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
      _proactiveRefreshTimer?.cancel();
      _proactiveRefreshTimer = null;
      _retryBackoffTimer?.cancel();
      _retryBackoffTimer = null;
    });
    return const AuthState();
  }

  static String _normalizeToken(String raw) =>
      raw.replaceFirst(RegExp(r'^oauth:', caseSensitive: false), '').trim();

  /// Hydrates auth state from loaded settings (called once on startup).
  Future<AuthAccount?> hydrate(AuthAccount? loadedAccount) async {
    // Never overwrite an active account if the user signed in before startup
    // hydration completed.
    if (state.account != null) {
      if (!state.hydrated) {
        state = state.copyWith(hydrated: true);
      }
      return state.account;
    }

    if (loadedAccount == null) {
      state = state.copyWith(
        clearAccount: true,
        status: AuthStatus.signedOut,
        hydrated: true,
      );
      _logger.log('auth_hydrated', details: 'signed_out');
      return null;
    }

    final normalizedLoaded = loadedAccount.copyWith(
      accessToken: _normalizeToken(loadedAccount.accessToken),
    );

    state = state.copyWith(
      account: normalizedLoaded,
      status: AuthStatus.signedIn,
      needsRelogin: false,
      clearLastError: true,
      hydrated: true,
    );
    _logger.log(
      'auth_hydrated',
      details:
          'login=${normalizedLoaded.login} hasRefresh=${normalizedLoaded.canRefresh}',
    );

    AuthAccount activeAccount = normalizedLoaded;
    if (normalizedLoaded.canRefresh &&
        normalizedLoaded.isExpiringSoon(now: _clock())) {
      final refreshed = await refreshToken(
        force: true,
        reason: 'startup_expiring_soon',
      );
      if (!ref.mounted) return null;
      if (refreshed != null) {
        activeAccount = refreshed;
      } else if (state.account == null) {
        // Definitive refresh failure signed the user out.
        return null;
      } else {
        // Transient error kept session in reconnecting mode.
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

  /// Signs in (or replaces) the active Twitch account.
  /// Persists tokens atomically BEFORE updating state or notifying clients.
  Future<void> setAccount(
    AuthAccount account, {
    String reason = 'sign_in',
  }) async {
    final normalized = account.copyWith(
      accessToken: _normalizeToken(account.accessToken),
    );
    _cancelRetryTimer();
    await _storage.saveAccount(normalized);
    if (!ref.mounted) return;
    state = state.copyWith(
      account: normalized,
      status: AuthStatus.signedIn,
      needsRelogin: false,
      clearLastError: true,
      hydrated: true,
    );
    _scheduleProactiveRefresh(normalized);
    _logger.log(
      'auth_account_set',
      details:
          'reason=$reason login=${normalized.login} hasRefresh=${normalized.canRefresh}',
    );
    if (_autoSyncIntegrations) {
      await _callbacks.onAccountChanged?.call(normalized);
    }
  }

  /// Updates non-secret profile metadata (e.g. avatarUrl/displayName) without
  /// overwriting any newer access/refresh token that rotated concurrently.
  Future<void> updateProfileMetadata({
    required String login,
    String? displayName,
    String? avatarUrl,
  }) async {
    final current = state.account;
    if (current == null || current.login != login) return;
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
    state = state.copyWith(account: updated);
    await _storage.saveAccount(updated);
  }

  /// Single-flight token refresh.
  ///
  /// Concurrent callers share the exact same in-flight Future and trigger at
  /// most ONE HTTP `POST /oauth2/token` refresh request.
  ///
  /// If [failedAccessToken] is supplied and the current token in memory has
  /// already rotated away from it, returns the current account immediately
  /// without issuing another refresh request.
  Future<AuthAccount?> refreshToken({
    bool force = false,
    String? failedAccessToken,
    String reason = 'manual',
  }) {
    final normalizedFailed = failedAccessToken != null
        ? _normalizeToken(failedAccessToken)
        : null;
    final existing = state.account;
    if (existing != null &&
        normalizedFailed != null &&
        normalizedFailed.isNotEmpty &&
        _normalizeToken(existing.accessToken) != normalizedFailed) {
      _logger.log(
        'refresh_skipped_already_rotated',
        details: 'reason=$reason',
      );
      return Future<AuthAccount?>.value(existing);
    }

    final inFlight = _refreshInFlight;
    if (inFlight != null) {
      _logger.log('refresh_coalesced', details: 'reason=$reason');
      return inFlight;
    }

    final future = _performRefresh(
      force: force,
      failedAccessToken: normalizedFailed,
      reason: reason,
    );
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    });
    return future;
  }

  Future<AuthAccount?> _performRefresh({
    required bool force,
    required String? failedAccessToken,
    required String reason,
  }) async {
    var account = state.account;
    if (account == null) return null;

    if (failedAccessToken != null &&
        failedAccessToken.isNotEmpty &&
        account.accessToken != failedAccessToken) {
      _logger.log(
        'refresh_skipped_already_rotated',
        details: 'reason=$reason',
      );
      return account;
    }

    if (!force && !account.isExpiringSoon(now: _clock())) {
      return account;
    }

    var refreshToken = account.refreshToken?.trim() ?? '';
    if (refreshToken.isEmpty) {
      // Re-read storage once in case a refresh token was persisted on disk.
      final stored = await _storage.readTokens();
      if (!ref.mounted) return null;
      if (stored != null &&
          stored.refreshToken != null &&
          stored.refreshToken!.isNotEmpty) {
        account = account.copyWith(
          accessToken: stored.accessToken,
          refreshToken: stored.refreshToken,
          expiresAt: stored.expiresAt ?? account.expiresAt,
        );
        state = state.copyWith(account: account);
        refreshToken = stored.refreshToken!;
      } else {
        if (force) {
          _logger.log(
            'refresh_failed_definitive',
            details: 'reason=$reason cause=no_refresh_token',
          );
          await signOut(
            userInitiated: false,
            needsRelogin: true,
            reason: 'no_refresh_token',
          );
        }
        return null;
      }
    }

    _logger.log('refresh_started', details: 'reason=$reason');

    try {
      return await _exchangeAndPersist(
        account: account,
        refreshTokenToUse: refreshToken,
        reason: reason,
      );
    } on TwitchAuthException catch (e) {
      if (!ref.mounted) return null;

      if (e.isTransient) {
        _handleTransientRefreshError(e, reason: reason);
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

      // Unexpected non-definitive error: preserve session and retry with backoff.
      _handleTransientRefreshError(e, reason: reason);
      return null;
    } catch (e) {
      if (!ref.mounted) return null;
      _logger.log(
        'refresh_failed_transient',
        details: 'reason=$reason unexpected=$e',
      );
      state = state.copyWith(
        status: AuthStatus.reconnecting,
        lastError: 'transientError',
      );
      _scheduleRetryBackoff();
      return null;
    }
  }

  /// Exchanges [refreshTokenToUse] via `POST /oauth2/token`, atomically
  /// persists the NEW refresh + access tokens to storage BEFORE updating
  /// in-memory state or notifying consumers, then schedules background
  /// validation/profile enrichment.
  Future<AuthAccount> _exchangeAndPersist({
    required AuthAccount account,
    required String refreshTokenToUse,
    required String reason,
  }) async {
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

    // CRITICAL: Persist the rotated refresh token atomically BEFORE using or
    // returning the new access token.
    await _storage.saveAccount(updated);
    if (!ref.mounted) return updated;

    _cancelRetryTimer();
    state = state.copyWith(
      account: updated,
      status: AuthStatus.signedIn,
      needsRelogin: false,
      clearLastError: true,
    );
    _scheduleProactiveRefresh(updated);
    _logger.log(
      'refresh_succeeded',
      details:
          'reason=$reason rotated=${nextRefresh != refreshTokenToUse} expiresAt=${nextExpiresAt?.toUtc().toIso8601String() ?? "unknown"}',
    );

    if (_autoSyncIntegrations) {
      unawaited(_callbacks.onAccountChanged?.call(updated));
    }
    unawaited(_revalidateSilently(updated));
    return updated;
  }

  /// After a definitive refresh error (`invalid_grant` / 400 / 401), re-reads
  /// token storage ONCE (another call or app instance may have already rotated
  /// the refresh token). Retries once with the latest refresh token; only signs
  /// out if no newer token exists or the retry also fails definitively.
  Future<AuthAccount?> _recoverViaStorageRereadOrSignOut({
    required AuthAccount account,
    required String triedRefreshToken,
    required String? failedAccessToken,
    required TwitchAuthException initialError,
    required String reason,
  }) async {
    _logger.log(
      'refresh_failed_definitive_rereading_storage',
      details:
          'reason=$reason httpStatus=${initialError.httpStatus} oauthError=${initialError.oauthError ?? initialError.code.name}',
    );

    final stored = await _storage.readTokens();
    if (!ref.mounted) return null;

    if (stored != null) {
      final storedRefresh = stored.refreshToken?.trim() ?? '';
      if (storedRefresh.isNotEmpty && storedRefresh != triedRefreshToken) {
        _logger.log(
          'refresh_reread_found_newer_token',
          details: 'reason=$reason retrying_once',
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
              retryErr,
              reason: '${reason}_reread_retry',
            );
            return null;
          }
          _logger.log(
            'refresh_reread_retry_failed_definitive',
            details:
                'httpStatus=${retryErr.httpStatus} oauthError=${retryErr.oauthError ?? retryErr.code.name}',
          );
        } catch (e) {
          if (!ref.mounted) return null;
          _logger.log(
            'refresh_reread_retry_failed_transient',
            details: '$e',
          );
          state = state.copyWith(
            status: AuthStatus.reconnecting,
            lastError: 'transientError',
          );
          _scheduleRetryBackoff();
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
        _cancelRetryTimer();
        state = state.copyWith(
          account: adopted,
          status: AuthStatus.signedIn,
          needsRelogin: false,
          clearLastError: true,
        );
        _scheduleProactiveRefresh(adopted);
        _logger.log(
          'refresh_reread_adopted_access_token',
          details: 'reason=$reason',
        );
        if (_autoSyncIntegrations) {
          unawaited(_callbacks.onAccountChanged?.call(adopted));
        }
        return adopted;
      }
    }

    _logger.log(
      'refresh_failed_definitive_signing_out',
      details:
          'reason=$reason httpStatus=${initialError.httpStatus} code=${initialError.code.name}',
    );
    await signOut(
      userInitiated: false,
      needsRelogin: true,
      reason: 'definitive_${initialError.code.name}',
    );
    return null;
  }

  void _handleTransientRefreshError(
    TwitchAuthException error, {
    required String reason,
  }) {
    _logger.log(
      'refresh_failed_transient',
      details:
          'reason=$reason code=${error.code.name} httpStatus=${error.httpStatus}',
    );
    state = state.copyWith(
      status: AuthStatus.reconnecting,
      lastError: error.code.name,
    );
    _scheduleRetryBackoff();
  }

  void _scheduleRetryBackoff() {
    _retryBackoffTimer?.cancel();
    final exponent = math.min(_retryAttempt, 6);
    final delayMs = math.min(
      _initialRetryDelay.inMilliseconds * (1 << exponent),
      _maxRetryDelay.inMilliseconds,
    );
    _retryAttempt++;
    final delay = Duration(milliseconds: delayMs);
    _logger.log(
      'refresh_retry_scheduled',
      details: 'attempt=$_retryAttempt delayMs=$delayMs',
    );
    _retryBackoffTimer = Timer(delay, () {
      if (!ref.mounted || state.account == null) return;
      // ignore: unawaited_futures
      refreshToken(force: true, reason: 'backoff_retry_$_retryAttempt');
    });
  }

  void _cancelRetryTimer() {
    _retryBackoffTimer?.cancel();
    _retryBackoffTimer = null;
    _retryAttempt = 0;
  }

  void _scheduleProactiveRefresh(AuthAccount account) {
    _proactiveRefreshTimer?.cancel();
    _proactiveRefreshTimer = null;
    if (!account.canRefresh || account.expiresAt == null) return;
    final now = _clock();
    const leadTime = Duration(minutes: 5);
    final refreshAt = account.expiresAt!.toUtc().subtract(leadTime);
    final delay = refreshAt.isAfter(now)
        ? refreshAt.difference(now)
        : const Duration(seconds: 1);
    _proactiveRefreshTimer = Timer(delay, () {
      if (!ref.mounted || state.account == null) return;
      // ignore: unawaited_futures
      refreshToken(force: true, reason: 'proactive_expiry');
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
      final current = state.account;
      // Only merge if the same account is still active and hasn't rotated again.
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
      state = state.copyWith(account: merged);
      await _storage.saveAccount(merged);
      if (_autoSyncIntegrations) {
        await _callbacks.onProfileEnriched?.call(merged);
      }
    } catch (_) {
      // Never sign out or disrupt the already-persisted refreshed session.
    }
  }

  /// Signs out the current account (either user-initiated or definitive auth
  /// failure). Clears persisted tokens and notifies IRC/EventSub.
  Future<void> signOut({
    bool userInitiated = true,
    bool needsRelogin = false,
    String? reason,
  }) async {
    _proactiveRefreshTimer?.cancel();
    _proactiveRefreshTimer = null;
    _cancelRetryTimer();

    final prevLogin = state.account?.login;
    state = state.copyWith(
      clearAccount: true,
      status: AuthStatus.signedOut,
      needsRelogin: userInitiated ? false : needsRelogin,
      clearLastError: true,
    );
    await _storage.clearAccount();
    _logger.log(
      'auth_signed_out',
      details:
          'userInitiated=$userInitiated needsRelogin=$needsRelogin reason=${reason ?? (userInitiated ? "user_action" : "unknown")} prevLogin=${prevLogin ?? "(none)"}',
    );
    if (_autoSyncIntegrations) {
      await _callbacks.onAccountChanged?.call(null);
    }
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
