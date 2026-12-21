import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../services/twitch_helix_service.dart';

/// Twitch-style channel header displayed above each chat view showing
/// channel avatar, display name, LIVE dot + live uptime, viewer count,
/// stream title, and category.
class ChannelHeader extends StatefulWidget {
  const ChannelHeader({
    super.key,
    required this.channel,
    required this.platform,
    this.info,
    this.onOpenStream,
    this.onOpenModLog,
    this.modLogCount = 0,
    this.onToggleChatterList,
    this.chatterListOpen = false,
    this.hotkeys = const HotkeyBindings(),
  });

  final String channel;
  final ChatPlatform platform;
  final ChannelStreamInfo? info;
  final VoidCallback? onOpenStream;
  final VoidCallback? onOpenModLog;
  final int modLogCount;
  final VoidCallback? onToggleChatterList;
  final bool chatterListOpen;
  final HotkeyBindings hotkeys;

  @override
  State<ChannelHeader> createState() => _ChannelHeaderState();
}

class _ChannelHeaderState extends State<ChannelHeader> {
  Timer? _uptimeTicker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(ChannelHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.info?.isLive != widget.info?.isLive) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    _uptimeTicker?.cancel();
    _uptimeTicker = null;
    if (widget.info?.isLive == true) {
      _uptimeTicker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _uptimeTicker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final l10n = context.l10n;
    final info = widget.info;
    final displayName = info?.displayName.isNotEmpty == true
        ? info!.displayName
        : widget.channel;
    final isLive = info?.isLive ?? false;
    final accent = widget.platform == ChatPlatform.kick
        ? ripple.kickAccent
        : ripple.twitchAccent;
    final avatarUrl = info?.avatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    final uptimeText = _formatUptime(info?.uptime);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          // Channel avatar with live ring
          AnimatedContainer(
            duration: ripple.motionNormal,
            curve: ripple.motionCurve,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isLive
                    ? const Color(0xFFFF3B30)
                    : accent.withValues(alpha: 0.45),
                width: isLive ? 2 : 1.5,
              ),
            ),
            child: CircleAvatar(
              radius: 17,
              backgroundColor: accent.withValues(alpha: 0.16),
              backgroundImage: hasAvatar ? NetworkImage(avatarUrl) : null,
              child: hasAvatar
                  ? null
                  : Text(
                      displayName[0].toUpperCase(),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 11),
          // Channel name + stream title + category
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedSwitcher(
                      duration: ripple.motionFast,
                      switchInCurve: ripple.motionCurve,
                      child: isLive
                          ? _LivePill(
                              key: ValueKey<String>('live:$uptimeText'),
                              label: l10n.liveBadge,
                              uptime: uptimeText,
                            )
                          : _OfflinePill(
                              key: const ValueKey<String>('offline'),
                              label: l10n.offlineBadge,
                            ),
                    ),
                    if (isLive && info != null) ...<Widget>[
                      const SizedBox(width: 8),
                      AnimatedSwitcher(
                        duration: ripple.motionFast,
                        child: _ViewerCountBadge(
                          key: ValueKey<int>(info.viewerCount),
                          count: info.viewerCount,
                        ),
                      ),
                    ],
                    if (info != null && info.categoryName.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer.withValues(
                              alpha: 0.65,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            info.categoryName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (info != null && info.title.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Tooltip(
                    message: info.title,
                    waitDuration: const Duration(milliseconds: 500),
                    child: AnimatedSwitcher(
                      duration: ripple.motionNormal,
                      layoutBuilder: (currentChild, previousChildren) {
                        return Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            ...previousChildren,
                            ?currentChild,
                          ],
                        );
                      },
                      child: Text(
                        info.title,
                        key: ValueKey<String>(info.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.onToggleChatterList != null) ...<Widget>[
            const SizedBox(width: 6),
            IconButton(
              onPressed: widget.onToggleChatterList,
              tooltip: EchoChatHotkeys.formatTooltip(
                l10n.chattersTooltip,
                widget.hotkeys.bindingFor(HotkeyAction.chatterList),
              ),
              style: EchoChatSizing.rowIconButtonStyle(
                size: EchoChatSizing.compactHeight,
                radius: EchoChatSizing.compactRadius,
                backgroundColor: widget.chatterListOpen
                    ? scheme.primaryContainer
                    : null,
                foregroundColor: widget.chatterListOpen
                    ? scheme.onPrimaryContainer
                    : null,
              ),
              icon: const Icon(FluentIcons.people_20_regular, size: 20),
            ),
          ],
          if (widget.onOpenModLog != null &&
              widget.platform == ChatPlatform.twitch) ...<Widget>[
            const SizedBox(width: 6),
            IconButton(
              onPressed: widget.onOpenModLog,
              tooltip: l10n.modLogTooltip,
              style: EchoChatSizing.rowIconButtonStyle(
                size: EchoChatSizing.compactHeight,
                radius: EchoChatSizing.compactRadius,
              ),
              icon: Badge(
                isLabelVisible: widget.modLogCount > 0,
                label: Text('${widget.modLogCount}'),
                child: const Icon(FluentIcons.shield_20_regular, size: 20),
              ),
            ),
          ],
          if (widget.onOpenStream != null) ...<Widget>[
            const SizedBox(width: 6),
            IconButton(
              onPressed: widget.onOpenStream,
              tooltip: l10n.openStreamTooltip,
              style: EchoChatSizing.rowIconButtonStyle(
                size: EchoChatSizing.compactHeight,
                radius: EchoChatSizing.compactRadius,
              ),
              icon: const Icon(FluentIcons.open_20_regular, size: 20),
            ),
          ],
        ],
      ),
    );
  }

  static String? _formatUptime(Duration? d) {
    if (d == null || d.isNegative) return null;
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    if (hours > 0) return '${hours}h ${mins.toString().padLeft(2, '0')}m';
    return '${mins}m';
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill({super.key, required this.label, this.uptime});

  final String label;
  final String? uptime;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFFF3B30).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFFFF3B30).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFFFF3B30),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            uptime != null ? '$label · $uptime' : label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFFFF453A),
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflinePill extends StatelessWidget {
  const _OfflinePill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ViewerCountBadge extends StatelessWidget {
  const _ViewerCountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          FluentIcons.person_20_regular,
          size: 16,
          color: const Color(0xFFFF453A).withValues(alpha: 0.9),
        ),
        const SizedBox(width: 3),
        Text(
          _formatCount(count),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  static String _formatCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 10000) return '${(n / 1000).toStringAsFixed(1)}k';
    if (n >= 1000) {
      final thousands = n ~/ 1000;
      final rem = (n % 1000).toString().padLeft(3, '0');
      return '$thousands,$rem';
    }
    return '$n';
  }
}
