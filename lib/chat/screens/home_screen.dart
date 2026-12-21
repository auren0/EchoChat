import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';
import '../spike/spike_benchmark_screen.dart';
import '../state/ripple_providers.dart';
import '../widgets/add_channel_dialog.dart';
import '../widgets/channel_tab_bar.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/chat_message_row.dart';
import '../widgets/chat_view.dart';
import '../widgets/emote_picker.dart';
import '../widgets/settings_dialog.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _showEmotePicker = false;

  // Hooks populated in Phase 2 (UserCard & Poll/Prediction banner).
  Widget? Function(ChannelTabSession tab)? pollBannerBuilder;
  void Function(BuildContext context, ChatMessage message, ChannelTabSession tab)?
  userCardOpener;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAddChannel() async {
    final result = await showDialog<AddChannelResult>(
      context: context,
      builder: (_) => const AddChannelDialog(),
    );
    if (result == null) return;
    ref
        .read(chatSessionProvider.notifier)
        .openChannel(result.channel, platform: result.platform);
  }

  Future<void> _openSettings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const SettingsDialog(),
    );
  }

  void _openBenchmark() {
    // ignore: unawaited_futures
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SpikeBenchmarkScreen(),
      ),
    );
  }

  Future<void> _handleModAction(
    ChatMessage message,
    ModActionButton action,
    ChannelTabSession tab,
  ) async {
    final account = ref.read(settingsProvider).account;
    if (account == null) {
      _showToast('Sign in to Twitch to run moderation actions.');
      return;
    }
    final broadcasterId =
        tab.roomId ??
        ref.read(emoteRegistryProvider).roomIdForChannel(tab.channel);
    if (broadcasterId == null || broadcasterId.isEmpty) {
      _showToast('Waiting for channel room ID…');
      return;
    }

    final helix = ref.read(twitchHelixServiceProvider);
    final ({bool ok, String message}) res;
    if (action.type == ModActionType.delete) {
      res = await helix.deleteMessage(
        account: account,
        broadcasterId: broadcasterId,
        messageId: message.id,
      );
      if (res.ok) tab.buffer.markDeletedById(message.id);
    } else {
      if (message.userId.isEmpty) {
        _showToast('Missing target user ID.');
        return;
      }
      res = await helix.banOrTimeoutUser(
        account: account,
        broadcasterId: broadcasterId,
        targetUserId: message.userId,
        durationSeconds: action.type == ModActionType.ban
            ? null
            : (action.durationSeconds ?? 600),
      );
      if (res.ok) tab.buffer.markDeletedByUser(message.username);
    }
    _showToast(res.message);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _insertEmote(ChatEmote emote) {
    final text = _inputCtrl.text;
    final prefix = text.isNotEmpty && !text.endsWith(' ') ? ' ' : '';
    final next = '$text$prefix${emote.code} ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(chatSessionProvider);
    final settings = ref.watch(settingsProvider);
    final emoteCache = ref.watch(emoteCacheProvider);
    final emoteClock = ref.watch(sharedEmoteClockProvider);
    final registry = ref.watch(emoteRegistryProvider);
    final activeTab = session.activeTab;

    final modButtons = settings.modButtons
        .map((b) => b.toButton())
        .toList(growable: false);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyT, control: true):
            _openAddChannel,
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
          if (activeTab != null) {
            ref
                .read(chatSessionProvider.notifier)
                .closeTab(session.activeIndex);
          }
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_showEmotePicker) setState(() => _showEmotePicker = false);
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: <Widget>[
              ChannelTabBar(
                tabs: session.tabs,
                activeIndex: session.activeIndex,
                twitchStatus: session.twitchStatus,
                loggedInUser: settings.account?.displayName,
                onSelectTab: (i) {
                  setState(() => _showEmotePicker = false);
                  ref.read(chatSessionProvider.notifier).selectTab(i);
                },
                onCloseTab: (i) =>
                    ref.read(chatSessionProvider.notifier).closeTab(i),
                onAddChannel: _openAddChannel,
                onToggleTheme: () {
                  final next = ref.read(themeModeProvider) == ThemeMode.dark
                      ? ThemeMode.light
                      : ThemeMode.dark;
                  ref.read(settingsProvider.notifier).setThemeMode(next);
                },
                onOpenSettings: _openSettings,
                onOpenBenchmark: _openBenchmark,
              ),
              Expanded(
                child: activeTab == null
                    ? _EmptyWelcome(
                        onAddChannel: _openAddChannel,
                        onOpenSettings: _openSettings,
                        onOpenBenchmark: _openBenchmark,
                      )
                    : Stack(
                        children: <Widget>[
                          Column(
                            children: <Widget>[
                              Expanded(
                                child: ChatView(
                                  key: ValueKey<String>(activeTab.id),
                                  buffer: activeTab.buffer,
                                  emoteCache: emoteCache,
                                  emoteClock: emoteClock,
                                  fontSize: settings.fontSize,
                                  showTimestamps: settings.showTimestamps,
                                  alternatingRows: settings.alternatingRows,
                                  pauseOnHover: settings.pauseOnHover,
                                  showModButtons: settings.showModButtons,
                                  modButtons: modButtons,
                                  onUserTap: (msg) =>
                                      userCardOpener?.call(
                                        context,
                                        msg,
                                        activeTab,
                                      ),
                                  onLinkTap: _openLink,
                                  onModAction: (msg, btn) =>
                                      _handleModAction(msg, btn, activeTab),
                                  onReplyTap: (msg) => ref
                                      .read(chatSessionProvider.notifier)
                                      .setReplyingTo(msg),
                                ),
                              ),
                              if (pollBannerBuilder?.call(activeTab)
                                  case final Widget banner)
                                banner,
                              ListenableBuilder(
                                listenable: registry,
                                builder: (context, _) {
                                  return ChatInputBar(
                                    controller: _inputCtrl,
                                    channelName: activeTab.channel,
                                    platform: activeTab.platform,
                                    isAuthenticated: settings.account != null,
                                    availableEmotes: registry
                                        .allEmotesForChannel(activeTab.channel),
                                    recentUsers: activeTab.recentUsers,
                                    emoteCache: emoteCache,
                                    emoteClock: emoteClock,
                                    replyingTo: session.replyingTo,
                                    onCancelReply: () => ref
                                        .read(chatSessionProvider.notifier)
                                        .setReplyingTo(null),
                                    onSend: (text) => ref
                                        .read(chatSessionProvider.notifier)
                                        .sendActiveMessage(text),
                                    onToggleEmotePicker: () => setState(
                                      () =>
                                          _showEmotePicker = !_showEmotePicker,
                                    ),
                                    onRequestSignIn: _openSettings,
                                  );
                                },
                              ),
                            ],
                          ),
                          // Floating Emote Picker popover
                          if (_showEmotePicker)
                            Positioned(
                              right: 12,
                              bottom: 62,
                              child: ListenableBuilder(
                                listenable: registry,
                                builder: (context, _) {
                                  return EmotePicker(
                                    channelEmotes: registry.channelEmotes(
                                      activeTab.channel,
                                    ),
                                    globalEmotes: registry.globalEmotes,
                                    personalEmotes: registry.selfPersonalEmotes,
                                    favorites: settings.favoriteEmotes.toSet(),
                                    emoteCache: emoteCache,
                                    emoteClock: emoteClock,
                                    onSelectEmote: _insertEmote,
                                    onToggleFavorite: (code) => ref
                                        .read(settingsProvider.notifier)
                                        .toggleFavoriteEmote(code),
                                    onClose: () =>
                                        setState(() => _showEmotePicker = false),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyWelcome extends StatelessWidget {
  const _EmptyWelcome({
    required this.onAddChannel,
    required this.onOpenSettings,
    required this.onOpenBenchmark,
  });

  final VoidCallback onAddChannel;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenBenchmark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[scheme.primary, scheme.tertiary],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.waves_rounded,
                    size: 30,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Welcome to Ripple',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'Native Twitch & Kick desktop chat with 7TV, BTTV, FFZ, and locked 60fps animated emotes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: onAddChannel,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Join a Channel (Ctrl+T)'),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: onOpenSettings,
                      icon: const Icon(Icons.login_rounded, size: 17),
                      label: const Text('Twitch Login'),
                    ),
                    TextButton.icon(
                      onPressed: onOpenBenchmark,
                      icon: const Icon(Icons.speed_rounded, size: 17),
                      label: const Text('60fps Spike'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
