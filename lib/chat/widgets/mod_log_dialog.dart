import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/moderation.dart';
import '../services/twitch_auth_service.dart';
import '../state/echochat_providers.dart';

/// Session moderation action log with one-click Undo / Untimeout and missing
/// OAuth scope notice.
class ModLogDialog extends ConsumerWidget {
  const ModLogDialog({super.key, this.onOpenAccountSettings});

  final VoidCallback? onOpenAccountSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final session = ref.watch(chatSessionProvider);
    final account = ref.watch(authControllerProvider).account;
    final missingScopes = account == null
        ? const <String>[]
        : account.missingScopes(TwitchAuthService.moderationScopes);
    final log = session.modLog;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: <Widget>[
                  Icon(
                    FluentIcons.shield_20_filled,
                    size: 22,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.modLogTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  EchoChatAnimatedSwitcher(
                    useFastDuration: true,
                    scaleBegin: 0.85,
                    child: log.isNotEmpty
                        ? TextButton(
                            key: const ValueKey<bool>(true),
                            onPressed: () => ref
                                .read(chatSessionProvider.notifier)
                                .clearModLog(),
                            child: Text(l10n.clearAll),
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
                  ),
                ],
              ),
            ),
            EchoChatAnimatedReveal(
              visible:
                  account != null &&
                  account.scopes.isNotEmpty &&
                  missingScopes.isNotEmpty,
              useFastDuration: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _MissingScopesBanner(
                  missingScopes: missingScopes,
                  onRelogin: () {
                    Navigator.of(context).pop();
                    onOpenAccountSettings?.call();
                  },
                ),
              ),
            ),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            Expanded(
              child: EchoChatAnimatedSwitcher(
                slideOffset: const Offset(0, 0.03),
                layoutBuilder: EchoChatMotion.expandStackLayoutBuilder,
                child: log.isEmpty
                    ? Center(
                        key: const ValueKey<String>('modlog-empty'),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              FluentIcons.shield_20_regular,
                              size: 28,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.55,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.modLogEmpty,
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      )
                    : SmoothScrollControllerBuilder(
                        key: const ValueKey<String>('modlog-list'),
                        builder: (context, scrollCtrl) => ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.all(12),
                          itemCount: log.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (context, index) {
                            final entry = log[index];
                            return EchoChatAnimatedEntrance(
                              key: ValueKey<String>(entry.id),
                              child: _ModLogTile(
                                entry: entry,
                                onUndo: entry.canUndo
                                    ? () => ref
                                          .read(chatSessionProvider.notifier)
                                          .undoModLogEntry(entry)
                                    : null,
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModLogTile extends StatelessWidget {
  const _ModLogTile({required this.entry, this.onUndo});

  final ModLogEntry entry;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final hh = entry.timestamp.hour.toString().padLeft(2, '0');
    final mm = entry.timestamp.minute.toString().padLeft(2, '0');
    final ss = entry.timestamp.second.toString().padLeft(2, '0');

    final icon = !entry.ok
        ? FluentIcons.error_circle_20_regular
        : switch (entry.action) {
            'delete' => FluentIcons.delete_20_regular,
            'timeout' => FluentIcons.timer_20_regular,
            'ban' => FluentIcons.gavel_20_regular,
            'unban' => FluentIcons.arrow_undo_20_regular,
            'automod_allow' => FluentIcons.checkmark_circle_20_regular,
            'automod_deny' => FluentIcons.prohibited_20_regular,
            _ => FluentIcons.shield_20_regular,
          };

    final iconColor = !entry.ok
        ? scheme.error
        : entry.action == 'ban'
        ? scheme.error
        : scheme.primary;

    return ListTile(
      shape: EchoChatSizing.tileShape(),
      contentPadding: EchoChatSizing.tilePadding,
      tileColor: !entry.ok
          ? scheme.errorContainer.withValues(alpha: 0.28)
          : scheme.surfaceContainerHigh.withValues(alpha: 0.45),
      leading: EchoChatLeadingIcon(
        icon: icon,
        color: iconColor,
        backgroundColor: iconColor.withValues(alpha: 0.14),
      ),
      title: Row(
        children: <Widget>[
          if (!entry.ok) ...<Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: scheme.error.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                l10n.modLogFailedBadge,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              '${entry.action.toUpperCase()} ${entry.targetUser.isNotEmpty ? "@${entry.targetUser}" : ""} · #${entry.channel}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: !entry.ok ? scheme.error : null,
                decoration: entry.undone ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        '$hh:$mm:$ss — ${entry.detail}${entry.reason.isNotEmpty ? " (${entry.reason})" : ""}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: entry.ok ? scheme.onSurfaceVariant : scheme.error,
        ),
      ),
      trailing: onUndo != null
          ? FilledButton.tonalIcon(
              onPressed: onUndo,
              style: EchoChatSizing.rowButtonStyle(
                height: EchoChatSizing.compactHeight,
                radius: EchoChatSizing.compactRadius,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(FluentIcons.arrow_undo_20_regular, size: 20),
              label: Text(l10n.undoAction),
            )
          : entry.undone
          ? Text(
              l10n.undoneBadge,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            )
          : null,
    );
  }
}

class _MissingScopesBanner extends StatelessWidget {
  const _MissingScopesBanner({
    required this.missingScopes,
    this.onRelogin,
  });

  final List<String> missingScopes;
  final VoidCallback? onRelogin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(FluentIcons.warning_20_regular, size: 20, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.reloginRequiredScopes(missingScopes.join(', ')),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          if (onRelogin != null) ...<Widget>[
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: onRelogin,
              style: EchoChatSizing.rowButtonStyle(
                height: EchoChatSizing.compactHeight,
                radius: EchoChatSizing.compactRadius,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(l10n.reloginAction),
            ),
          ],
        ],
      ),
    );
  }
}
