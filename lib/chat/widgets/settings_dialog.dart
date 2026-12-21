import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../services/twitch_auth_service.dart';
import '../state/echochat_providers.dart';
import 'chat_message_row.dart';
import 'echochat_text_field.dart';

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  late final TextEditingController _clientIdCtrl;
  final TextEditingController _manualTokenCtrl = TextEditingController();
  bool _signingIn = false;
  bool _advancedExpanded = false;
  String? _authMessage;
  bool _authError = false;

  static const List<Color> _seedSwatches = <Color>[
    Color(0xFF7C5CFF), // Violet
    Color(0xFF3B82F6), // Azure
    Color(0xFF14B8A6), // Teal
    Color(0xFF22C55E), // Emerald
    Color(0xFFF59E0B), // Amber
    Color(0xFFEC4899), // Rose
  ];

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
    super.dispose();
  }

  Future<void> _startOAuthLogin() async {
    final l10n = context.l10n;
    final customId = _clientIdCtrl.text.trim();
    final effectiveClientId = TwitchAuthService.resolveClientId(customId);
    ref.read(settingsProvider.notifier).setTwitchClientId(customId);
    setState(() {
      _signingIn = true;
      _authError = false;
      _authMessage = l10n.waitingForBrowserLogin;
    });
    try {
      final account = await ref
          .read(twitchAuthServiceProvider)
          .loginWithBrowser(clientId: effectiveClientId);
      await ref.read(settingsProvider.notifier).setAccount(account);
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = false;
        _authMessage = l10n.signedInAs(account.displayName);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = true;
        _authMessage = '$e';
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
        _authMessage = l10n.signedInAs(account.login);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = true;
        _authMessage = '$e';
      });
    }
  }

  void _addPresetModButton(AppSettings settings, PersistedModButton preset) {
    final next = <PersistedModButton>[...settings.modButtons, preset];
    ref.read(settingsProvider.notifier).setModButtons(next);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final sysAccent = ref.watch(systemAccentColorProvider);
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final l10n = context.l10n;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Dialog header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 14, 14),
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
                      Icons.tune_rounded,
                      size: 18,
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
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  // 1. Account Card
                  _SettingsSectionCard(
                    icon: Icons.person_outline_rounded,
                    title: l10n.sectionAccount,
                    description: l10n.sectionAccountDesc,
                    child: _buildAccountBody(context, settings, notifier, l10n),
                  ),
                  const SizedBox(height: 14),

                  // 2. Appearance Card
                  _SettingsSectionCard(
                    icon: Icons.palette_outlined,
                    title: l10n.sectionAppearance,
                    description: l10n.sectionAppearanceDesc,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        // Theme row — System, Dark, OLED, Light
                        _SettingRowLabel(label: l10n.themeLabel),
                        const SizedBox(height: 8),
                        SegmentedButton<AppThemeChoice>(
                          segments: <ButtonSegment<AppThemeChoice>>[
                            ButtonSegment<AppThemeChoice>(
                              value: AppThemeChoice.system,
                              label: Text(l10n.themeSystem),
                              icon: const Icon(
                                Icons.desktop_windows_rounded,
                                size: 16,
                              ),
                            ),
                            ButtonSegment<AppThemeChoice>(
                              value: AppThemeChoice.dark,
                              label: Text(l10n.themeDark),
                              icon: const Icon(
                                Icons.dark_mode_rounded,
                                size: 16,
                              ),
                            ),
                            ButtonSegment<AppThemeChoice>(
                              value: AppThemeChoice.oled,
                              label: Text(l10n.themeOled),
                              icon: const Icon(
                                Icons.contrast_rounded,
                                size: 16,
                              ),
                            ),
                            ButtonSegment<AppThemeChoice>(
                              value: AppThemeChoice.light,
                              label: Text(l10n.themeLight),
                              icon: const Icon(
                                Icons.light_mode_rounded,
                                size: 16,
                              ),
                            ),
                          ],
                          selected: <AppThemeChoice>{settings.themeChoice},
                          onSelectionChanged: (s) =>
                              notifier.setThemeChoice(s.first),
                        ),
                        _sectionDivider(scheme),

                        // Accent color row
                        Row(
                          children: <Widget>[
                            _SettingRowLabel(label: l10n.accentLabel),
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
                                      selected: !settings.useSystemAccent &&
                                          settings.seedColorValue ==
                                              color.toARGB32(),
                                      onTap: () => notifier.setSeedColor(color),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        _sectionDivider(scheme),

                        // Language picker — inline rounded card with ChoiceChips
                        _SettingRowLabel(label: l10n.languageLabel),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh.withValues(
                              alpha: 0.55,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              for (final opt in echoChatLanguageOptions)
                                _AnimatedLanguageChip(
                                  label: opt.code == null
                                      ? l10n.languageSystem
                                      : opt.nativeName,
                                  selected: settings.localeCode == opt.code,
                                  onSelected: () =>
                                      notifier.setLocaleCode(opt.code),
                                ),
                            ],
                          ),
                        ),
                        _sectionDivider(scheme),

                        // Font size row
                        Row(
                          children: <Widget>[
                            _SettingRowLabel(label: l10n.fontSizeLabel),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer.withValues(
                                  alpha: 0.7,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${settings.fontSize.toStringAsFixed(1)} pt',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSecondaryContainer,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Slider(
                                value: settings.fontSize,
                                min: 11,
                                max: 20,
                                divisions: 18,
                                onChanged: notifier.setFontSize,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 3. Chat Card
                  _SettingsSectionCard(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: l10n.sectionChat,
                    description: l10n.sectionChatDesc,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Column(
                      children: <Widget>[
                        SwitchListTile(
                          shape: EchoChatSizing.tileShape(),
                          contentPadding: EchoChatSizing.tilePadding,
                          title: Text(
                            l10n.showTimestamps,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            l10n.showTimestampsDesc,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: settings.showTimestamps,
                          onChanged: notifier.setShowTimestamps,
                        ),
                        _subtleTileDivider(scheme),
                        SwitchListTile(
                          shape: EchoChatSizing.tileShape(),
                          contentPadding: EchoChatSizing.tilePadding,
                          title: Text(
                            l10n.alternatingRows,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            l10n.alternatingRowsDesc,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: settings.alternatingRows,
                          onChanged: notifier.setAlternatingRows,
                        ),
                        _subtleTileDivider(scheme),
                        SwitchListTile(
                          shape: EchoChatSizing.tileShape(),
                          contentPadding: EchoChatSizing.tilePadding,
                          title: Text(
                            l10n.pauseOnHover,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            l10n.pauseOnHoverDesc,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: settings.pauseOnHover,
                          onChanged: notifier.setPauseOnHover,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 4. Moderation Card
                  _SettingsSectionCard(
                    icon: Icons.shield_outlined,
                    title: l10n.sectionModeration,
                    description: l10n.sectionModerationDesc,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SwitchListTile(
                          shape: EchoChatSizing.tileShape(),
                          contentPadding: EchoChatSizing.tilePadding,
                          title: Text(
                            l10n.showModButtons,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            l10n.showModButtonsDesc,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: settings.showModButtons,
                          onChanged: notifier.setShowModButtons,
                        ),
                        AnimatedSize(
                          duration: ripple.motionNormal,
                          curve: ripple.motionCurve,
                          alignment: Alignment.topCenter,
                          child: settings.showModButtons
                              ? Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    6,
                                    14,
                                    10,
                                  ),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: <Widget>[
                                      for (
                                        var i = 0;
                                        i < settings.modButtons.length;
                                        i++
                                      )
                                        InputChip(
                                          label: Text(
                                            settings.modButtons[i].label,
                                          ),
                                          onDeleted:
                                              settings.modButtons.length > 1
                                              ? () {
                                                  final next =
                                                      List<PersistedModButton>.of(
                                                        settings.modButtons,
                                                      )..removeAt(i);
                                                  notifier.setModButtons(next);
                                                }
                                              : null,
                                        ),
                                      for (final preset
                                          in const <PersistedModButton>[
                                            PersistedModButton(
                                              label: '10s',
                                              type: ModActionType.timeout,
                                              durationSeconds: 10,
                                            ),
                                            PersistedModButton(
                                              label: '5m',
                                              type: ModActionType.timeout,
                                              durationSeconds: 300,
                                            ),
                                            PersistedModButton(
                                              label: '1h',
                                              type: ModActionType.timeout,
                                              durationSeconds: 3600,
                                            ),
                                            PersistedModButton(
                                              label: '24h',
                                              type: ModActionType.timeout,
                                              durationSeconds: 86400,
                                            ),
                                          ])
                                        ActionChip(
                                          avatar: const Icon(
                                            Icons.add_rounded,
                                            size: 15,
                                          ),
                                          label: Text('+ ${preset.label}'),
                                          onPressed: () => _addPresetModButton(
                                            settings,
                                            preset,
                                          ),
                                        ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Compact About footer with EchoChat app icon
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(
                        EchoChatSizing.cardRadius,
                      ),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            'assets/icons/echochat.png',
                            width: 34,
                            height: 34,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n.appTitle,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'v0.1.0 · io.github.auren0.echochat',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountBody(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    final account = settings.account;

    if (account != null) {
      final hasAvatar =
          account.avatarUrl != null && account.avatarUrl!.isNotEmpty;
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 22,
              backgroundColor: ripple.twitchAccent.withValues(alpha: 0.2),
              backgroundImage: hasAvatar
                  ? NetworkImage(account.avatarUrl!)
                  : null,
              child: hasAvatar
                  ? null
                  : Text(
                      account.displayName[0].toUpperCase(),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ripple.twitchAccent,
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    account.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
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
                        l10n.connected,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF38D39F),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '· @${account.login}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: notifier.signOut,
              style: EchoChatSizing.rowButtonStyle(),
              icon: const Icon(Icons.logout_rounded, size: 16),
              label: Text(l10n.signOut),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Clean signed-out hero card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: ripple.twitchAccent.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: ripple.twitchAccent,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const _TwitchGlyphIcon(size: 22, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.twitchCardTitle,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.twitchCardDesc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                onPressed: _signingIn ? null : _startOAuthLogin,
                style: EchoChatSizing.rowButtonStyle(
                  backgroundColor: ripple.twitchAccent,
                  foregroundColor: Colors.white,
                ),
                icon: _signingIn
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const _TwitchGlyphIcon(size: 15, color: Colors.white),
                label: Text(
                  _signingIn ? l10n.signingIn : l10n.signInWithTwitch,
                ),
              ),
              if (_signingIn) ...<Widget>[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    // ignore: unawaited_futures
                    ref.read(twitchAuthServiceProvider).cancelPendingLogin();
                    setState(() {
                      _signingIn = false;
                      _authMessage = l10n.loginCancelled;
                    });
                  },
                  style: EchoChatSizing.rowButtonStyle(),
                  child: Text(l10n.cancel),
                ),
              ],
            ],
          ),
        ),
        if (_authMessage != null) ...<Widget>[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _authMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _authError ? scheme.error : scheme.primary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        // Collapsible Advanced area (Client ID override + manual token paste)
        ListTile(
          shape: EchoChatSizing.tileShape(),
          contentPadding: EchoChatSizing.tilePadding,
          dense: true,
          tileColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
          leading: Icon(
            Icons.code_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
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
            duration: ripple.motionFast,
            curve: ripple.motionCurve,
            child: const Icon(Icons.expand_more_rounded, size: 20),
          ),
          onTap: () => setState(() => _advancedExpanded = !_advancedExpanded),
        ),
        AnimatedSize(
          duration: ripple.motionNormal,
          curve: ripple.motionCurve,
          alignment: Alignment.topCenter,
          child: _advancedExpanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      EchoChatTextField(
                        controller: _clientIdCtrl,
                        label: l10n.twitchClientIdLabel,
                        hintText: l10n.twitchClientIdHint,
                        onChanged: notifier.setTwitchClientId,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Expanded(
                            child: EchoChatTextField(
                              controller: _manualTokenCtrl,
                              obscureText: true,
                              label: l10n.manualTokenLabel,
                              hintText: l10n.manualTokenHint,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _signingIn ? null : _applyManualToken,
                            style: EchoChatSizing.rowButtonStyle(
                              height: EchoChatSizing.inputHeight,
                              radius: EchoChatSizing.inputRadius,
                            ),
                            child: Text(l10n.useToken),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _sectionDivider(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Divider(
        height: 1,
        color: scheme.outlineVariant.withValues(alpha: 0.28),
      ),
    );
  }

  Widget _subtleTileDivider(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Divider(
        height: 1,
        color: scheme.outlineVariant.withValues(alpha: 0.22),
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
    this.contentPadding = const EdgeInsets.all(16),
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget child;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.1,
                        ),
                      ),
                      const SizedBox(height: 1),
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
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.28),
          ),
          Padding(padding: contentPadding, child: child),
        ],
      ),
    );
  }
}

class _SettingRowLabel extends StatelessWidget {
  const _SettingRowLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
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
    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: ripple.motionFast,
        curve: ripple.motionCurve,
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.22)
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? scheme.onSurface
                : scheme.outlineVariant.withValues(alpha: 0.45),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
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
    final ripple = context.echoChatTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: ripple.motionFast,
        curve: ripple.motionCurve,
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.onSurface : Colors.transparent,
            width: selected ? 2.2 : 0,
          ),
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
            : null,
      ),
    );
  }
}

/// Crisp vector Twitch Glitch emblem drawn with a minimal CustomPainter.
class _TwitchGlyphIcon extends StatelessWidget {
  const _TwitchGlyphIcon({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _TwitchGlyphPainter(color),
    );
  }
}

class _TwitchGlyphPainter extends CustomPainter {
  const _TwitchGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Outer Twitch bubble silhouette (24x24 normalized coordinates).
    final outer = Path()
      ..moveTo(w * 0.18, h * 0.06)
      ..lineTo(w * 0.94, h * 0.06)
      ..lineTo(w * 0.94, h * 0.62)
      ..lineTo(w * 0.72, h * 0.84)
      ..lineTo(w * 0.54, h * 0.84)
      ..lineTo(w * 0.36, h * 0.98)
      ..lineTo(w * 0.36, h * 0.84)
      ..lineTo(w * 0.10, h * 0.84)
      ..lineTo(w * 0.10, h * 0.22)
      ..close();

    final inner = Path()
      ..moveTo(w * 0.24, h * 0.16)
      ..lineTo(w * 0.84, h * 0.16)
      ..lineTo(w * 0.84, h * 0.57)
      ..lineTo(w * 0.68, h * 0.72)
      ..lineTo(w * 0.48, h * 0.72)
      ..lineTo(w * 0.36, h * 0.82)
      ..lineTo(w * 0.36, h * 0.72)
      ..lineTo(w * 0.24, h * 0.72)
      ..close();

    final frame = Path.combine(PathOperation.difference, outer, inner);
    canvas.drawPath(frame, paint);

    // Two vertical eyes inside the Glitch speech bubble.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.44, h * 0.28, w * 0.10, h * 0.26),
        Radius.circular(w * 0.03),
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.66, h * 0.28, w * 0.10, h * 0.26),
        Radius.circular(w * 0.03),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TwitchGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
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
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;

    return AnimatedScale(
      scale: selected ? 1.02 : 1.0,
      duration: ext.motionFast,
      curve: ext.motionCurve,
      child: ChoiceChip(
        label: AnimatedDefaultTextStyle(
          duration: ext.motionFast,
          curve: ext.motionCurve,
          style: TextStyle(
            fontFamily: EchoChatTheme.fontFamily,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
          child: Text(label),
        ),
        selected: selected,
        showCheckmark: true,
        checkmarkColor: scheme.onSecondaryContainer,
        selectedColor: scheme.secondaryContainer,
        backgroundColor: scheme.surfaceContainerLow,
        side: BorderSide(
          color: selected
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.35),
          width: selected ? 1.3 : 1.0,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onSelected(),
      ),
    );
  }
}
