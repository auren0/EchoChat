import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// All rebindable keyboard shortcut actions in EchoChat.
enum HotkeyAction {
  newChannel,
  closeTab,
  nextTab,
  prevTab,
  quickSwitcher,
  searchChat,
  emotePicker,
  chatterList,
  openSettings,
  closePopups;

  String label(AppLocalizations l10n) => switch (this) {
    HotkeyAction.newChannel => l10n.hotkeyNewChannel,
    HotkeyAction.closeTab => l10n.hotkeyCloseTab,
    HotkeyAction.nextTab => l10n.hotkeyNextTab,
    HotkeyAction.prevTab => l10n.hotkeyPrevTab,
    HotkeyAction.quickSwitcher => l10n.hotkeyQuickSwitcher,
    HotkeyAction.searchChat => l10n.hotkeySearchChat,
    HotkeyAction.emotePicker => l10n.hotkeyEmotePicker,
    HotkeyAction.chatterList => l10n.hotkeyChatterList,
    HotkeyAction.openSettings => l10n.hotkeyOpenSettings,
    HotkeyAction.closePopups => l10n.hotkeyClosePopups,
  };

  String category(AppLocalizations l10n) => switch (this) {
    HotkeyAction.newChannel ||
    HotkeyAction.closeTab ||
    HotkeyAction.nextTab ||
    HotkeyAction.prevTab => l10n.hotkeyCatTabs,
    HotkeyAction.quickSwitcher ||
    HotkeyAction.openSettings ||
    HotkeyAction.closePopups => l10n.hotkeyCatNavigation,
    HotkeyAction.searchChat ||
    HotkeyAction.emotePicker ||
    HotkeyAction.chatterList => l10n.hotkeyCatChat,
  };
}

/// Validation result when recording a custom [HotkeyBinding].
enum HotkeyValidationStatus { valid, requiresModifier, reservedTextShortcut }

/// Serializable keyboard shortcut binding (key + modifier flags).
@immutable
class HotkeyBinding {
  const HotkeyBinding({
    required this.keyId,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  HotkeyBinding.fromKey(
    LogicalKeyboardKey key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  }) : keyId = key.keyId;

  final int keyId;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  LogicalKeyboardKey get logicalKey =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey(keyId);

  bool get hasPrimaryModifier => control || alt || meta;

  /// Converts to a Flutter [SingleActivator] suitable for [CallbackShortcuts].
  SingleActivator toActivator() => SingleActivator(
    logicalKey,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
  );

  /// Individual keycap labels, e.g. `['Ctrl', 'Shift', 'Tab']`.
  List<String> get keyCapLabels {
    final out = <String>[];
    if (control) out.add('Ctrl');
    if (alt) out.add('Alt');
    if (shift) out.add('Shift');
    if (meta) out.add('Meta');
    out.add(_formatKeyLabel(logicalKey));
    return out;
  }

  /// Compact display string, e.g. `'Ctrl+Shift+Tab'`.
  String get formatted => keyCapLabels.join('+');

  /// Validates that this binding is safe on Windows/Linux and will not break
  /// normal typing or clipboard/selection shortcuts inside text fields.
  HotkeyValidationStatus validate() {
    final key = logicalKey;
    final isEscape = key == LogicalKeyboardKey.escape;
    final isFunctionKey = _isFunctionKey(key);

    // Protect core text-editing / clipboard shortcuts (Ctrl+C/V/X/A/Z).
    if (control && !alt && !shift && !meta) {
      if (key == LogicalKeyboardKey.keyC ||
          key == LogicalKeyboardKey.keyV ||
          key == LogicalKeyboardKey.keyX ||
          key == LogicalKeyboardKey.keyA ||
          key == LogicalKeyboardKey.keyZ) {
        return HotkeyValidationStatus.reservedTextShortcut;
      }
    }

    if (isEscape || isFunctionKey || hasPrimaryModifier) {
      return HotkeyValidationStatus.valid;
    }
    return HotkeyValidationStatus.requiresModifier;
  }

  /// Creates a [HotkeyBinding] from a live [KeyDownEvent], or returns `null`
  /// if the pressed key is a standalone modifier (Ctrl, Shift, Alt, Meta, etc.).
  static HotkeyBinding? fromKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return null;
    final key = _normalizeKey(event.logicalKey);
    if (_isModifierOnlyKey(key)) return null;
    final hw = HardwareKeyboard.instance;
    return HotkeyBinding(
      keyId: key.keyId,
      control: hw.isControlPressed,
      shift: hw.isShiftPressed,
      alt: hw.isAltPressed,
      meta: hw.isMetaPressed,
    );
  }

  static bool _isModifierOnlyKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.meta ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.capsLock ||
        key == LogicalKeyboardKey.numLock ||
        key == LogicalKeyboardKey.scrollLock;
  }

  static bool _isFunctionKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.f1 ||
        key == LogicalKeyboardKey.f2 ||
        key == LogicalKeyboardKey.f3 ||
        key == LogicalKeyboardKey.f4 ||
        key == LogicalKeyboardKey.f5 ||
        key == LogicalKeyboardKey.f6 ||
        key == LogicalKeyboardKey.f7 ||
        key == LogicalKeyboardKey.f8 ||
        key == LogicalKeyboardKey.f9 ||
        key == LogicalKeyboardKey.f10 ||
        key == LogicalKeyboardKey.f11 ||
        key == LogicalKeyboardKey.f12;
  }

  static LogicalKeyboardKey _normalizeKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.numpadEnter) {
      return LogicalKeyboardKey.enter;
    }
    return key;
  }

  static String _formatKeyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.delete) return 'Del';
    if (key == LogicalKeyboardKey.arrowUp) return '↑';
    if (key == LogicalKeyboardKey.arrowDown) return '↓';
    if (key == LogicalKeyboardKey.arrowLeft) return '←';
    if (key == LogicalKeyboardKey.arrowRight) return '→';
    if (key == LogicalKeyboardKey.comma) return ',';
    if (key == LogicalKeyboardKey.period) return '.';
    if (key == LogicalKeyboardKey.slash) return '/';
    if (key == LogicalKeyboardKey.backslash) return '\\';
    if (key == LogicalKeyboardKey.semicolon) return ';';
    if (key == LogicalKeyboardKey.quoteSingle) return "'";
    if (key == LogicalKeyboardKey.bracketLeft) return '[';
    if (key == LogicalKeyboardKey.bracketRight) return ']';
    if (key == LogicalKeyboardKey.minus) return '-';
    if (key == LogicalKeyboardKey.equal) return '=';
    if (key == LogicalKeyboardKey.backquote) return '`';
    if (key == LogicalKeyboardKey.pageUp) return 'PgUp';
    if (key == LogicalKeyboardKey.pageDown) return 'PgDn';
    if (key == LogicalKeyboardKey.home) return 'Home';
    if (key == LogicalKeyboardKey.end) return 'End';
    if (key == LogicalKeyboardKey.insert) return 'Ins';

    final label = key.keyLabel;
    if (label.isNotEmpty) {
      return label.length == 1 ? label.toUpperCase() : label;
    }
    final debugName = key.debugName ?? 'Key';
    if (debugName.startsWith('Key ')) return debugName.substring(4);
    if (debugName.startsWith('Digit ')) return debugName.substring(6);
    return debugName;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'keyId': keyId,
    'control': control,
    'shift': shift,
    'alt': alt,
    'meta': meta,
  };

  static HotkeyBinding? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final keyId = (raw['keyId'] as num?)?.toInt();
    if (keyId == null) return null;
    return HotkeyBinding(
      keyId: keyId,
      control: (raw['control'] as bool?) ?? false,
      shift: (raw['shift'] as bool?) ?? false,
      alt: (raw['alt'] as bool?) ?? false,
      meta: (raw['meta'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HotkeyBinding &&
      keyId == other.keyId &&
      control == other.control &&
      shift == other.shift &&
      alt == other.alt &&
      meta == other.meta;

  @override
  int get hashCode => Object.hash(keyId, control, shift, alt, meta);

  @override
  String toString() => 'HotkeyBinding($formatted)';
}

/// Persisted collection of user hotkey overrides, layered on top of defaults.
@immutable
class HotkeyBindings {
  const HotkeyBindings({
    this.overrides = const <HotkeyAction, HotkeyBinding>{},
  });

  final Map<HotkeyAction, HotkeyBinding> overrides;

  HotkeyBinding bindingFor(HotkeyAction action) =>
      overrides[action] ?? EchoChatHotkeys.defaultBinding(action);

  bool isCustom(HotkeyAction action) => overrides.containsKey(action);

  bool get hasAnyCustom => overrides.isNotEmpty;

  /// Returns another [HotkeyAction] already bound to [candidate], or `null`.
  HotkeyAction? findConflict(HotkeyAction target, HotkeyBinding candidate) {
    for (final action in HotkeyAction.values) {
      if (action == target) continue;
      if (bindingFor(action) == candidate) {
        return action;
      }
    }
    return null;
  }

  HotkeyBindings withBinding(HotkeyAction action, HotkeyBinding binding) {
    final next = Map<HotkeyAction, HotkeyBinding>.of(overrides);
    if (binding == EchoChatHotkeys.defaultBinding(action)) {
      next.remove(action);
    } else {
      next[action] = binding;
    }
    return HotkeyBindings(
      overrides: Map<HotkeyAction, HotkeyBinding>.unmodifiable(next),
    );
  }

  HotkeyBindings resetAction(HotkeyAction action) {
    if (!overrides.containsKey(action)) return this;
    final next = Map<HotkeyAction, HotkeyBinding>.of(overrides)..remove(action);
    return HotkeyBindings(
      overrides: Map<HotkeyAction, HotkeyBinding>.unmodifiable(next),
    );
  }

  HotkeyBindings resetAll() => const HotkeyBindings();

  Map<String, Object?> toJson() => <String, Object?>{
    for (final entry in overrides.entries)
      entry.key.name: entry.value.toJson(),
  };

  static HotkeyBindings fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return const HotkeyBindings();
    final map = <HotkeyAction, HotkeyBinding>{};
    for (final entry in raw.entries) {
      final action = HotkeyAction.values
          .where((a) => a.name == entry.key)
          .firstOrNull;
      if (action == null) continue;
      final binding = HotkeyBinding.fromJson(entry.value);
      if (binding != null &&
          binding != EchoChatHotkeys.defaultBinding(action)) {
        map[action] = binding;
      }
    }
    return HotkeyBindings(
      overrides: Map<HotkeyAction, HotkeyBinding>.unmodifiable(map),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HotkeyBindings) return false;
    if (overrides.length != other.overrides.length) return false;
    for (final entry in overrides.entries) {
      if (other.overrides[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    overrides.entries.map((e) => Object.hash(e.key, e.value)),
  );
}

/// Read-only descriptor for a fixed (non-rebindable) keyboard shortcut.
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

/// Centralized registry of EchoChat default shortcuts, formatting helpers,
/// and fixed built-in shortcuts.
abstract final class EchoChatHotkeys {
  static final Map<HotkeyAction, HotkeyBinding> defaults =
      Map<HotkeyAction, HotkeyBinding>.unmodifiable(
        <HotkeyAction, HotkeyBinding>{
          HotkeyAction.newChannel: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyT,
            control: true,
          ),
          HotkeyAction.closeTab: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyW,
            control: true,
          ),
          HotkeyAction.nextTab: HotkeyBinding.fromKey(
            LogicalKeyboardKey.tab,
            control: true,
          ),
          HotkeyAction.prevTab: HotkeyBinding.fromKey(
            LogicalKeyboardKey.tab,
            control: true,
            shift: true,
          ),
          HotkeyAction.quickSwitcher: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyK,
            control: true,
          ),
          HotkeyAction.searchChat: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyF,
            control: true,
          ),
          HotkeyAction.emotePicker: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyE,
            control: true,
          ),
          HotkeyAction.chatterList: HotkeyBinding.fromKey(
            LogicalKeyboardKey.keyL,
            control: true,
          ),
          HotkeyAction.openSettings: HotkeyBinding.fromKey(
            LogicalKeyboardKey.comma,
            control: true,
          ),
          HotkeyAction.closePopups: HotkeyBinding.fromKey(
            LogicalKeyboardKey.escape,
          ),
        },
      );

  static HotkeyBinding defaultBinding(HotkeyAction action) => defaults[action]!;

  /// Updates or appends a `(Shortcut)` suffix on a localized tooltip/label so
  /// tooltips always display the live customized binding.
  static String formatTooltip(String localizedText, HotkeyBinding binding) {
    final trimmed = localizedText.trimRight();
    final openIdx = trimmed.lastIndexOf('(');
    if (openIdx > 0 && trimmed.endsWith(')')) {
      final base = trimmed.substring(0, openIdx).trimRight();
      return '$base (${binding.formatted})';
    }
    return '$trimmed (${binding.formatted})';
  }

  /// Fixed built-in shortcuts shown for reference below customizable actions.
  static List<HotkeyEntry> builtIn(AppLocalizations l10n) => <HotkeyEntry>[
    HotkeyEntry(
      keys: const <String>['Ctrl', '1..9'],
      label: l10n.hotkeyJumpTab,
      category: l10n.hotkeyCatTabs,
    ),
    HotkeyEntry(
      keys: const <String>['↑', '↓'],
      label: l10n.hotkeyRecallHistory,
      category: l10n.hotkeyCatChat,
    ),
  ];

  /// Complete display list using [bindings] (defaults if omitted).
  static List<HotkeyEntry> all(
    AppLocalizations l10n, {
    HotkeyBindings bindings = const HotkeyBindings(),
  }) => <HotkeyEntry>[
    for (final action in HotkeyAction.values)
      HotkeyEntry(
        keys: bindings.bindingFor(action).keyCapLabels,
        label: action.label(l10n),
        category: action.category(l10n),
      ),
    ...builtIn(l10n),
  ];
}
