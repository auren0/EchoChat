import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../models/moderation.dart';
import '../services/twitch_auth_service.dart';
import '../services/twitch_helix_service.dart';
import '../state/echochat_providers.dart';
import 'chat_message_row.dart';
import 'echochat_text_field.dart';
import 'emote_hover_preview.dart';

/// Chatterino-style User Card dialog showing profile info, sub/follow age,
/// configurable moderation controls + timeout duration slider, and per-channel
/// message history.
class UserCardDialog extends ConsumerStatefulWidget {
  const UserCardDialog({
    super.key,
    required this.message,
    required this.tab,
  });

  final ChatMessage message;
  final ChannelTabSession tab;

  @override
  ConsumerState<UserCardDialog> createState() => _UserCardDialogState();
}

class _UserCardDialogState extends ConsumerState<UserCardDialog> {
  static const List<({String label, int seconds})> _timeoutSteps =
      <({String label, int seconds})>[
        (label: '10s', seconds: 10),
        (label: '30s', seconds: 30),
        (label: '1m', seconds: 60),
        (label: '5m', seconds: 300),
        (label: '10m', seconds: 600),
        (label: '30m', seconds: 1800),
        (label: '1h', seconds: 3600),
        (label: '6h', seconds: 21600),
        (label: '24h', seconds: 86400),
        (label: '1w', seconds: 604800),
        (label: '2w', seconds: 1209600),
      ];

  final TextEditingController _reasonCtrl = TextEditingController();
  TwitchUserProfile? _profile;
  bool _loadingProfile = true;
  int _sliderIndex = 4; // default 10m
  bool _busyMod = false;
  String? _modStatus;
  bool _modError = false;
  final SmoothScrollController _historyScrollCtrl = SmoothScrollController();
  final EmoteHoverPreviewController _hoverPreview =
      EmoteHoverPreviewController();
  final GlobalKey _hoverRegionKey = GlobalKey();

  void _onHistoryScroll() {
    _hoverPreview.hide(immediate: true);
  }

  @override
  void initState() {
    super.initState();
    _historyScrollCtrl.addListener(_onHistoryScroll);
    if (widget.message.platform == ChatPlatform.twitch) {
      // ignore: unawaited_futures
      _loadProfile();
    } else {
      _loadingProfile = false;
    }
  }

  @override
  void dispose() {
    _hoverPreview.dispose();
    _reasonCtrl.dispose();
    _historyScrollCtrl
      ..removeListener(_onHistoryScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final account = ref.read(authControllerProvider).account;
    final profile = await ref
        .read(twitchHelixServiceProvider)
        .fetchUserProfile(
          login: widget.message.username,
          channelLogin: widget.tab.channel,
          account: account,
        );
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _loadingProfile = false;
    });
  }

  Future<void> _runModAction({
    required ModActionType type,
    int? durationSeconds,
  }) async {
    final account = ref.read(authControllerProvider).account;
    if (account == null) {
      setState(() {
        _modError = true;
        _modStatus = 'Sign in to Twitch in Settings to moderate.';
      });
      return;
    }
    final broadcasterId =
        widget.tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(widget.tab.channel);
    final targetUserId = widget.message.userId.isNotEmpty
        ? widget.message.userId
        : (_profile?.id ?? '');
    if (broadcasterId == null || broadcasterId.isEmpty) {
      setState(() {
        _modError = true;
        _modStatus = 'Channel room ID not available yet.';
      });
      return;
    }

    setState(() {
      _busyMod = true;
      _modStatus = null;
    });

    final helix = ref.read(twitchHelixServiceProvider);
    final ({bool ok, String message}) res;
    if (type == ModActionType.delete) {
      res = await helix.deleteMessage(
        account: account,
        broadcasterId: broadcasterId,
        messageId: widget.message.id,
      );
      if (res.ok) widget.tab.buffer.markDeletedById(widget.message.id);
    } else if (type == ModActionType.unban) {
      if (targetUserId.isEmpty) {
        setState(() {
          _busyMod = false;
          _modError = true;
          _modStatus = 'Target user ID unavailable.';
        });
        return;
      }
      res = await helix.unbanUser(
        account: account,
        broadcasterId: broadcasterId,
        targetUserId: targetUserId,
      );
    } else {
      if (targetUserId.isEmpty) {
        setState(() {
          _busyMod = false;
          _modError = true;
          _modStatus = 'Target user ID unavailable.';
        });
        return;
      }
      final effectiveDur = type == ModActionType.ban
          ? null
          : (HardwareKeyboard.instance.isShiftPressed && durationSeconds != null
                ? shiftEscalatedTimeout(durationSeconds)
                : durationSeconds);
      res = await helix.banOrTimeoutUser(
        account: account,
        broadcasterId: broadcasterId,
        targetUserId: targetUserId,
        durationSeconds: effectiveDur,
        reason: _reasonCtrl.text.trim(),
      );
      if (res.ok) {
        widget.tab.buffer.markDeletedByUser(
          widget.message.username,
          timeoutDurationSeconds: effectiveDur,
        );
      }
    }

    final friendlyDetail = !res.ok && mounted
        ? TwitchHelixService.friendlyModError(res.message, context.l10n)
        : res.message;

    ref
        .read(chatSessionProvider.notifier)
        .recordModLog(
          ModLogEntry(
            id: 'uc_${DateTime.now().microsecondsSinceEpoch}',
            timestamp: DateTime.now(),
            channel: widget.tab.channel,
            broadcasterId: broadcasterId,
            action: type.name,
            targetUser: widget.message.username,
            targetUserId: targetUserId,
            durationSeconds: durationSeconds,
            reason: _reasonCtrl.text.trim(),
            ok: res.ok,
            detail: friendlyDetail,
          ),
        );

    if (!mounted) return;
    setState(() {
      _busyMod = false;
      _modError = !res.ok;
      _modStatus = friendlyDetail;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final emoteCache = ref.watch(emoteCacheProvider);
    final emoteClock = ref.watch(sharedEmoteClockProvider);
    final settings = ref.watch(settingsProvider);
    final history = widget.tab.buffer.messagesByUser(
      widget.message.username,
      limit: 120,
    );
    final step = _timeoutSteps[_sliderIndex];
    final subMonths = widget.message.subMonths ?? _profile?.subMonths;
    ref.listen<bool>(
      settingsProvider.select((s) => s.emoteHoverPreview),
      (prev, next) {
        if (!next && _hoverPreview.hasOverlayEntry) {
          _hoverPreview.hide(immediate: true);
        }
      },
    );

    return Dialog(
      child: MouseRegion(
        onExit: (_) => _hoverPreview.hide(),
        child: Listener(
          key: _hoverRegionKey,
          behavior: HitTestBehavior.translucent,
          onPointerHover: (event) {
            if (!settings.emoteHoverPreview) {
              _hoverPreview.hide();
              return;
            }
            final box =
                _hoverRegionKey.currentContext?.findRenderObject()
                    as RenderBox?;
            final target = box == null
                ? null
                : resolveEmoteHoverTarget(box, event.position);
            _hoverPreview.handleHover(
              context: context,
              globalPosition: event.position,
              target: target,
              emoteCache: emoteCache,
              emoteClock: emoteClock,
              enabled: settings.emoteHoverPreview,
              size: settings.emotePreviewSize,
              delay: settings.emotePreviewDelay,
            );
          },
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _hoverPreview.hide(immediate: true);
            }
          },
          onPointerDown: (_) => _hoverPreview.hide(immediate: true),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Header with avatar, name (with 7TV paint), badges, close
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 12),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: scheme.primaryContainer,
                    backgroundImage: _profile?.profileImageUrl != null
                        ? NetworkImage(_profile!.profileImageUrl!)
                        : null,
                    child: _profile?.profileImageUrl == null
                        ? Text(
                            widget.message.displayName[0].toUpperCase(),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: scheme.onPrimaryContainer,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            for (final badge in widget.message.badges)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: CachedEmoteWidget(
                                  url: badge.url,
                                  cacheKey: badge.cacheKey,
                                  fallbackCode: '',
                                  cache: emoteCache,
                                  clock: emoteClock,
                                  height: 16,
                                  tooltip: badge.title,
                                ),
                              ),
                            Flexible(
                              child: widget.message.paint != null
                                  ? ShaderMask(
                                      blendMode: BlendMode.srcIn,
                                      shaderCallback:
                                          widget.message.paint!.createShader,
                                      child: Text(
                                        widget.message.displayName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    )
                                  : Text(
                                      widget.message.displayName,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color:
                                            widget.message.userColor ??
                                            scheme.onSurface,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: <Widget>[
                            Text(
                              '@${widget.message.username} · #${widget.tab.channel}',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (subMonths != null && subMonths > 0)
                              _pill(
                                context,
                                'Sub ${subMonths}mo',
                                scheme.primaryContainer,
                                scheme.onPrimaryContainer,
                              ),
                            if (_profile?.followedAt != null)
                              _pill(
                                context,
                                'Follow since ${_fmtDate(_profile!.followedAt!)}',
                                scheme.secondaryContainer,
                                scheme.onSecondaryContainer,
                              ),
                            if (_profile?.createdAt != null)
                              _pill(
                                context,
                                'Joined ${_fmtDate(_profile!.createdAt!)}',
                                scheme.surfaceContainerHighest,
                                scheme.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
                  ),
                ],
              ),
            ),
            // Mutually exclusive profile bio/loading area (never show both at once)
            EchoChatAnimatedSize(
              useFastDuration: true,
              child: EchoChatAnimatedSwitcher(
                useFastDuration: true,
                alignment: Alignment.topLeft,
                child: _loadingProfile
                    ? const Padding(
                        key: ValueKey<String>('profile-loading'),
                        padding: EdgeInsets.fromLTRB(18, 0, 18, 10),
                        child: Row(
                          children: <Widget>[
                            EchoChatShimmerBox(
                              width: 90,
                              height: 14,
                              borderRadius: 6,
                            ),
                            SizedBox(width: 8),
                            EchoChatShimmerBox(
                              width: 120,
                              height: 14,
                              borderRadius: 6,
                            ),
                          ],
                        ),
                      )
                    : (_profile?.description != null &&
                          _profile!.description!.trim().isNotEmpty)
                    ? Padding(
                        key: const ValueKey<String>('profile-bio'),
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                        child: Text(
                          _profile!.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('profile-none'),
                      ),
              ),
            ),
            const Divider(height: 1),

            // Moderation panel (Twitch channels)
            if (widget.message.platform == ChatPlatform.twitch)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (settings.account != null &&
                        settings.account!.scopes.isNotEmpty &&
                        settings.account!
                            .missingScopes(TwitchAuthService.moderationScopes)
                            .isNotEmpty) ...<Widget>[
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          l10n.reloginRequiredScopes(
                            settings.account!
                                .missingScopes(
                                  TwitchAuthService.moderationScopes,
                                )
                                .join(', '),
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                    // Quick configurable action buttons + Unban + Copy
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final btn in settings.modButtons)
                          FilledButton.tonalIcon(
                            onPressed: _busyMod
                                ? null
                                : () => _runModAction(
                                    type: btn.type,
                                    durationSeconds: btn.durationSeconds,
                                  ),
                            style: EchoChatSizing.rowButtonStyle(
                              height: EchoChatSizing.compactHeight,
                              radius: EchoChatSizing.compactRadius,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              backgroundColor: btn.type == ModActionType.ban
                                  ? scheme.errorContainer
                                  : null,
                              foregroundColor: btn.type == ModActionType.ban
                                  ? scheme.onErrorContainer
                                  : null,
                            ),
                            icon: Icon(btn.toButton().icon, size: 15),
                            label: Text(btn.label),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: _busyMod
                              ? null
                              : () => _runModAction(type: ModActionType.unban),
                          style: EchoChatSizing.rowButtonStyle(
                            height: EchoChatSizing.compactHeight,
                            radius: EchoChatSizing.compactRadius,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(
                            FluentIcons.arrow_undo_20_regular,
                            size: 20,
                          ),
                          label: Text(l10n.unbanLabel),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: widget.message.displayName),
                            );
                            setState(() {
                              _modError = false;
                              _modStatus = l10n.copiedToClipboard;
                            });
                          },
                          style: EchoChatSizing.rowButtonStyle(
                            height: EchoChatSizing.compactHeight,
                            radius: EchoChatSizing.compactRadius,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(
                            FluentIcons.copy_20_regular,
                            size: 20,
                          ),
                          label: Text(l10n.copyLabel),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Custom Timeout Slider + Reason
                    Row(
                      children: <Widget>[
                        Text(
                          l10n.timeoutLabel(step.label),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: _sliderIndex.toDouble(),
                            max: (_timeoutSteps.length - 1).toDouble(),
                            divisions: _timeoutSteps.length - 1,
                            label: step.label,
                            onChanged: (v) =>
                                setState(() => _sliderIndex = v.round()),
                          ),
                        ),
                        FilledButton(
                          onPressed: _busyMod
                              ? null
                              : () => _runModAction(
                                  type: ModActionType.timeout,
                                  durationSeconds: step.seconds,
                                ),
                          child: Text(l10n.timeoutAction(step.label)),
                        ),
                      ],
                    ),
                    EchoChatTextField(
                      controller: _reasonCtrl,
                      hintText: l10n.optionalModReason,
                    ),
                    EchoChatAnimatedReveal(
                      visible: _modStatus != null,
                      useFastDuration: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _modStatus ?? '',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _modError ? scheme.error : scheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1),

            // Message history header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
              child: Text(
                l10n.channelHistory(history.length),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),

            // Scrollable history
            Expanded(
              child: history.isEmpty
                  ? Center(
                      child: Text(
                        l10n.noMessagesInSession,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      controller: _historyScrollCtrl,
                      itemCount: history.length,
                      itemBuilder: (context, index) {
                        final msg = history[index];
                        return ChatMessageRow(
                          message: msg,
                          rowIndex: index,
                          emoteCache: emoteCache,
                          emoteClock: emoteClock,
                          fontSize: settings.fontSize - 0.5,
                        );
                      },
                    ),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  static String _fmtDate(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }
}
