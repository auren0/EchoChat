import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Read-only descriptor for a global or input-level keyboard shortcut.
@immutable
class HotkeyEntry {
  const HotkeyEntry({
    required this.keys,
    required this.label,
    required this.category,
  });

  final List<String> keys;
  final String label;
  final String category;
}

/// Centralized list of all EchoChat keyboard shortcuts for the Settings
/// Hotkeys page and documentation.
abstract final class EchoChatHotkeys {
  static List<HotkeyEntry> all(AppLocalizations l10n) => <HotkeyEntry>[
    HotkeyEntry(
      keys: const <String>['Ctrl', 'T'],
      label: l10n.hotkeyNewChannel,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'W'],
      label: l10n.hotkeyCloseTab,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'Tab'],
      label: l10n.hotkeyNextTab,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'Shift', 'Tab'],
      label: l10n.hotkeyPrevTab,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', '1..9'],
      label: l10n.hotkeyJumpTab,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'K'],
      label: l10n.hotkeyQuickSwitcher,
      category: l10n.hotkeyCatNavigation,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'F'],
      label: l10n.hotkeySearchChat,
      category: l10n.hotkeyCatChat,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'E'],
      label: l10n.hotkeyEmotePicker,
      category: l10n.hotkeyCatChat,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', 'L'],
      label: l10n.hotkeyChatterList,
      category: l10n.hotkeyCatChat,
    ),
    HotkeyEntry(
      keys: const <String>['↑', '↓'],
      label: l10n.hotkeyRecallHistory,
      category: l10n.hotkeyCatChat,
    ),
    HotkeyEntry(
      keys: const <String>['Ctrl', ','],
      label: l10n.hotkeyOpenSettings,
      category: l10n.hotkeyCatNavigation,
    ),
    HotkeyEntry(
      keys: const <String>['Esc'],
      label: l10n.hotkeyClosePopups,
      category: l10n.hotkeyCatNavigation,
    ),
  ];
}
