import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../services/twitch_auth_service.dart';
import '../state/echochat_providers.dart';

/// Maps a [TwitchAuthErrorCode] to a localized, user-facing message.
String localizedTwitchAuthError(
  AppLocalizations l10n,
  TwitchAuthErrorCode code,
) {
  return switch (code) {
    TwitchAuthErrorCode.noInternet => l10n.authErrNoInternet,
    TwitchAuthErrorCode.transientError => l10n.authErrTransient,
    TwitchAuthErrorCode.codeExpired => l10n.authErrCodeExpired,
    TwitchAuthErrorCode.accessDenied => l10n.authErrAccessDenied,
    TwitchAuthErrorCode.invalidClientId => l10n.authErrInvalidClientId,
    TwitchAuthErrorCode.unexpectedResponse => l10n.authErrUnexpected,
    TwitchAuthErrorCode.refreshFailed => l10n.authErrRefreshFailed,
    TwitchAuthErrorCode.cancelled => l10n.loginCancelled,
  };
}

/// Formats safe diagnostic details for "Copy details" (never contains tokens).
String formatAuthDiagnosticDetails({
  required String clientId,
  required TwitchAuthException error,
}) {
  final buf = StringBuffer()
    ..writeln('EchoChat Twitch Auth Diagnostics')
    ..writeln('Error code: ${error.code.name}')
    ..writeln('Client ID: ${TwitchAuthService.maskClientId(clientId)}');
  if (error.httpStatus != null) {
    buf.writeln('HTTP status: ${error.httpStatus}');
  }
  buf.writeln('Details: ${error.debugDetails}');
  return buf.toString().trim();
}

/// Modal dialog that guides the user through Twitch's Device Code Grant flow:
/// requests a user code, copies it & opens `twitch.tv/activate`, shows a live
/// countdown and animated waiting indicator, and polls until authorized.
class TwitchDeviceLoginDialog extends ConsumerStatefulWidget {
  const TwitchDeviceLoginDialog({super.key, required this.clientId});

  final String clientId;

  @override
  ConsumerState<TwitchDeviceLoginDialog> createState() =>
      _TwitchDeviceLoginDialogState();
}

class _TwitchDeviceLoginDialogState
    extends ConsumerState<TwitchDeviceLoginDialog>
    with TickerProviderStateMixin {
  AnimationController? _pulseCtrl;

  DeviceCodeSession? _session;
  TwitchAuthException? _error;
  bool _requestingCode = true;
  bool _cancelled = false;
  bool _codeCopiedFeedback = false;
  bool _linkCopiedFeedback = false;
  bool _detailsCopiedFeedback = false;
  Timer? _countdownTimer;
  Timer? _copyFeedbackTimer;
  Timer? _linkCopyFeedbackTimer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    // ignore: unawaited_futures
    _beginFlow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  void _syncPulse() {
    final motion = EchoChatMotion.of(context);
    final shouldPulse = motion.isFull && _session != null && _error == null && !_requestingCode;
    if (shouldPulse) {
      _pulseCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..repeat(reverse: true);
    } else {
      _pulseCtrl?.dispose();
      _pulseCtrl = null;
    }
  }

  @override
  void dispose() {
    _cancelled = true;
    _countdownTimer?.cancel();
    _copyFeedbackTimer?.cancel();
    _linkCopyFeedbackTimer?.cancel();
    _pulseCtrl?.dispose();
    super.dispose();
  }

  Future<void> _beginFlow() async {
    _countdownTimer?.cancel();
    setState(() {
      _requestingCode = true;
      _error = null;
      _session = null;
      _cancelled = false;
      _codeCopiedFeedback = false;
      _linkCopiedFeedback = false;
      _detailsCopiedFeedback = false;
    });

    final auth = ref.read(twitchAuthServiceProvider);
    try {
      final session = await auth.startDeviceCodeFlow(clientId: widget.clientId);
      if (!mounted || _cancelled) return;
      setState(() {
        _session = session;
        _requestingCode = false;
        _remaining = session.expiresAt.difference(DateTime.now().toUtc());
      });
      _syncPulse();
      _startCountdown(session);

      final account = await auth.pollUntilAuthorized(
        clientId: widget.clientId,
        session: session,
        isCancelled: () => _cancelled || !mounted,
      );
      if (!mounted || _cancelled) return;
      Navigator.of(context).pop<AuthAccount>(account);
    } on TwitchAuthException catch (e) {
      if (!mounted || _cancelled || e.code == TwitchAuthErrorCode.cancelled) {
        return;
      }
      _countdownTimer?.cancel();
      setState(() {
        _requestingCode = false;
        _error = e;
      });
      _syncPulse();
    } catch (e) {
      if (!mounted || _cancelled) return;
      _countdownTimer?.cancel();
      final wrapped = TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        debugDetails: 'Unexpected sign-in failure: $e',
      );
      setState(() {
        _requestingCode = false;
        _error = wrapped;
      });
    }
  }

  void _startCountdown(DeviceCodeSession session) {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final left = session.expiresAt.difference(DateTime.now().toUtc());
      setState(() {
        _remaining = left.isNegative ? Duration.zero : left;
      });
    });
  }

  Future<void> _copyCodeOnly() async {
    final code = _session?.userCode;
    if (code == null || code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    _copyFeedbackTimer?.cancel();
    setState(() => _codeCopiedFeedback = true);
    _copyFeedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _codeCopiedFeedback = false);
    });
  }

  Future<void> _openActivateAndCopy() async {
    final session = _session;
    if (session == null) return;
    await _copyCodeOnly();
    await launchUrl(
      session.verificationUri,
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _copyActivationLink() async {
    final uri = _session?.verificationUri;
    if (uri == null) return;
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (!mounted) return;
    _linkCopyFeedbackTimer?.cancel();
    setState(() => _linkCopiedFeedback = true);
    _linkCopyFeedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _linkCopiedFeedback = false);
    });
  }

  Future<void> _copyErrorDetails() async {
    final err = _error;
    if (err == null) return;
    final details = formatAuthDiagnosticDetails(
      clientId: widget.clientId,
      error: err,
    );
    await Clipboard.setData(ClipboardData(text: details));
    if (!mounted) return;
    setState(() => _detailsCopiedFeedback = true);
    Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _detailsCopiedFeedback = false);
    });
  }

  String _formatCountdown(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 99 * 60 + 59);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header
              Row(
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ext.twitchAccent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      FluentIcons.shield_keyhole_20_regular,
                      size: 20,
                      color: ext.twitchAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.deviceLoginTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      _cancelled = true;
                      Navigator.of(context).pop<AuthAccount?>();
                    },
                    icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              EchoChatAnimatedSize(
                useFastDuration: true,
                child: EchoChatAnimatedSwitcher(
                  useFastDuration: true,
                  slideOffset: const Offset(0, 0.04),
                  child: _buildBody(context, scheme, ext, l10n),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ColorScheme scheme,
    EchoChatThemeData ext,
    AppLocalizations l10n,
  ) {
    if (_requestingCode) {
      return Padding(
        key: const ValueKey<String>('loading'),
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: ext.twitchAccent,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.deviceLoginRequestingCode,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      final err = _error!;
      return Column(
        key: const ValueKey<String>('error'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  FluentIcons.error_circle_20_regular,
                  size: 20,
                  color: scheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    localizedTwitchAuthError(l10n, err.code),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: _copyErrorDetails,
                style: EchoChatSizing.rowButtonStyle(),
                icon: Icon(
                  _detailsCopiedFeedback
                      ? FluentIcons.checkmark_20_regular
                      : FluentIcons.copy_20_regular,
                  size: 18,
                ),
                label: Text(
                  _detailsCopiedFeedback
                      ? l10n.deviceLoginDetailsCopied
                      : l10n.deviceLoginCopyDetails,
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _beginFlow,
                style: EchoChatSizing.rowButtonStyle(
                  backgroundColor: ext.twitchAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(FluentIcons.arrow_clockwise_20_regular, size: 18),
                label: Text(l10n.deviceLoginTryAgain),
              ),
            ],
          ),
        ],
      );
    }

    final session = _session!;
    return Column(
      key: const ValueKey<String>('code'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.deviceLoginStepHint,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),

        // Large copyable code box
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: ext.twitchAccent.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            children: <Widget>[
              Text(
                l10n.deviceLoginCodeLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SelectableText(
                    session.userCode,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3.2,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: l10n.deviceLoginCopyCode,
                    onPressed: _copyCodeOnly,
                    style: EchoChatSizing.rowIconButtonStyle(),
                    icon: Icon(
                      _codeCopiedFeedback
                          ? FluentIcons.checkmark_20_regular
                          : FluentIcons.copy_20_regular,
                      size: 20,
                      color: _codeCopiedFeedback
                          ? const Color(0xFF38D39F)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              EchoChatAnimatedReveal(
                visible: _codeCopiedFeedback,
                useFastDuration: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    l10n.deviceLoginCodeCopied,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF38D39F),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Primary action row: Open twitch.tv/activate + Copy link (uniform height)
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.icon(
                onPressed: _openActivateAndCopy,
                style: EchoChatSizing.rowButtonStyle(
                  height: 42,
                  backgroundColor: ext.twitchAccent,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(FluentIcons.open_20_regular, size: 19),
                label: Text(l10n.deviceLoginOpenActivate),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const ValueKey<String>('device-login-copy-link'),
              onPressed: _copyActivationLink,
              style: EchoChatSizing.rowButtonStyle(height: 42),
              icon: Icon(
                _linkCopiedFeedback
                    ? FluentIcons.checkmark_20_regular
                    : FluentIcons.link_20_regular,
                size: 18,
                color: _linkCopiedFeedback ? const Color(0xFF38D39F) : null,
              ),
              label: Text(
                _linkCopiedFeedback
                    ? l10n.deviceLoginLinkCopied
                    : l10n.deviceLoginCopyLink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Clear multi-account browser-session guidance note
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                FluentIcons.info_20_regular,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.deviceLoginOtherAccountNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Animated waiting state + countdown
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: <Widget>[
              if (_pulseCtrl != null)
                FadeTransition(
                  opacity: Tween<double>(begin: 0.45, end: 1.0).animate(
                    CurvedAnimation(
                      parent: _pulseCtrl!,
                      curve: Curves.easeInOut,
                    ),
                  ),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: ext.twitchAccent,
                    ),
                  ),
                )
              else
                Icon(
                  FluentIcons.clock_20_regular,
                  size: 16,
                  color: ext.twitchAccent,
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.deviceLoginWaiting,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                l10n.deviceLoginExpiresIn(_formatCountdown(_remaining)),
                style: TextStyle(
                  fontSize: 12,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () {
              _cancelled = true;
              Navigator.of(context).pop<AuthAccount?>();
            },
            style: EchoChatSizing.rowButtonStyle(),
            child: Text(l10n.cancel),
          ),
        ),
      ],
    );
  }
}
