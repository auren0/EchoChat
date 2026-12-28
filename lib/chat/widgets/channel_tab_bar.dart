import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../irc/twitch_irc_client.dart';
import '../models/chat_message.dart';
import '../state/echochat_providers.dart';

class ChannelTabBar extends StatelessWidget {
  const ChannelTabBar({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.twitchStatus,
    required this.loggedInUser,
    this.authReconnecting = false,
    required this.onSelectTab,
    required this.onCloseTab,
    required this.onAddChannel,
    required this.onOpenSettings,
    this.onOpenBenchmark,
    this.onReorderTabs,
    this.onOpenQuickSwitcher,
    this.hotkeys = const HotkeyBindings(),
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;
  final ConnectionStatus twitchStatus;
  final String? loggedInUser;
  final bool authReconnecting;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;
  final VoidCallback onAddChannel;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenBenchmark;
  final void Function(int oldIndex, int newIndex)? onReorderTabs;
  final VoidCallback? onOpenQuickSwitcher;
  final HotkeyBindings hotkeys;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final l10n = context.l10n;

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ripple.tabBarSurface,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.32),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          // Brand title (text only)
          Padding(
            padding: const EdgeInsets.only(right: 10, left: 6),
            child: Text(
              'EchoChat',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: scheme.onSurface,
              ),
            ),
          ),
          // Draggable channel tabs + Add Channel button
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    onReorderItem: (oldIndex, newIndex) =>
                        onReorderTabs?.call(oldIndex, newIndex),
                    proxyDecorator: (child, index, animation) {
                      return Material(
                        color: Colors.transparent,
                        elevation: 4,
                        borderRadius: BorderRadius.circular(
                          EchoChatSizing.compactRadius,
                        ),
                        child: child,
                      );
                    },
                    itemCount: tabs.length,
                    itemBuilder: (context, index) {
                      final tab = tabs[index];
                      final active = index == activeIndex;
                      final accent = tab.platform == ChatPlatform.kick
                          ? ripple.kickAccent
                          : ripple.twitchAccent;

                      return ReorderableDragStartListener(
                        key: ValueKey<String>('tab-${tab.id}'),
                        index: index,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Center(
                            child: Listener(
                              onPointerDown: (event) {
                                if (event.buttons == kMiddleMouseButton) {
                                  onCloseTab(index);
                                }
                              },
                              child: AnimatedContainer(
                                duration: ripple.motionFast,
                                curve: ripple.motionCurve,
                                height: EchoChatSizing.compactHeight,
                                decoration: BoxDecoration(
                                  color: active
                                      ? scheme.secondaryContainer.withValues(
                                          alpha: 0.9,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(
                                    EchoChatSizing.compactRadius,
                                  ),
                                  border: Border.all(
                                    color: active
                                        ? scheme.primary.withValues(alpha: 0.35)
                                        : Colors.transparent,
                                  ),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    EchoChatSizing.compactRadius,
                                  ),
                                  onTap: () => onSelectTab(index),
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: 7,
                                      right: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        _TabChannelAvatar(
                                          avatarUrl: tab.streamInfo?.avatarUrl,
                                          fallbackLetter: tab.channel[0]
                                              .toUpperCase(),
                                          accent: accent,
                                          isLive:
                                              tab.streamInfo?.isLive ?? false,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          tab.streamInfo?.displayName
                                                      .isNotEmpty ==
                                                  true
                                              ? tab.streamInfo!.displayName
                                              : tab.channel,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: active
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: active
                                                ? scheme.onSecondaryContainer
                                                : scheme.onSurfaceVariant,
                                          ),
                                        ),
                                        if (!active &&
                                            tab.unreadMentions > 0) ...<Widget>[
                                          const SizedBox(width: 5),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.error,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              '${tab.unreadMentions}',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: scheme.onError,
                                              ),
                                            ),
                                          ),
                                        ] else if (!active &&
                                            tab.unreadMessages > 0) ...<Widget>[
                                          const SizedBox(width: 5),
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color: scheme.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(width: 4),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          onTap: () => onCloseTab(index),
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Icon(
                                              FluentIcons.dismiss_20_regular,
                                              size: 14,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Center(
                  child: IconButton(
                    onPressed: onAddChannel,
                    tooltip: EchoChatHotkeys.formatTooltip(
                      l10n.joinChannelTooltip,
                      hotkeys.bindingFor(HotkeyAction.newChannel),
                    ),
                    icon: const Icon(FluentIcons.add_20_regular, size: 20),
                    style: EchoChatSizing.rowIconButtonStyle(
                      size: EchoChatSizing.compactHeight,
                      radius: EchoChatSizing.compactRadius,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Status & actions
          if (onOpenQuickSwitcher != null && tabs.isNotEmpty) ...<Widget>[
            IconButton(
              onPressed: onOpenQuickSwitcher,
              tooltip: EchoChatHotkeys.formatTooltip(
                l10n.quickSwitcherTooltip,
                hotkeys.bindingFor(HotkeyAction.quickSwitcher),
              ),
              icon: const Icon(FluentIcons.search_20_regular, size: 20),
            ),
            const SizedBox(width: 4),
          ],
          _ConnectionChip(
            status: twitchStatus,
            user: loggedInUser,
            authReconnecting: authReconnecting,
          ),
          const SizedBox(width: 4),
          if (!kReleaseMode && onOpenBenchmark != null) ...<Widget>[
            IconButton(
              onPressed: onOpenBenchmark,
              tooltip: l10n.benchmarkTooltip,
              icon: const Icon(FluentIcons.top_speed_20_regular, size: 20),
            ),
            const SizedBox(width: 2),
          ],
          IconButton(
            onPressed: onOpenSettings,
            tooltip: EchoChatHotkeys.formatTooltip(
              l10n.settingsTooltip,
              hotkeys.bindingFor(HotkeyAction.openSettings),
            ),
            icon: const Icon(FluentIcons.options_20_regular, size: 20),
          ),
        ],
      ),
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({
    required this.status,
    required this.user,
    this.authReconnecting = false,
  });

  final ConnectionStatus status;
  final String? user;
  final bool authReconnecting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final (Color dot, String label) = authReconnecting
        ? (
            Colors.orange,
            user != null
                ? '$user · ${l10n.statusReconnecting}'
                : l10n.statusReconnecting,
          )
        : switch (status) {
            ConnectionStatus.connected => (
              const Color(0xFF38D39F),
              user ?? l10n.statusAnonymous,
            ),
            ConnectionStatus.connecting => (
              Colors.amber,
              l10n.statusConnecting,
            ),
            ConnectionStatus.reconnecting => (
              Colors.orange,
              l10n.statusReconnecting,
            ),
            ConnectionStatus.disconnected => (
              scheme.outline,
              l10n.statusOffline,
            ),
          };
    return Container(
      height: EchoChatSizing.compactHeight,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(EchoChatSizing.compactRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChannelAvatar extends StatelessWidget {
  const _TabChannelAvatar({
    required this.avatarUrl,
    required this.fallbackLetter,
    required this.accent,
    required this.isLive,
  });

  final String? avatarUrl;
  final String fallbackLetter;
  final Color accent;
  final bool isLive;

  static const Color _liveRed = Color(0xFFFF3B30);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final hasAvatar = avatarUrl != null && avatarUrl!.isNotEmpty;

    final fallback = Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        fallbackLetter,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );

    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          // Animated live red ring around the round avatar (Chatterino+ style)
          AnimatedContainer(
            duration: ext.motionNormal,
            curve: ext.motionCurve,
            width: 23,
            height: 23,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isLive ? _liveRed : Colors.transparent,
                width: isLive ? 1.6 : 0.0,
              ),
              boxShadow: isLive
                  ? <BoxShadow>[
                      BoxShadow(
                        color: _liveRed.withValues(alpha: 0.32),
                        blurRadius: 5,
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: ClipOval(
              child: hasAvatar
                  ? Image.network(
                      avatarUrl!,
                      width: 18,
                      height: 18,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                      frameBuilder: (context, child, frame, wasSync) {
                        if (wasSync) return child;
                        return AnimatedOpacity(
                          opacity: frame == null ? 0.0 : 1.0,
                          duration: ext.motionFast,
                          curve: ext.motionCurve,
                          child: frame == null ? fallback : child,
                        );
                      },
                    )
                  : fallback,
            ),
          ),
          // Smoothly animated live red status dot
          Positioned(
            right: -1,
            bottom: -1,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: isLive ? 1.0 : 0.0,
                duration: ext.motionFast,
                curve: ext.motionCurve,
                child: AnimatedScale(
                  scale: isLive ? 1.0 : 0.4,
                  duration: ext.motionFast,
                  curve: ext.motionCurve,
                  child: Container(
                    key: const ValueKey<String>('tab-live-dot'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _liveRed,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: scheme.surface,
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
