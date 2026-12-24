import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/smooth_scroll.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/moderation.dart';

/// Animated collapsible banner showing Twitch AutoMod held messages with
/// one-click Approve / Deny controls.
class AutoModQueueBanner extends StatefulWidget {
  const AutoModQueueBanner({
    super.key,
    required this.heldMessages,
    required this.onApprove,
    required this.onDeny,
  });

  final List<AutoModHeldMessage> heldMessages;
  final ValueChanged<AutoModHeldMessage> onApprove;
  final ValueChanged<AutoModHeldMessage> onDeny;

  @override
  State<AutoModQueueBanner> createState() => _AutoModQueueBannerState();
}

class _AutoModQueueBannerState extends State<AutoModQueueBanner> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;
    final items = widget.heldMessages;

    return AnimatedSize(
      duration: ext.motionNormal,
      curve: ext.motionCurve,
      alignment: Alignment.topCenter,
      child: items.isEmpty
          ? const SizedBox.shrink()
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer.withValues(alpha: 0.34),
                border: Border(
                  bottom: BorderSide(
                    color: scheme.tertiary.withValues(alpha: 0.35),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        FluentIcons.shield_20_regular,
                        size: 20,
                        color: scheme.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.autoModQueueHeader(items.length),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => _expanded = !_expanded),
                        style: EchoChatSizing.rowIconButtonStyle(
                          size: 28,
                          radius: 8,
                        ),
                        icon: AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: ext.motionFast,
                          curve: ext.motionCurve,
                          child: const Icon(
                            FluentIcons.chevron_down_20_regular,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_expanded) ...<Widget>[
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 160),
                      child: SmoothScrollControllerBuilder(
                        builder: (context, scrollCtrl) => ListView.separated(
                          controller: scrollCtrl,
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final held = items[index];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh.withValues(
                                alpha: 0.78,
                              ),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Text(
                                            held.displayName,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.tertiaryContainer
                                                  .withValues(alpha: 0.8),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              held.category != null
                                                  ? '${held.reason}: ${held.category}'
                                                  : held.reason,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color:
                                                    scheme.onTertiaryContainer,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        held.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonalIcon(
                                  onPressed: () => widget.onApprove(held),
                                  style: EchoChatSizing.rowButtonStyle(
                                    height: EchoChatSizing.compactHeight,
                                    radius: EchoChatSizing.compactRadius,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  icon: const Icon(
                                    FluentIcons.checkmark_20_regular,
                                    size: 20,
                                  ),
                                  label: Text(l10n.autoModApprove),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.tonalIcon(
                                  onPressed: () => widget.onDeny(held),
                                  style: EchoChatSizing.rowButtonStyle(
                                    height: EchoChatSizing.compactHeight,
                                    radius: EchoChatSizing.compactRadius,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    backgroundColor: scheme.errorContainer,
                                    foregroundColor: scheme.onErrorContainer,
                                  ),
                                  icon: const Icon(
                                    FluentIcons.dismiss_20_regular,
                                    size: 20,
                                  ),
                                  label: Text(l10n.autoModDeny),
                                ),
                              ],
                            ),
                          );
                        },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
