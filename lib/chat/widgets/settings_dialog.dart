import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/hotkeys/echochat_hotkeys.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../services/twitch_auth_service.dart';
import '../state/echochat_providers.dart';
import 'chat_message_row.dart';
import 'echochat_text_field.dart';
import 'filters_settings_section.dart';
import 'mod_log_dialog.dart';
import 'twitch_device_login_dialog.dart';

enum SettingsPage {
  account,
  appearance,
  chat,
  moderation,
  filters,
  hotkeys,
  about,
}

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key, this.initialPage = SettingsPage.account});

  final SettingsPage initialPage;

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  late SettingsPage _page = widget.initialPage;
  late final TextEditingController _clientIdCtrl;
  final TextEditingController _manualTokenCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final SmoothScrollController _navScrollCtrl = SmoothScrollController();
  final FocusNode _hotkeyCaptureFocus = FocusNode(
    debugLabel: 'SettingsHotkeyRecorder',
  );
  HotkeyAction? _recordingHotkey;
  String? _hotkeyError;
  bool _signingIn = false;
  bool _testingSignIn = false;
  bool _advancedExpanded = false;
  String? _authMessage;
  TwitchAuthException? _lastUiAuthError;
  bool _authError = false;
  bool _detailsCopied = false;
  String _searchQuery = '';

  static const List<Color> _seedSwatches = <Color>[
    Color(0xFF7C5CFF), // Violet
    Color(0xFF3B82F6), // Azure
    Color(0xFF14B8A6), // Teal
    Color(0xFF22C55E), // Emerald
    Color(0xFFF59E0B), // Amber
    Color(0xFFEC4899), // Rose
  ];

  static const List<int> _messageLimitOptions = <int>[1000, 2500, 5000, 10000];

  @override
  void initState() {
    super.initState();
    _clientIdCtrl = TextEditingController(
      text: ref.read(settingsProvider).twitchClientId,
    );
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _manualTokenCtrl.dispose();
    _searchCtrl.dispose();
    _navScrollCtrl.dispose();
    _hotkeyCaptureFocus.dispose();
    super.dispose();
  }

  void _startRecordingHotkey(HotkeyAction action) {
    setState(() {
      _recordingHotkey = action;
      _hotkeyError = null;
    });
    _hotkeyCaptureFocus.requestFocus();
  }

  void _cancelRecordingHotkey() {
    if (_recordingHotkey == null && _hotkeyError == null) return;
    setState(() {
      _recordingHotkey = null;
      _hotkeyError = null;
    });
  }

  KeyEventResult _handleHotkeyRecordKey(KeyEvent event) {
    final action = _recordingHotkey;
    if (action == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    final hw = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        !hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed) {
      setState(() {
        _recordingHotkey = null;
        _hotkeyError = null;
      });
      return KeyEventResult.handled;
    }

    final candidate = HotkeyBinding.fromKeyEvent(event);
    if (candidate == null) {
      // Modifier key held down while composing combination.
      return KeyEventResult.handled;
    }

    final l10n = context.l10n;
    final validation = candidate.validate();
    if (validation == HotkeyValidationStatus.requiresModifier) {
      setState(() => _hotkeyError = l10n.hotkeyRequiresModifier);
      return KeyEventResult.handled;
    }
    if (validation == HotkeyValidationStatus.reservedTextShortcut) {
      setState(
        () => _hotkeyError = l10n.hotkeyReservedShortcut(candidate.formatted),
      );
      return KeyEventResult.handled;
    }

    final bindings = ref.read(settingsProvider).hotkeys;
    final conflict = bindings.findConflict(action, candidate);
    if (conflict != null) {
      setState(
        () => _hotkeyError = l10n.hotkeyConflict(
          candidate.formatted,
          conflict.label(l10n),
        ),
      );
      return KeyEventResult.handled;
    }

    ref.read(settingsProvider.notifier).setHotkey(action, candidate);
    setState(() {
      _recordingHotkey = null;
      _hotkeyError = null;
    });
    return KeyEventResult.handled;
  }

  Future<void> _startDeviceLogin() async {
    final l10n = context.l10n;
    final customId = _clientIdCtrl.text.trim();
    final effectiveClientId = TwitchAuthService.resolveClientId(customId);
    ref.read(settingsProvider.notifier).setTwitchClientId(customId);
    setState(() {
      _signingIn = true;
      _authError = false;
      _lastUiAuthError = null;
      _authMessage = null;
      _detailsCopied = false;
    });

    final account = await showDialog<AuthAccount>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TwitchDeviceLoginDialog(clientId: effectiveClientId),
    );
    if (!mounted) return;
    if (account != null) {
      await ref.read(settingsProvider.notifier).setAccount(account);
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = false;
        _lastUiAuthError = null;
        _authMessage = l10n.signedInAs(account.displayName);
      });
    } else {
      setState(() {
        _signingIn = false;
      });
    }
  }

  Future<void> _applyManualToken() async {
    final l10n = context.l10n;
    final raw = _manualTokenCtrl.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _signingIn = true;
      _authError = false;
      _lastUiAuthError = null;
      _detailsCopied = false;
      _authMessage = l10n.validatingToken;
    });
    try {
      final account = await ref
          .read(twitchAuthServiceProvider)
          .validateToken(raw);
      await ref.read(settingsProvider.notifier).setAccount(account);
      _manualTokenCtrl.clear();
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = false;
        _lastUiAuthError = null;
        _authMessage = l10n.signedInAs(account.login);
      });
    } on TwitchAuthException catch (e) {
      ref.read(lastAuthErrorProvider.notifier).setError(e.debugDetails);
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = true;
        _lastUiAuthError = e;
        _authMessage = localizedTwitchAuthError(l10n, e.code);
      });
    } catch (e) {
      final wrapped = TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        debugDetails: 'Manual token validation error: $e',
      );
      ref.read(lastAuthErrorProvider.notifier).setError(wrapped.debugDetails);
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = true;
        _lastUiAuthError = wrapped;
        _authMessage = localizedTwitchAuthError(l10n, wrapped.code);
      });
    }
  }

  Future<void> _testSignInDiagnostics() async {
    final l10n = context.l10n;
    final customId = _clientIdCtrl.text.trim();
    final effectiveClientId = TwitchAuthService.resolveClientId(customId);
    ref.read(settingsProvider.notifier).setTwitchClientId(customId);
    setState(() {
      _testingSignIn = true;
      _authError = false;
      _lastUiAuthError = null;
      _detailsCopied = false;
    });
    try {
      await ref
          .read(twitchAuthServiceProvider)
          .testSignInConfiguration(clientId: effectiveClientId);
      ref.read(lastAuthErrorProvider.notifier).setError(null);
      if (!mounted) return;
      setState(() {
        _testingSignIn = false;
        _authError = false;
        _lastUiAuthError = null;
        _authMessage = l10n.authDiagnosticsTestOk;
      });
    } on TwitchAuthException catch (e) {
      ref.read(lastAuthErrorProvider.notifier).setError(e.debugDetails);
      if (!mounted) return;
      setState(() {
        _testingSignIn = false;
        _authError = true;
        _lastUiAuthError = e;
        _authMessage = localizedTwitchAuthError(l10n, e.code);
      });
    } catch (e) {
      final wrapped = TwitchAuthException(
        code: TwitchAuthErrorCode.unexpectedResponse,
        debugDetails: 'Test sign-in failed: $e',
      );
      ref.read(lastAuthErrorProvider.notifier).setError(wrapped.debugDetails);
      if (!mounted) return;
      setState(() {
        _testingSignIn = false;
        _authError = true;
        _lastUiAuthError = wrapped;
        _authMessage = localizedTwitchAuthError(l10n, wrapped.code);
      });
    }
  }

  Future<void> _copyAuthErrorDetails() async {
    final err = _lastUiAuthError;
    if (err == null) return;
    final effectiveClientId = TwitchAuthService.resolveClientId(
      _clientIdCtrl.text,
    );
    await Clipboard.setData(
      ClipboardData(
        text: formatAuthDiagnosticDetails(
          clientId: effectiveClientId,
          error: err,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _detailsCopied = true);
  }

  void _addPresetModButton(AppSettings settings, PersistedModButton preset) {
    final next = <PersistedModButton>[...settings.modButtons, preset];
    ref.read(settingsProvider.notifier).setModButtons(next);
  }

  List<_NavPageSpec> _navPages(AppLocalizations l10n) => <_NavPageSpec>[
    _NavPageSpec(
      page: SettingsPage.account,
      icon: FluentIcons.person_20_regular,
      selectedIcon: FluentIcons.person_20_filled,
      title: l10n.sectionAccount,
      keywords: 'twitch login oauth token client scopes',
    ),
    _NavPageSpec(
      page: SettingsPage.appearance,
      icon: FluentIcons.color_20_regular,
      selectedIcon: FluentIcons.color_20_filled,
      title: l10n.sectionAppearance,
      keywords: 'theme dark oled light accent color language font emote size',
    ),
    _NavPageSpec(
      page: SettingsPage.chat,
      icon: FluentIcons.chat_20_regular,
      selectedIcon: FluentIcons.chat_20_filled,
      title: l10n.sectionChat,
      keywords:
          'timestamps rows shading hover badges limit deleted reply threads mention sound emote picker outside smooth scroll wheel momentum inertia preview tooltip delay size',
    ),
    _NavPageSpec(
      page: SettingsPage.moderation,
      icon: FluentIcons.shield_20_regular,
      selectedIcon: FluentIcons.shield_20_filled,
      title: l10n.sectionModeration,
      keywords: 'mod buttons timeout ban delete automod log',
    ),
    _NavPageSpec(
      page: SettingsPage.filters,
      icon: FluentIcons.filter_20_regular,
      selectedIcon: FluentIcons.filter_20_filled,
      title: l10n.sectionFilters,
      keywords: 'filter regex highlight ignore banwords blocked terms json',
    ),
    _NavPageSpec(
      page: SettingsPage.hotkeys,
      icon: FluentIcons.keyboard_20_regular,
      selectedIcon: FluentIcons.keyboard_20_filled,
      title: l10n.sectionHotkeys,
      keywords: 'shortcut ctrl tab switcher search emote picker',
    ),
    _NavPageSpec(
      page: SettingsPage.about,
      icon: FluentIcons.info_20_regular,
      selectedIcon: FluentIcons.info_20_filled,
      title: l10n.sectionAbout,
      keywords: 'version echochat desktop windows linux',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final sysAccent = ref.watch(systemAccentColorProvider);
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final l10n = context.l10n;

    final allPages = _navPages(l10n);
    final q = _searchQuery.trim().toLowerCase();
    final visiblePages = q.isEmpty
        ? allPages
        : allPages
              .where(
                (p) =>
                    p.title.toLowerCase().contains(q) ||
                    p.keywords.toLowerCase().contains(q),
              )
              .toList(growable: false);

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840, maxHeight: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Dialog header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 14, 14),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      FluentIcons.options_20_regular,
                      size: 20,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.settingsTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final sidebarWidth = constraints.maxWidth < 600 ? 176.0 : 220.0;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // Left page list + optional search
                      SizedBox(
                        width: sidebarWidth,
                        child: Material(
                          color: scheme.surfaceContainerLowest.withValues(
                            alpha: 0.65,
                          ),
                          shape: Border(
                            right: BorderSide(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.3,
                              ),
                            ),
                          ),
                          child: Column(
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                              child: EchoChatTextField(
                                controller: _searchCtrl,
                                hintText: l10n.settingsSearchHint,
                                prefixIcon: const Icon(
                                  FluentIcons.search_20_regular,
                                  size: 20,
                                ),
                                onChanged: (v) {
                                  setState(() {
                                    _searchQuery = v;
                                    final nextQ = v.trim().toLowerCase();
                                    if (nextQ.isNotEmpty) {
                                      final matches = allPages.where(
                                        (p) =>
                                            p.title
                                                .toLowerCase()
                                                .contains(nextQ) ||
                                            p.keywords
                                                .toLowerCase()
                                                .contains(nextQ),
                                      );
                                      if (matches.isNotEmpty &&
                                          !matches.any(
                                            (m) => m.page == _page,
                                          )) {
                                        _page = matches.first.page;
                                      }
                                    }
                                  });
                                },
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                controller: _navScrollCtrl,
                                padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                                itemCount: visiblePages.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 3),
                                itemBuilder: (context, idx) {
                                  final item = visiblePages[idx];
                                  final selected = item.page == _page;
                                  return ListTile(
                                    selected: selected,
                                    selectedTileColor: scheme.secondaryContainer
                                        .withValues(alpha: 0.78),
                                    shape: EchoChatSizing.tileShape(),
                                    contentPadding: EchoChatSizing.tilePadding,
                                    leading: Icon(
                                      selected ? item.selectedIcon : item.icon,
                                      size: 20,
                                      color: selected
                                          ? scheme.onSecondaryContainer
                                          : scheme.onSurfaceVariant,
                                    ),
                                    title: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? scheme.onSecondaryContainer
                                            : scheme.onSurface,
                                      ),
                                    ),
                                    onTap: () => setState(() {
                                      _page = item.page;
                                      if (_page != SettingsPage.hotkeys) {
                                        _recordingHotkey = null;
                                        _hotkeyError = null;
                                      }
                                    }),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      ),
                      // Right page content with rounded cards
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: ext.motionFast,
                          switchInCurve: ext.motionCurve,
                          child: SmoothScrollControllerBuilder(
                            key: ValueKey<SettingsPage>(_page),
                            builder: (context, scrollCtrl) => ListView(
                              controller: scrollCtrl,
                              padding: const EdgeInsets.all(20),
                              children: _buildPageContent(
                                context: context,
                                page: _page,
                                settings: settings,
                                notifier: notifier,
                                sysAccent: sysAccent,
                                l10n: l10n,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPageContent({
    required BuildContext context,
    required SettingsPage page,
    required AppSettings settings,
    required SettingsNotifier notifier,
    required Color? sysAccent,
    required AppLocalizations l10n,
  }) {
    switch (page) {
      case SettingsPage.account:
        return <Widget>[
          _SettingsSectionCard(
            icon: FluentIcons.person_20_regular,
            title: l10n.sectionAccount,
            description: l10n.sectionAccountDesc,
            child: _buildAccountBody(context, settings, notifier, l10n),
          ),
        ];

      case SettingsPage.appearance:
        return <Widget>[
          _SettingsSectionCard(
            icon: FluentIcons.color_20_regular,
            title: l10n.sectionAppearance,
            description: l10n.sectionAppearanceDesc,
            child: _buildAppearanceBody(
              context,
              settings,
              notifier,
              sysAccent,
              l10n,
            ),
          ),
        ];

      case SettingsPage.chat:
        return <Widget>[
          _SettingsSectionCard(
            icon: FluentIcons.chat_20_regular,
            title: l10n.sectionChat,
            description: l10n.sectionChatDesc,
            child: _buildChatBody(context, settings, notifier, l10n),
          ),
        ];

      case SettingsPage.moderation:
        return <Widget>[
          _SettingsSectionCard(
            icon: FluentIcons.shield_20_regular,
            title: l10n.sectionModeration,
            description: l10n.sectionModerationDesc,
            child: _buildModerationBody(context, settings, notifier, l10n),
          ),
        ];

      case SettingsPage.filters:
        return const <Widget>[FiltersSettingsSection()];

      case SettingsPage.hotkeys:
        return _buildHotkeysPage(context, settings, notifier, l10n);

      case SettingsPage.about:
        return <Widget>[_buildAboutCard(context, l10n)];
    }
  }

  // ---------------------------------------------------------------------------
  // 1. Account
  // ---------------------------------------------------------------------------

  Widget _buildAccountBody(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    final account = settings.account;
    final missingScopes = account == null || account.scopes.isEmpty
        ? const <String>[]
        : account.missingScopes(TwitchAuthService.moderationScopes);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (account != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: ext.twitchAccent.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 20,
                  backgroundColor: ext.twitchAccent.withValues(alpha: 0.2),
                  backgroundImage:
                      account.avatarUrl != null && account.avatarUrl!.isNotEmpty
                      ? NetworkImage(account.avatarUrl!)
                      : null,
                  child: account.avatarUrl == null || account.avatarUrl!.isEmpty
                      ? Text(
                          account.displayName[0].toUpperCase(),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ext.twitchAccent,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        account.displayName,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF38D39F),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '@${account.login} · ${l10n.connected}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: notifier.signOut,
                  icon: const Icon(FluentIcons.sign_out_20_regular, size: 20),
                  label: Text(l10n.signOut),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ext.twitchAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: ext.twitchAccent.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: ext.twitchAccent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    FluentIcons.tv_20_regular,
                    size: 22,
                    color: ext.twitchAccent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.twitchCardTitle,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.twitchCardDesc,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _signingIn ? null : _startDeviceLogin,
                  style: EchoChatSizing.rowButtonStyle(
                    backgroundColor: ext.twitchAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(
                    FluentIcons.arrow_enter_20_regular,
                    size: 20,
                  ),
                  label: Text(l10n.signInWithTwitch),
                ),
              ],
            ),
          ),

        if (ref.watch(authNeedsReloginProvider) && account == null) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  FluentIcons.warning_20_regular,
                  size: 20,
                  color: scheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.authErrRefreshFailed,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (missingScopes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  FluentIcons.warning_20_regular,
                  size: 20,
                  color: scheme.error,
                ),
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
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _signingIn ? null : _startDeviceLogin,
                  style: EchoChatSizing.rowButtonStyle(
                    height: EchoChatSizing.compactHeight,
                    radius: EchoChatSizing.compactRadius,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(l10n.reloginAction),
                ),
              ],
            ),
          ),
        ],

        if (_authMessage != null) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _authError
                  ? scheme.errorContainer.withValues(alpha: 0.5)
                  : scheme.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _authMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _authError
                        ? scheme.onErrorContainer
                        : scheme.onPrimaryContainer,
                  ),
                ),
                if (_authError && _lastUiAuthError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: _copyAuthErrorDetails,
                        style: EchoChatSizing.rowButtonStyle(
                          height: EchoChatSizing.compactHeight,
                          radius: EchoChatSizing.compactRadius,
                        ),
                        icon: Icon(
                          _detailsCopied
                              ? FluentIcons.checkmark_20_regular
                              : FluentIcons.copy_20_regular,
                          size: 16,
                        ),
                        label: Text(
                          _detailsCopied
                              ? l10n.deviceLoginDetailsCopied
                              : l10n.deviceLoginCopyDetails,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _signingIn ? null : _startDeviceLogin,
                        style: EchoChatSizing.rowButtonStyle(
                          height: EchoChatSizing.compactHeight,
                          radius: EchoChatSizing.compactRadius,
                        ),
                        icon: const Icon(
                          FluentIcons.arrow_clockwise_20_regular,
                          size: 16,
                        ),
                        label: Text(l10n.deviceLoginTryAgain),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],

        const SizedBox(height: 10),
        ListTile(
          shape: EchoChatSizing.tileShape(),
          contentPadding: EchoChatSizing.tilePadding,
          leading: const EchoChatLeadingIcon(icon: FluentIcons.code_20_regular),
          title: Text(
            l10n.advanced,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            l10n.advancedDesc,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          trailing: AnimatedRotation(
            turns: _advancedExpanded ? 0.5 : 0.0,
            duration: ext.motionFast,
            curve: ext.motionCurve,
            child: const Icon(FluentIcons.chevron_down_20_regular, size: 20),
          ),
          onTap: () => setState(() => _advancedExpanded = !_advancedExpanded),
        ),
        AnimatedSize(
          duration: ext.motionNormal,
          curve: ext.motionCurve,
          alignment: Alignment.topCenter,
          child: _advancedExpanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _SettingRowLabel(label: l10n.twitchClientIdLabel),
                      const SizedBox(height: 6),
                      EchoChatTextField(
                        controller: _clientIdCtrl,
                        hintText: l10n.twitchClientIdHint,
                        onChanged: (value) {
                          notifier.setTwitchClientId(value);
                          setState(() {});
                        },
                      ),
                      const SizedBox(height: 14),
                      _SettingRowLabel(label: l10n.manualTokenLabel),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              FluentIcons.warning_20_regular,
                              size: 18,
                              color: scheme.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.manualTokenWarning,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: EchoChatTextField(
                              controller: _manualTokenCtrl,
                              obscureText: true,
                              hintText: l10n.manualTokenHint,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _signingIn ? null : _applyManualToken,
                            style: EchoChatSizing.rowButtonStyle(
                              height: EchoChatSizing.inputHeight,
                              radius: EchoChatSizing.inputRadius,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                            ),
                            child: Text(l10n.useToken),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Diagnostics block
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh.withValues(
                            alpha: 0.55,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  FluentIcons.stethoscope_20_regular,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.authDiagnosticsTitle,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _testingSignIn
                                      ? null
                                      : _testSignInDiagnostics,
                                  style: EchoChatSizing.rowButtonStyle(
                                    height: EchoChatSizing.compactHeight,
                                    radius: EchoChatSizing.compactRadius,
                                  ),
                                  icon: _testingSignIn
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          FluentIcons.plug_connected_20_regular,
                                          size: 16,
                                        ),
                                  label: Text(l10n.authDiagnosticsTestButton),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.authDiagnosticsClientId(
                                TwitchAuthService.maskClientId(
                                  TwitchAuthService.resolveClientId(
                                    _clientIdCtrl.text,
                                  ),
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Builder(
                              builder: (_) {
                                final lastErr = ref.watch(
                                  lastAuthErrorProvider,
                                );
                                return Text(
                                  lastErr == null || lastErr.isEmpty
                                      ? l10n.authDiagnosticsNoError
                                      : l10n.authDiagnosticsLastError(lastErr),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: lastErr == null || lastErr.isEmpty
                                        ? scheme.onSurfaceVariant
                                        : scheme.error,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Appearance
  // ---------------------------------------------------------------------------

  Widget _buildAppearanceBody(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    Color? sysAccent,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingRowLabel(
          icon: FluentIcons.dark_theme_20_regular,
          label: l10n.themeLabel,
        ),
        const SizedBox(height: 8),
        SegmentedButton<AppThemeChoice>(
          segments: <ButtonSegment<AppThemeChoice>>[
            ButtonSegment<AppThemeChoice>(
              value: AppThemeChoice.system,
              label: Text(l10n.themeSystem),
              icon: const Icon(FluentIcons.desktop_20_regular, size: 20),
            ),
            ButtonSegment<AppThemeChoice>(
              value: AppThemeChoice.dark,
              label: Text(l10n.themeDark),
              icon: const Icon(FluentIcons.weather_moon_20_regular, size: 20),
            ),
            ButtonSegment<AppThemeChoice>(
              value: AppThemeChoice.oled,
              label: Text(l10n.themeOled),
              icon: const Icon(FluentIcons.dark_theme_20_regular, size: 20),
            ),
            ButtonSegment<AppThemeChoice>(
              value: AppThemeChoice.light,
              label: Text(l10n.themeLight),
              icon: const Icon(FluentIcons.weather_sunny_20_regular, size: 20),
            ),
          ],
          selected: <AppThemeChoice>{settings.themeChoice},
          onSelectionChanged: (s) => notifier.setThemeChoice(s.first),
        ),
        _sectionDivider(scheme),

        Row(
          children: <Widget>[
            _SettingRowLabel(
              icon: FluentIcons.color_20_regular,
              label: l10n.accentLabel,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _SystemAccentChip(
                    label: l10n.accentSystem,
                    color: sysAccent ?? EchoChatTheme.defaultSeed,
                    selected: settings.useSystemAccent,
                    onTap: notifier.setUseSystemAccent,
                  ),
                  for (final color in _seedSwatches)
                    _AccentSwatch(
                      color: color,
                      selected:
                          !settings.useSystemAccent &&
                          settings.seedColorValue == color.toARGB32(),
                      onTap: () => notifier.setSeedColor(color),
                    ),
                ],
              ),
            ),
          ],
        ),
        _sectionDivider(scheme),

        _SettingRowLabel(
          icon: FluentIcons.globe_20_regular,
          label: l10n.languageLabel,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final opt in echoChatLanguageOptions)
                _AnimatedLanguageChip(
                  label: opt.code == null ? l10n.languageSystem : opt.nativeName,
                  selected: settings.localeCode == opt.code,
                  onSelected: () => notifier.setLocaleCode(opt.code),
                ),
            ],
          ),
        ),
        _sectionDivider(scheme),

        _SliderRow(
          icon: FluentIcons.text_font_20_regular,
          label: l10n.fontSizeLabel,
          valueBadge: '${settings.fontSize.toStringAsFixed(1)} pt',
          value: settings.fontSize,
          min: 11,
          max: 20,
          divisions: 18,
          onChanged: notifier.setFontSize,
        ),
        const SizedBox(height: 6),
        _SliderRow(
          icon: FluentIcons.emoji_20_regular,
          label: l10n.emoteSizeLabel,
          valueBadge: '${(settings.emoteScale * 100).round()}%',
          value: settings.emoteScale,
          min: 0.75,
          max: 1.5,
          divisions: 6,
          onChanged: notifier.setEmoteScale,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Chat
  // ---------------------------------------------------------------------------

  Widget _buildChatBody(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingRowLabel(
          icon: FluentIcons.clock_20_regular,
          label: l10n.timestampFormatLabel,
        ),
        const SizedBox(height: 8),
        SegmentedButton<TimestampFormat>(
          segments: <ButtonSegment<TimestampFormat>>[
            ButtonSegment<TimestampFormat>(
              value: TimestampFormat.off,
              label: Text(l10n.timestampOff),
            ),
            const ButtonSegment<TimestampFormat>(
              value: TimestampFormat.hhmm,
              label: Text('HH:MM'),
            ),
            const ButtonSegment<TimestampFormat>(
              value: TimestampFormat.hhmmss,
              label: Text('HH:MM:SS'),
            ),
            ButtonSegment<TimestampFormat>(
              value: TimestampFormat.h12mm,
              label: Text(l10n.timestamp12h),
            ),
          ],
          selected: <TimestampFormat>{settings.timestampFormat},
          onSelectionChanged: (s) => notifier.setTimestampFormat(s.first),
        ),
        _sectionDivider(scheme),

        _SettingsSwitchTile(
          icon: FluentIcons.text_align_left_20_regular,
          title: l10n.alternatingRows,
          subtitle: l10n.alternatingRowsDesc,
          value: settings.alternatingRows,
          onChanged: notifier.setAlternatingRows,
        ),
        _sectionDivider(scheme),
        _SettingRowLabel(
          icon: FluentIcons.pause_circle_20_regular,
          label: l10n.chatPauseModeLabel,
        ),
        const SizedBox(height: 8),
        SegmentedButton<ChatPauseMode>(
          segments: <ButtonSegment<ChatPauseMode>>[
            ButtonSegment<ChatPauseMode>(
              value: ChatPauseMode.onHover,
              icon: const Icon(FluentIcons.cursor_20_regular, size: 18),
              label: Text(l10n.chatPauseModeOnHover),
            ),
            ButtonSegment<ChatPauseMode>(
              value: ChatPauseMode.onlyWhenScrolledUp,
              icon: const Icon(FluentIcons.arrow_up_20_regular, size: 18),
              label: Text(l10n.chatPauseModeOnlyWhenScrolledUp),
            ),
          ],
          selected: <ChatPauseMode>{settings.chatPauseMode},
          onSelectionChanged: (s) => notifier.setChatPauseMode(s.first),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.chatPauseModeDesc,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        _sectionDivider(scheme),
        _SettingRowLabel(
          icon: FluentIcons.arrow_sort_20_regular,
          label: l10n.smoothScrollingLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              avatar: const Icon(FluentIcons.prohibited_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.smoothScrollingOff),
              selected: settings.smoothScrollMode == SmoothScrollMode.off,
              onSelected: (_) =>
                  notifier.setSmoothScrollMode(SmoothScrollMode.off),
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.arrow_sort_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.smoothScrollingSmooth),
              selected: settings.smoothScrollMode == SmoothScrollMode.smooth,
              onSelected: (_) =>
                  notifier.setSmoothScrollMode(SmoothScrollMode.smooth),
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.sparkle_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.smoothScrollingVerySmooth),
              selected:
                  settings.smoothScrollMode == SmoothScrollMode.verySmooth,
              onSelected: (_) =>
                  notifier.setSmoothScrollMode(SmoothScrollMode.verySmooth),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          l10n.smoothScrollingDesc,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        _sectionDivider(scheme),
        _SettingsSwitchTile(
          icon: FluentIcons.ribbon_20_regular,
          title: l10n.showBadgesLabel,
          subtitle: l10n.showBadgesDesc,
          value: settings.showBadges,
          onChanged: notifier.setShowBadges,
        ),
        _SettingsSwitchTile(
          icon: FluentIcons.arrow_reply_20_regular,
          title: l10n.replyThreadsLabel,
          subtitle: l10n.replyThreadsDesc,
          value: settings.showReplyThreads,
          onChanged: notifier.setShowReplyThreads,
        ),
        _SettingsSwitchTile(
          icon: FluentIcons.alert_20_regular,
          title: l10n.mentionSoundLabel,
          subtitle: l10n.mentionSoundDesc,
          value: settings.mentionSoundEnabled,
          onChanged: notifier.setMentionSoundEnabled,
        ),
        _SettingsSwitchTile(
          icon: FluentIcons.emoji_20_regular,
          title: l10n.closeEmotePickerOutside,
          subtitle: l10n.closeEmotePickerOutsideDesc,
          value: settings.closeEmotePickerOnOutsideClick,
          onChanged: notifier.setCloseEmotePickerOnOutsideClick,
        ),
        _sectionDivider(scheme),
        _SettingsSwitchTile(
          icon: FluentIcons.image_20_regular,
          title: l10n.emoteHoverPreviewLabel,
          subtitle: l10n.emoteHoverPreviewDesc,
          value: settings.emoteHoverPreview,
          onChanged: notifier.setEmoteHoverPreview,
        ),
        const SizedBox(height: 10),
        _SettingRowLabel(
          icon: FluentIcons.resize_image_20_regular,
          label: l10n.emotePreviewSizeLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              avatar: const Icon(FluentIcons.resize_small_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewSizeSmall),
              selected: settings.emotePreviewSize == EmotePreviewSize.small,
              onSelected: settings.emoteHoverPreview
                  ? (_) => notifier.setEmotePreviewSize(EmotePreviewSize.small)
                  : null,
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.image_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewSizeMedium),
              selected: settings.emotePreviewSize == EmotePreviewSize.medium,
              onSelected: settings.emoteHoverPreview
                  ? (_) => notifier.setEmotePreviewSize(EmotePreviewSize.medium)
                  : null,
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.resize_large_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewSizeLarge),
              selected: settings.emotePreviewSize == EmotePreviewSize.large,
              onSelected: settings.emoteHoverPreview
                  ? (_) => notifier.setEmotePreviewSize(EmotePreviewSize.large)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _SettingRowLabel(
          icon: FluentIcons.timer_20_regular,
          label: l10n.emotePreviewDelayLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              avatar: const Icon(FluentIcons.flash_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewDelayInstant),
              selected: settings.emotePreviewDelay == EmotePreviewDelay.instant,
              onSelected: settings.emoteHoverPreview
                  ? (_) =>
                        notifier.setEmotePreviewDelay(EmotePreviewDelay.instant)
                  : null,
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.clock_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewDelayShort),
              selected: settings.emotePreviewDelay == EmotePreviewDelay.short,
              onSelected: settings.emoteHoverPreview
                  ? (_) =>
                        notifier.setEmotePreviewDelay(EmotePreviewDelay.short)
                  : null,
            ),
            ChoiceChip(
              avatar: const Icon(FluentIcons.hourglass_20_regular, size: 16),
              showCheckmark: false,
              label: Text(l10n.emotePreviewDelayNormal),
              selected: settings.emotePreviewDelay == EmotePreviewDelay.normal,
              onSelected: settings.emoteHoverPreview
                  ? (_) =>
                        notifier.setEmotePreviewDelay(EmotePreviewDelay.normal)
                  : null,
            ),
          ],
        ),
        _sectionDivider(scheme),

        _SettingRowLabel(
          icon: FluentIcons.chat_dismiss_20_regular,
          label: l10n.deletedMessagesLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              label: Text(l10n.deletedHide),
              selected: settings.deletedMessageMode == DeletedMessageMode.hide,
              onSelected: (_) =>
                  notifier.setDeletedMessageMode(DeletedMessageMode.hide),
            ),
            ChoiceChip(
              label: Text(l10n.deletedStrikeThrough),
              selected:
                  settings.deletedMessageMode ==
                  DeletedMessageMode.strikeThrough,
              onSelected: (_) => notifier.setDeletedMessageMode(
                DeletedMessageMode.strikeThrough,
              ),
            ),
            ChoiceChip(
              label: Text(l10n.deletedShowNormally),
              selected:
                  settings.deletedMessageMode ==
                  DeletedMessageMode.showNormally,
              onSelected: (_) => notifier.setDeletedMessageMode(
                DeletedMessageMode.showNormally,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _SettingRowLabel(
          icon: FluentIcons.person_prohibited_20_regular,
          label: l10n.clearedChatMessagesLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              label: Text(l10n.deletedHide),
              selected:
                  settings.clearedChatMessageMode == DeletedMessageMode.hide,
              onSelected: (_) =>
                  notifier.setClearedChatMessageMode(DeletedMessageMode.hide),
            ),
            ChoiceChip(
              label: Text(l10n.deletedStrikeThrough),
              selected:
                  settings.clearedChatMessageMode ==
                  DeletedMessageMode.strikeThrough,
              onSelected: (_) => notifier.setClearedChatMessageMode(
                DeletedMessageMode.strikeThrough,
              ),
            ),
            ChoiceChip(
              label: Text(l10n.deletedShowNormally),
              selected:
                  settings.clearedChatMessageMode ==
                  DeletedMessageMode.showNormally,
              onSelected: (_) => notifier.setClearedChatMessageMode(
                DeletedMessageMode.showNormally,
              ),
            ),
          ],
        ),
        _sectionDivider(scheme),

        _SettingRowLabel(
          icon: FluentIcons.history_20_regular,
          label: l10n.messageLimitLabel,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final limit in _messageLimitOptions)
              ChoiceChip(
                label: Text('$limit'),
                selected: settings.messageLimit == limit,
                onSelected: (_) => notifier.setMessageLimit(limit),
              ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Moderation
  // ---------------------------------------------------------------------------

  Widget _buildModerationBody(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsSwitchTile(
          icon: FluentIcons.shield_20_regular,
          title: l10n.showModButtons,
          subtitle: l10n.showModButtonsDesc,
          value: settings.showModButtons,
          onChanged: notifier.setShowModButtons,
        ),
        const SizedBox(height: 10),
        Text(
          l10n.shiftLongerTimeoutHint,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (var i = 0; i < settings.modButtons.length; i++)
              InputChip(
                avatar: Icon(
                  settings.modButtons[i].toButton().icon,
                  size: 16,
                  color: settings.modButtons[i].type == ModActionType.ban
                      ? scheme.error
                      : scheme.primary,
                ),
                label: Text(settings.modButtons[i].label),
                onDeleted: settings.modButtons.length <= 1
                    ? null
                    : () {
                        final next = List<PersistedModButton>.of(
                          settings.modButtons,
                        )..removeAt(i);
                        notifier.setModButtons(next);
                      },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ActionChip(
              avatar: const Icon(FluentIcons.add_20_regular, size: 18),
              label: const Text('30s'),
              onPressed: () => _addPresetModButton(
                settings,
                const PersistedModButton(
                  label: '30s',
                  type: ModActionType.timeout,
                  durationSeconds: 30,
                ),
              ),
            ),
            ActionChip(
              avatar: const Icon(FluentIcons.add_20_regular, size: 18),
              label: const Text('5m'),
              onPressed: () => _addPresetModButton(
                settings,
                const PersistedModButton(
                  label: '5m',
                  type: ModActionType.timeout,
                  durationSeconds: 300,
                ),
              ),
            ),
            ActionChip(
              avatar: const Icon(FluentIcons.add_20_regular, size: 18),
              label: const Text('1h'),
              onPressed: () => _addPresetModButton(
                settings,
                const PersistedModButton(
                  label: '1h',
                  type: ModActionType.timeout,
                  durationSeconds: 3600,
                ),
              ),
            ),
          ],
        ),
        _sectionDivider(scheme),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () {
              // ignore: unawaited_futures
              EchoChatMotion.showAnimatedDialog<void>(
                context: context,
                builder: (_) => const ModLogDialog(),
              );
            },
            icon: const Icon(FluentIcons.shield_20_filled, size: 20),
            label: Text(l10n.modLogTitle),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 6. Hotkeys (customizable with live capture, conflict detection, reset)
  // ---------------------------------------------------------------------------

  List<Widget> _buildHotkeysPage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final hotkeys = settings.hotkeys;

    final grouped = <String, List<HotkeyAction>>{};
    for (final action in HotkeyAction.values) {
      (grouped[action.category(l10n)] ??= <HotkeyAction>[]).add(action);
    }
    final builtIn = EchoChatHotkeys.builtIn(l10n);

    return <Widget>[
      Focus(
        focusNode: _hotkeyCaptureFocus,
        onKeyEvent: (_, event) => _handleHotkeyRecordKey(event),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Top bar: hint + Reset all
            Material(
              color: scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(EchoChatSizing.cardRadius),
                side: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    const EchoChatLeadingIcon(
                      icon: FluentIcons.keyboard_20_regular,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.hotkeyRecordHint,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('hotkey-reset-all'),
                      onPressed: hotkeys.hasAnyCustom
                          ? () {
                              _cancelRecordingHotkey();
                              notifier.resetAllHotkeys();
                            }
                          : null,
                      style: EchoChatSizing.rowButtonStyle(
                        height: EchoChatSizing.compactHeight,
                        radius: EchoChatSizing.compactRadius,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(
                        FluentIcons.arrow_reset_20_regular,
                        size: 16,
                      ),
                      label: Text(l10n.hotkeyResetAll),
                    ),
                  ],
                ),
              ),
            ),
            if (_hotkeyError != null) ...<Widget>[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey<String>('hotkey-error-banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FluentIcons.warning_20_regular,
                      size: 18,
                      color: scheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _hotkeyError!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final entry in grouped.entries) ...<Widget>[
              _SettingsSectionCard(
                icon: FluentIcons.keyboard_20_regular,
                title: entry.key,
                description: '',
                child: Column(
                  children: <Widget>[
                    for (final action in entry.value)
                      _buildHotkeyActionTile(
                        context: context,
                        action: action,
                        binding: hotkeys.bindingFor(action),
                        isCustom: hotkeys.isCustom(action),
                        isRecording: _recordingHotkey == action,
                        notifier: notifier,
                        l10n: l10n,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            _SettingsSectionCard(
              icon: FluentIcons.info_20_regular,
              title: l10n.hotkeyFixedShortcuts,
              description: '',
              child: Column(
                children: <Widget>[
                  for (final hk in builtIn)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: ListTile(
                        shape: EchoChatSizing.tileShape(),
                        contentPadding: EchoChatSizing.tilePadding,
                        tileColor: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.35,
                        ),
                        leading: const EchoChatLeadingIcon(
                          icon: FluentIcons.keyboard_20_regular,
                        ),
                        title: Text(
                          hk.label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: <Widget>[
                            for (final key in hk.keys)
                              _keyCapBadge(scheme, key),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _buildHotkeyActionTile({
    required BuildContext context,
    required HotkeyAction action,
    required HotkeyBinding binding,
    required bool isCustom,
    required bool isRecording,
    required SettingsNotifier notifier,
    required AppLocalizations l10n,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        key: ValueKey<String>('hotkey-row-${action.name}'),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EchoChatSizing.tileRadius),
          side: isRecording
              ? BorderSide(color: scheme.primary, width: 1.5)
              : BorderSide.none,
        ),
        contentPadding: EchoChatSizing.tilePadding,
        tileColor: isRecording
            ? scheme.primaryContainer.withValues(alpha: 0.45)
            : scheme.surfaceContainerHigh.withValues(alpha: 0.4),
        leading: EchoChatLeadingIcon(
          icon: FluentIcons.keyboard_20_regular,
          color: isRecording ? scheme.primary : null,
        ),
        title: Text(
          action.label(l10n),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        onTap: () {
          if (isRecording) {
            _cancelRecordingHotkey();
          } else {
            _startRecordingHotkey(action);
          }
        },
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (isRecording)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.hotkeyPressKeys,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimary,
                  ),
                ),
              )
            else
              Wrap(
                spacing: 4,
                children: <Widget>[
                  for (final key in binding.keyCapLabels)
                    _keyCapBadge(scheme, key, highlighted: isCustom),
                ],
              ),
            if (isCustom) ...<Widget>[
              const SizedBox(width: 6),
              IconButton(
                key: ValueKey<String>('hotkey-reset-${action.name}'),
                onPressed: () {
                  if (isRecording) _cancelRecordingHotkey();
                  notifier.resetHotkey(action);
                },
                tooltip: l10n.hotkeyResetAction,
                style: EchoChatSizing.rowIconButtonStyle(
                  size: 28,
                  radius: 8,
                ),
                icon: const Icon(FluentIcons.arrow_reset_20_regular, size: 15),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _keyCapBadge(
    ColorScheme scheme,
    String key, {
    bool highlighted = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: highlighted
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Text(
        key,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: highlighted ? scheme.onSecondaryContainer : scheme.onSurface,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 7. About
  // ---------------------------------------------------------------------------

  Widget _buildAboutCard(BuildContext context, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    return _SettingsSectionCard(
      icon: FluentIcons.info_20_regular,
      title: l10n.sectionAbout,
      description: l10n.sectionAboutDesc,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/icons/echochat.png',
                  width: 52,
                  height: 52,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'EchoChat',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'v0.2.1 · Windows & Linux Desktop',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            l10n.welcomeSubtitle,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Chip(label: Text('Twitch + Kick')),
              Chip(label: Text('7TV · BTTV · FFZ')),
              Chip(label: Text('60fps Emote Engine')),
              Chip(label: Text('Material 3')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionDivider(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Divider(
      height: 1,
      color: scheme.outlineVariant.withValues(alpha: 0.3),
    ),
  );
}

class _NavPageSpec {
  const _NavPageSpec({
    required this.page,
    required this.icon,
    required this.selectedIcon,
    required this.title,
    required this.keywords,
  });

  final SettingsPage page;
  final IconData icon;
  final IconData selectedIcon;
  final String title;
  final String keywords;
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EchoChatSizing.cardRadius),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                EchoChatLeadingIcon(icon: icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (description.isNotEmpty)
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _SettingRowLabel extends StatelessWidget {
  const _SettingRowLabel({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (icon == null) {
      return Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        EchoChatLeadingIcon(icon: icon!, containerSize: 28, size: 18),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    this.icon,
    required this.label,
    required this.valueBadge,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final IconData? icon;
  final String label;
  final String valueBadge;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        _SettingRowLabel(icon: icon, label: label),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            valueBadge,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSecondaryContainer,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      shape: EchoChatSizing.tileShape(),
      contentPadding: EchoChatSizing.tilePadding,
      secondary: EchoChatLeadingIcon(icon: icon),
      title: Text(
        title,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _SystemAccentChip extends StatelessWidget {
  const _SystemAccentChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: ext.motionFast,
        curve: ext.motionCurve,
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.onSurface : Colors.transparent,
            width: 2.2,
          ),
        ),
        child: selected
            ? const Icon(
                FluentIcons.checkmark_20_filled,
                size: 16,
                color: Colors.white,
              )
            : null,
      ),
    );
  }
}

class _AnimatedLanguageChip extends StatelessWidget {
  const _AnimatedLanguageChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}
