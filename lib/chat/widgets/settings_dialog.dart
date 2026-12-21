import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/ripple_theme.dart';
import '../state/ripple_providers.dart';
import 'chat_message_row.dart';

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  late final TextEditingController _clientIdCtrl;
  final TextEditingController _manualTokenCtrl = TextEditingController();
  bool _signingIn = false;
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
    final clientId = _clientIdCtrl.text.trim();
    if (clientId.isEmpty) {
      setState(() {
        _authError = true;
        _authMessage =
            'Enter a Twitch Client ID (with redirect URI http://localhost:3000) or paste an OAuth token below.';
      });
      return;
    }
    ref.read(settingsProvider.notifier).setTwitchClientId(clientId);
    setState(() {
      _signingIn = true;
      _authError = false;
      _authMessage = 'Waiting for browser login on http://localhost:3000…';
    });
    try {
      final account = await ref
          .read(twitchAuthServiceProvider)
          .loginWithBrowser(clientId: clientId);
      await ref.read(settingsProvider.notifier).setAccount(account);
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _authError = false;
        _authMessage = 'Signed in as ${account.login}';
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
    final raw = _manualTokenCtrl.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _signingIn = true;
      _authError = false;
      _authMessage = 'Validating token…';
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
        _authMessage = 'Signed in as ${account.login}';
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

  void _addPresetModButton(
    AppSettings settings,
    PersistedModButton preset,
  ) {
    final next = <PersistedModButton>[...settings.modButtons, preset];
    ref.read(settingsProvider.notifier).setModButtons(next);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 660),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.tune_rounded, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.settingsTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  // 1. Twitch Account
                  _sectionHeader(context, 'Twitch Account'),
                  const SizedBox(height: 8),
                  if (settings.account != null)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: Text(
                            settings.account!.login[0].toUpperCase(),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        title: Text(
                          settings.account!.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Connected (ID: ${settings.account!.userId})',
                        ),
                        trailing: OutlinedButton.icon(
                          onPressed: notifier.signOut,
                          icon: const Icon(Icons.logout_rounded, size: 16),
                          label: const Text('Sign out'),
                        ),
                      ),
                    )
                  else
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            TextField(
                              controller: _clientIdCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Twitch Client ID (redirect: http://localhost:3000)',
                                hintText: 'Paste Client ID from dev.twitch.tv/console',
                              ),
                              onChanged: notifier.setTwitchClientId,
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: <Widget>[
                                FilledButton.icon(
                                  onPressed: _signingIn ? null : _startOAuthLogin,
                                  icon: _signingIn
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.login_rounded, size: 17),
                                  label: const Text('Login via Browser (:3000)'),
                                ),
                                if (_signingIn) ...<Widget>[
                                  const SizedBox(width: 8),
                                  TextButton(
                                    onPressed: () {
                                      // ignore: unawaited_futures
                                      ref
                                          .read(twitchAuthServiceProvider)
                                          .cancelPendingLogin();
                                      setState(() {
                                        _signingIn = false;
                                        _authMessage = 'Login cancelled.';
                                      });
                                    },
                                    child: const Text('Cancel'),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: TextField(
                                    controller: _manualTokenCtrl,
                                    obscureText: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Or paste OAuth access token directly',
                                      hintText: 'oauth:xxxxxxxx…',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: _signingIn ? null : _applyManualToken,
                                  child: const Text('Use Token'),
                                ),
                              ],
                            ),
                            if (_authMessage != null) ...<Widget>[
                              const SizedBox(height: 8),
                              Text(
                                _authMessage!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _authError
                                      ? scheme.error
                                      : scheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),

                  // 2. Appearance
                  _sectionHeader(context, l10n.sectionAppearance),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: <ButtonSegment<ThemeMode>>[
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text(l10n.themeSystem),
                        icon: const Icon(Icons.desktop_windows_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text(l10n.themeDark),
                        icon: const Icon(Icons.dark_mode_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text(l10n.themeLight),
                        icon: const Icon(Icons.light_mode_rounded, size: 16),
                      ),
                    ],
                    selected: <ThemeMode>{settings.themeMode},
                    onSelectionChanged: (s) => notifier.setThemeMode(s.first),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Text(
                        l10n.accentLabel,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Tooltip(
                        message: l10n.accentSystem,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: notifier.setUseSystemAccent,
                          child: Container(
                            height: 26,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color:
                                  (ref.watch(systemAccentColorProvider) ??
                                          RippleTheme.defaultSeed)
                                      .withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: settings.useSystemAccent
                                    ? scheme.onSurface
                                    : scheme.outlineVariant.withValues(
                                        alpha: 0.5,
                                      ),
                                width: settings.useSystemAccent ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color:
                                        ref.watch(systemAccentColorProvider) ??
                                        RippleTheme.defaultSeed,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  l10n.accentSystem,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      for (final color in _seedSwatches)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => notifier.setSeedColor(color),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: !settings.useSystemAccent &&
                                        settings.seedColorValue ==
                                            color.toARGB32()
                                    ? Border.all(
                                        color: scheme.onSurface,
                                        width: 2.2,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Text(
                        l10n.languageLabel,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      DropdownButtonHideUnderline(
                        child: Container(
                          height: RippleSizing.controlHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(
                              RippleSizing.controlRadius,
                            ),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: DropdownButton<String?>(
                            value: settings.localeCode,
                            borderRadius: BorderRadius.circular(12),
                            isDense: true,
                            items: <DropdownMenuItem<String?>>[
                              for (final opt in rippleLanguageOptions)
                                DropdownMenuItem<String?>(
                                  value: opt.code,
                                  child: Text(
                                    opt.code == null
                                        ? l10n.languageSystem
                                        : opt.nativeName,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                            ],
                            onChanged: notifier.setLocaleCode,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Text(
                        '${l10n.fontSizeLabel} (${settings.fontSize.toStringAsFixed(1)} pt)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
                  const SizedBox(height: 12),

                  // 3. Chat & Moderation
                  _sectionHeader(context, 'Chat & Moderation'),
                  SwitchListTile(
                    shape: RippleSizing.tileShape(),
                    contentPadding: RippleSizing.tilePadding,
                    title: const Text('Show timestamps'),
                    value: settings.showTimestamps,
                    onChanged: notifier.setShowTimestamps,
                  ),
                  SwitchListTile(
                    shape: RippleSizing.tileShape(),
                    contentPadding: RippleSizing.tilePadding,
                    title: const Text('Alternating row shading'),
                    value: settings.alternatingRows,
                    onChanged: notifier.setAlternatingRows,
                  ),
                  SwitchListTile(
                    shape: RippleSizing.tileShape(),
                    contentPadding: RippleSizing.tilePadding,
                    title: const Text('Pause chat on mouse hover'),
                    value: settings.pauseOnHover,
                    onChanged: notifier.setPauseOnHover,
                  ),
                  SwitchListTile(
                    shape: RippleSizing.tileShape(),
                    contentPadding: RippleSizing.tilePadding,
                    title: const Text('Show inline moderation buttons'),
                    subtitle: const Text(
                      'Quick delete / timeout / ban buttons next to each message',
                    ),
                    value: settings.showModButtons,
                    onChanged: notifier.setShowModButtons,
                  ),
                  if (settings.showModButtons) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (var i = 0; i < settings.modButtons.length; i++)
                          InputChip(
                            label: Text(settings.modButtons[i].label),
                            onDeleted: settings.modButtons.length > 1
                                ? () {
                                    final next = List<PersistedModButton>.of(
                                      settings.modButtons,
                                    )..removeAt(i);
                                    notifier.setModButtons(next);
                                  }
                                : null,
                          ),
                        for (final preset in const <PersistedModButton>[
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
                            avatar: const Icon(Icons.add_rounded, size: 15),
                            label: Text('+ ${preset.label}'),
                            onPressed: () =>
                                _addPresetModButton(settings, preset),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
