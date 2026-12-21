import 'package:material_ui/material_ui.dart';

import '../../theme/ripple_theme.dart';
import '../irc/twitch_irc_client.dart';
import '../models/chat_message.dart';
import '../state/ripple_providers.dart';

class ChannelTabBar extends StatelessWidget {
  const ChannelTabBar({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.twitchStatus,
    required this.loggedInUser,
    required this.onSelectTab,
    required this.onCloseTab,
    required this.onAddChannel,
    required this.onToggleTheme,
    required this.onOpenSettings,
    required this.onOpenBenchmark,
  });

  final List<ChannelTabSession> tabs;
  final int activeIndex;
  final ConnectionStatus twitchStatus;
  final String? loggedInUser;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;
  final VoidCallback onAddChannel;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenBenchmark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.rippleTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: ripple.tabBarSurface,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          // Brand mark
          Padding(
            padding: const EdgeInsets.only(right: 8, left: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[scheme.primary, scheme.tertiary],
                    ),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Icon(
                    Icons.waves_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  'Ripple',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          // Channel tabs
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, index) {
                if (index == tabs.length) {
                  return Center(
                    child: IconButton(
                      onPressed: onAddChannel,
                      tooltip: 'Join channel (Ctrl+T)',
                      icon: const Icon(Icons.add_rounded, size: 18),
                      style: RippleSizing.rowIconButtonStyle(
                        size: RippleSizing.compactHeight,
                        radius: RippleSizing.compactRadius,
                      ),
                    ),
                  );
                }
                final tab = tabs[index];
                final active = index == activeIndex;
                final accent = tab.platform == ChatPlatform.kick
                    ? ripple.kickAccent
                    : ripple.twitchAccent;

                return Center(
                  child: AnimatedContainer(
                    duration: ripple.motionFast,
                    curve: ripple.motionCurve,
                    height: RippleSizing.compactHeight,
                    decoration: BoxDecoration(
                      color: active
                          ? scheme.secondaryContainer.withValues(alpha: 0.9)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(
                        RippleSizing.compactRadius,
                      ),
                      border: Border.all(
                        color: active
                            ? scheme.primary.withValues(alpha: 0.35)
                            : Colors.transparent,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        RippleSizing.compactRadius,
                      ),
                      onTap: () => onSelectTab(index),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10, right: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              tab.channel,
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
                            if (!active && tab.unreadMentions > 0) ...<Widget>[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.error,
                                  borderRadius: BorderRadius.circular(8),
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
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => onCloseTab(index),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Status & actions
          _ConnectionChip(status: twitchStatus, user: loggedInUser),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onOpenBenchmark,
            tooltip: 'Phase 0 Benchmark (5500 msgs @ 100 msg/s)',
            icon: const Icon(Icons.speed_rounded, size: 18),
          ),
          IconButton(
            onPressed: onToggleTheme,
            tooltip: isDark ? 'Switch to light theme' : 'Switch to dark theme',
            icon: Icon(
              isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              size: 18,
            ),
          ),
          IconButton(
            onPressed: onOpenSettings,
            tooltip: 'Settings & Account',
            icon: const Icon(Icons.tune_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.status, required this.user});

  final ConnectionStatus status;
  final String? user;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color dot, String label) = switch (status) {
      ConnectionStatus.connected => (
        const Color(0xFF38D39F),
        user ?? 'Anonymous',
      ),
      ConnectionStatus.connecting => (Colors.amber, 'Connecting'),
      ConnectionStatus.reconnecting => (Colors.orange, 'Reconnecting'),
      ConnectionStatus.disconnected => (scheme.outline, 'Offline'),
    };
    return Container(
      height: RippleSizing.compactHeight,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(RippleSizing.compactRadius),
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
