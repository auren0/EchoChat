import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import 'echochat_text_field.dart';

/// Collapsible in-chat search bar triggered with Ctrl+F.
class ChatSearchBar extends StatelessWidget {
  const ChatSearchBar({
    super.key,
    required this.visible,
    required this.controller,
    required this.focusNode,
    required this.matchCount,
    required this.currentMatchIndex,
    required this.onQueryChanged,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
    this.hotkeys = const HotkeyBindings(),
  });

  final bool visible;
  final TextEditingController controller;
  final FocusNode focusNode;
  final int matchCount;
  final int currentMatchIndex;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onClose;
  final HotkeyBindings hotkeys;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = EchoChatMotion.of(context);
    final l10n = context.l10n;
    final hasQuery = controller.text.trim().isNotEmpty;

    return EchoChatAnimatedReveal(
      visible: visible,
      useFastDuration: true,
      slideOffset: const Offset(0, -0.15),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              onClose();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter) {
              if (HardwareKeyboard.instance.isShiftPressed) {
                onPrevious();
              } else {
                onNext();
              }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            children: <Widget>[
              Expanded(
                child: EchoChatTextField(
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: true,
                  hintText: l10n.searchChatHint,
                  prefixIcon: const Icon(
                    FluentIcons.search_20_regular,
                    size: 20,
                  ),
                  suffixIcon: EchoChatAnimatedSwitcher(
                    useFastDuration: true,
                    scaleBegin: 0.7,
                    child: hasQuery
                        ? IconButton(
                            key: const ValueKey<bool>(true),
                            onPressed: () {
                              controller.clear();
                              onQueryChanged('');
                            },
                            icon: const Icon(
                              FluentIcons.dismiss_16_regular,
                              size: 16,
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey<bool>(false)),
                  ),
                  onChanged: onQueryChanged,
                ),
              ),
              const SizedBox(width: 8),
              EchoChatAnimatedSwitcher(
                useFastDuration: true,
                scaleBegin: 0.85,
                child: hasQuery
                    ? AnimatedContainer(
                        key: const ValueKey<bool>(true),
                        duration: motion.fast,
                        curve: motion.curve,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: matchCount > 0
                              ? scheme.secondaryContainer.withValues(alpha: 0.7)
                              : scheme.errorContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: EchoChatAnimatedText(
                          matchCount > 0
                              ? '${currentMatchIndex + 1} / $matchCount'
                              : l10n.searchNoMatches,
                          slide: false,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: matchCount > 0
                                ? scheme.onSecondaryContainer
                                : scheme.onErrorContainer,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey<bool>(false)),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: matchCount > 0 ? onPrevious : null,
                tooltip: l10n.searchPrevTooltip,
                style: EchoChatSizing.rowIconButtonStyle(
                  size: EchoChatSizing.compactHeight,
                  radius: EchoChatSizing.compactRadius,
                ),
                icon: const Icon(FluentIcons.chevron_up_20_regular, size: 20),
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: matchCount > 0 ? onNext : null,
                tooltip: l10n.searchNextTooltip,
                style: EchoChatSizing.rowIconButtonStyle(
                  size: EchoChatSizing.compactHeight,
                  radius: EchoChatSizing.compactRadius,
                ),
                icon: const Icon(FluentIcons.chevron_down_20_regular, size: 20),
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: onClose,
                tooltip: EchoChatHotkeys.formatTooltip(
                  l10n.closeSearchTooltip,
                  hotkeys.bindingFor(HotkeyAction.closePopups),
                ),
                style: EchoChatSizing.rowIconButtonStyle(
                  size: EchoChatSizing.compactHeight,
                  radius: EchoChatSizing.compactRadius,
                ),
                icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
