import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/decoded_emote.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/storage/app_storage.dart';
import '../../theme/echochat_theme.dart';
import '../irc/irc_parser.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';
import '../screens/home_screen.dart';
import '../state/echochat_providers.dart';
import '../state/message_buffer.dart';
import '../widgets/chat_view.dart';
import '../widgets/emote_hover_preview.dart';
import 'synthetic_gif.dart';

/// Phase 0 spike benchmark:
/// - 5,500+ messages with inline animated GIF emotes driven by ONE shared ticker
/// - 100 msg/s continuous ingestion through the IRCv3 parser
/// - Live frame-time HUD (build/raster p50, p95, max, active ticker listeners)
class SpikeBenchmarkScreen extends StatefulWidget {
  const SpikeBenchmarkScreen({
    super.key,
    this.autoStartStream = true,
    this.profileBenchOutputPath,
    this.hoverActive = false,
  });

  final bool autoStartStream;
  final String? profileBenchOutputPath;
  final bool hoverActive;

  @override
  State<SpikeBenchmarkScreen> createState() => _SpikeBenchmarkScreenState();
}

class _SpikeBenchmarkScreenState extends State<SpikeBenchmarkScreen> {
  final SharedEmoteClock _clock = SharedEmoteClock();
  final EmoteCache _cache = EmoteCache();
  final MessageBuffer _buffer = MessageBuffer();
  final List<ChatEmote> _emotes = <ChatEmote>[];
  final EmoteHoverPreviewController _benchHoverPreview =
      EmoteHoverPreviewController();

  Timer? _streamTimer;
  Timer? _hudTimer;
  bool _streaming = false;
  bool _ready = false;
  int _msgCounter = 0;

  // Frame timings ring buffer (last 180 frames ~ 3s at 60fps).
  final List<double> _buildMs = <double>[];
  final List<double> _rasterMs = <double>[];
  double _ircMsgsPerSec = 0;

  static const List<String> _sampleWords = <String>[
    'OMEGALUL',
    'lets',
    'gooo',
    'that',
    'play',
    'was',
    'insane',
    'actual',
    'god',
    'gamer',
    'chat',
    'moving',
    'so',
    'fast',
    'flutter',
    'smooth',
    '60fps',
    'ripple',
  ];

  static const String _sampleIrcLine =
      '@badge-info=subscriber/24;badges=subscriber/24,vip/1;color=#7C5CFF;'
      'display-name=EchoChatTester;emotes=25:0-4/425618:18-20;first-msg=0;'
      'id=11111111-2222-3333-4444-555555555555;mod=0;room-id=12345;'
      'subscriber=1;tmi-sent-ts=1700000000000;user-id=987654 '
      ':rippletester!rippletester@rippletester.tmi.twitch.tv PRIVMSG #forsen '
      ':Kappa hello world LUL this is a benchmark message!';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    // ignore: unawaited_futures
    _initSpike();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      _buildMs.add(t.buildDuration.inMicroseconds / 1000.0);
      _rasterMs.add(t.rasterDuration.inMicroseconds / 1000.0);
    }
    while (_buildMs.length > 180) {
      _buildMs.removeAt(0);
    }
    while (_rasterMs.length > 180) {
      _rasterMs.removeAt(0);
    }
  }

  Future<void> _initSpike() async {
    // 1. Measure pure-Dart IRCv3 parser throughput on 20,000 lines.
    final sw = Stopwatch()..start();
    for (var i = 0; i < 20000; i++) {
      final parsed = IrcParser.parseLine(_sampleIrcLine);
      if (parsed != null) {
        IrcParser.parseEmotesTag(parsed.tags['emotes']);
        IrcParser.parseBadgesTag(parsed.tags['badges']);
      }
    }
    sw.stop();
    _ircMsgsPerSec = 20000 / (sw.elapsedMicroseconds / 1e6);

    // 2. Decode 8 distinct real multi-frame animated GIFs into EmoteCache.
    const palettes = <List<int>>[
      <int>[0x91, 0x46, 0xFF, 0xFF, 0x5E, 0x7E, 0xFF, 0xB7, 0x03, 0x4C, 0xC9, 0xF0],
      <int>[0x53, 0xFC, 0x18, 0x10, 0x11, 0x16, 0x80, 0xED, 0x99, 0xFF, 0xFF, 0xFF],
      <int>[0xFF, 0x6B, 0x6B, 0xFF, 0xD9, 0x3D, 0x6B, 0xCB, 0x77, 0x4D, 0x96, 0xFF],
      <int>[0xC7, 0x7D, 0xFF, 0x7B, 0x2C, 0xBF, 0xE0, 0xAA, 0xFF, 0x24, 0x00, 0x46],
      <int>[0x00, 0xBB, 0xF9, 0x00, 0xF5, 0xD4, 0xFE, 0xE4, 0x40, 0xF1, 0x5B, 0xB5],
      <int>[0xFF, 0x9F, 0x1C, 0xFF, 0xBF, 0x69, 0xFF, 0xFF, 0xFF, 0x2E, 0xC4, 0xB6],
      <int>[0xEF, 0x47, 0x6F, 0xFF, 0xD1, 0x66, 0x06, 0xD6, 0xA0, 0x11, 0x8A, 0xB2],
      <int>[0xA8, 0xDA, 0xDC, 0x45, 0x7B, 0x9D, 0xE6, 0x39, 0x46, 0xF1, 0xFA, 0xEE],
    ];
    const codes = <String>[
      'catJAM',
      'KEKW',
      'Pepega',
      'POGGERS',
      'monkaS',
      'Clap',
      'Sadge',
      'WAYTOODANK',
    ];

    for (var i = 0; i < codes.length; i++) {
      final bytes = generateAnimatedGif(
        frames: 6 + (i % 4),
        delayCs: 6 + (i % 4) * 2,
        paletteRgb: palettes[i],
      );
      final emote = ChatEmote(
        id: 'spike_$i',
        code: codes[i],
        url: 'memory://spike_$i',
        provider: EmoteProvider.sevenTv,
        animated: true,
      );
      final decoded = await DecodedEmote.decodeBytes(
        key: emote.cacheKey,
        bytes: bytes,
      );
      _cache.putDecoded(emote.cacheKey, decoded);
      _emotes.add(emote);
    }

    // 3. Preload 5,500 messages.
    final preload = List<ChatMessage>.generate(
      5500,
      _buildSyntheticMessage,
      growable: false,
    );
    _msgCounter = 5500;
    _buffer.addAllImmediate(preload);

    if (!mounted) return;
    setState(() => _ready = true);

    if (widget.hoverActive && _emotes.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _emotes.isEmpty) return;
        _benchHoverPreview.handleHover(
          context: context,
          globalPosition: const Offset(420, 360),
          target: EmoteHoverItem(_emotes.first),
          emoteCache: _cache,
          emoteClock: _clock,
          enabled: true,
          size: EmotePreviewSize.medium,
          delay: EmotePreviewDelay.instant,
        );
      });
    }

    if (widget.autoStartStream) {
      _toggleStream(true);
    }
    _hudTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
    if (widget.profileBenchOutputPath != null) {
      // Collect 4 seconds of live 100 msg/s profile timings, write summary, and exit.
      Future<void>.delayed(const Duration(seconds: 4), () async {
        final b50 = _percentile(_buildMs, 0.50);
        final b95 = _percentile(_buildMs, 0.95);
        final b99 = _percentile(_buildMs, 0.99);
        final r50 = _percentile(_rasterMs, 0.50);
        final r95 = _percentile(_rasterMs, 0.95);
        final r99 = _percentile(_rasterMs, 0.99);
        final rssMb = ProcessInfo.currentRss / (1024 * 1024);
        final report = StringBuffer()
          ..writeln('frames=${_buildMs.length}')
          ..writeln('messages_stored=${_buffer.storedLength}')
          ..writeln('messages_total=${_buffer.totalAdded}')
          ..writeln('active_listeners=${_clock.activeListenerCount}')
          ..writeln('decoded_emotes=${_cache.length}')
          ..writeln('rss_mb=${rssMb.toStringAsFixed(1)}')
          ..writeln('irc_msgs_per_sec=${_ircMsgsPerSec.toStringAsFixed(0)}')
          ..writeln(
            'build_ms=p50:${b50.toStringAsFixed(2)},p95:${b95.toStringAsFixed(2)},p99:${b99.toStringAsFixed(2)}',
          )
          ..writeln(
            'raster_ms=p50:${r50.toStringAsFixed(2)},p95:${r95.toStringAsFixed(2)},p99:${r99.toStringAsFixed(2)}',
          );
        await File(widget.profileBenchOutputPath!).writeAsString(report.toString());
        exit(0);
      });
    }
  }

  ChatMessage _buildSyntheticMessage(int id) {
    final rng = math.Random(id * 2654435761);
    final segments = <MessageSegment>[];
    final wordCount = 4 + rng.nextInt(8);
    for (var i = 0; i < wordCount; i++) {
      if (i % 3 == 1 && _emotes.isNotEmpty) {
        segments.add(EmoteSegment(emote: _emotes[rng.nextInt(_emotes.length)]));
        segments.add(const TextSegment(' '));
      } else {
        segments.add(
          TextSegment('${_sampleWords[rng.nextInt(_sampleWords.length)]} '),
        );
      }
    }
    return ChatMessage(
      id: 'spike_msg_$id',
      platform: ChatPlatform.twitch,
      channel: 'benchmark',
      userId: '${1000 + (id % 500)}',
      username: 'chatter_${id % 500}',
      displayName: 'Chatter_${id % 500}',
      rawText: 'benchmark #$id',
      segments: segments,
      timestamp: DateTime.now(),
    );
  }

  void _toggleStream(bool enable) {
    _streamTimer?.cancel();
    _streamTimer = null;
    _streaming = enable;
    if (enable) {
      // 100 msg/s = 2 messages every 20ms, parsed through real IrcParser.
      _streamTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        for (var i = 0; i < 2; i++) {
          IrcParser.parseLine(_sampleIrcLine);
          _buffer.enqueue(_buildSyntheticMessage(_msgCounter++));
        }
      });
    }
    if (mounted) setState(() {});
  }

  static double _percentile(List<double> values, double p) {
    if (values.isEmpty) return 0;
    final sorted = List<double>.of(values)..sort();
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  @override
  void dispose() {
    _benchHoverPreview.dispose();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _streamTimer?.cancel();
    _hudTimer?.cancel();
    _buffer.dispose();
    _cache.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b50 = _percentile(_buildMs, 0.50);
    final b95 = _percentile(_buildMs, 0.95);
    final r50 = _percentile(_rasterMs, 0.50);
    final r95 = _percentile(_rasterMs, 0.95);

    return Scaffold(
      appBar: AppBar(
        title: const Text('EchoChat — Phase 0 Benchmark Spike'),
        actions: <Widget>[
          FilledButton.tonalIcon(
            onPressed: _ready ? () => _toggleStream(!_streaming) : null,
            style: EchoChatSizing.rowButtonStyle(
              height: EchoChatSizing.compactHeight,
              radius: EchoChatSizing.compactRadius,
            ),
            icon: _streaming
                ? const Icon(FluentIcons.pause_20_filled, size: 20)
                : const Icon(FluentIcons.play_20_filled, size: 20),
            label: Text(_streaming ? 'Pause 100 msg/s' : 'Start 100 msg/s'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: scheme.surfaceContainerHigh,
            child: Wrap(
              spacing: 16,
              runSpacing: 6,
              children: <Widget>[
                _metric('Messages', '${_buffer.storedLength} (${_buffer.totalAdded} total)'),
                _metric('Active Emote Listeners', '${_clock.activeListenerCount} (1 shared ticker)'),
                _metric('Decoded Cache', '${_cache.length} emotes / ${(_cache.totalBytes / 1024).toStringAsFixed(0)} KB'),
                _metric('Build p50/p95', '${b50.toStringAsFixed(2)} / ${b95.toStringAsFixed(2)} ms'),
                _metric('Raster p50/p95', '${r50.toStringAsFixed(2)} / ${r95.toStringAsFixed(2)} ms'),
                _metric('RAM', '${(ProcessInfo.currentRss / (1024 * 1024)).toStringAsFixed(1)} MB'),
                _metric('IRC Parser', '${(_ircMsgsPerSec / 1000).toStringAsFixed(1)}k msg/s'),
              ],
            ),
          ),
          Expanded(
            child: _ready
                ? ChatView(
                    buffer: _buffer,
                    emoteCache: _cache,
                    emoteClock: _clock,
                    pauseMode: widget.hoverActive
                        ? ChatPauseMode.onlyWhenScrolledUp
                        : ChatPauseMode.onHover,
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Profile benchmark harness that mounts the full [HomeScreen] (tab bar,
/// channel header, chat view, input bar, and optional chatter list panel)
/// with 5,500 preloaded messages, 8 animated GIF emotes, 500 recent chatters,
/// and 100 msg/s continuous ingestion through [IrcParser] + [RecentChattersIndex].
class HomeBenchmarkScreen extends StatefulWidget {
  const HomeBenchmarkScreen({
    super.key,
    required this.profileBenchOutputPath,
    this.openChatterPanel = false,
  });

  final String profileBenchOutputPath;
  final bool openChatterPanel;

  @override
  State<HomeBenchmarkScreen> createState() => _HomeBenchmarkScreenState();
}

class _HomeBenchmarkScreenState extends State<HomeBenchmarkScreen> {
  final SharedEmoteClock _clock = SharedEmoteClock();
  final EmoteCache _cache = EmoteCache();
  final MessageBuffer _buffer = MessageBuffer();
  late final ChannelTabSession _tab;
  final List<ChatEmote> _emotes = <ChatEmote>[];

  Timer? _streamTimer;
  bool _ready = false;
  int _msgCounter = 0;

  final List<double> _buildMs = <double>[];
  final List<double> _rasterMs = <double>[];

  static const String _sampleIrcLine =
      '@badge-info=subscriber/24;badges=subscriber/24,vip/1;color=#7C5CFF;'
      'display-name=EchoChatTester;emotes=25:0-4/425618:18-20;first-msg=0;'
      'id=11111111-2222-3333-4444-555555555555;mod=0;room-id=12345;'
      'subscriber=1;tmi-sent-ts=1700000000000;user-id=987654 '
      ':rippletester!rippletester@rippletester.tmi.twitch.tv PRIVMSG #benchmark '
      ':Kappa hello world LUL this is a benchmark message!';

  static const List<String> _sampleWords = <String>[
    'OMEGALUL',
    'lets',
    'gooo',
    'that',
    'play',
    'was',
    'insane',
    'actual',
    'god',
    'gamer',
    'chat',
    'moving',
    'so',
    'fast',
    'flutter',
    'smooth',
    '60fps',
    'echochat',
  ];

  @override
  void initState() {
    super.initState();
    _tab = ChannelTabSession(
      platform: ChatPlatform.twitch,
      channel: 'benchmark',
      buffer: _buffer,
    );
    // ignore: unawaited_futures
    _init();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      _buildMs.add(t.buildDuration.inMicroseconds / 1000.0);
      _rasterMs.add(t.rasterDuration.inMicroseconds / 1000.0);
    }
    while (_buildMs.length > 180) {
      _buildMs.removeAt(0);
    }
    while (_rasterMs.length > 180) {
      _rasterMs.removeAt(0);
    }
  }

  Future<void> _init() async {
    const palettes = <List<int>>[
      <int>[0x91, 0x46, 0xFF, 0xFF, 0x5E, 0x7E, 0xFF, 0xB7, 0x03, 0x4C, 0xC9, 0xF0],
      <int>[0x53, 0xFC, 0x18, 0x10, 0x11, 0x16, 0x80, 0xED, 0x99, 0xFF, 0xFF, 0xFF],
      <int>[0xFF, 0x6B, 0x6B, 0xFF, 0xD9, 0x3D, 0x6B, 0xCB, 0x77, 0x4D, 0x96, 0xFF],
      <int>[0xC7, 0x7D, 0xFF, 0x7B, 0x2C, 0xBF, 0xE0, 0xAA, 0xFF, 0x24, 0x00, 0x46],
      <int>[0x00, 0xBB, 0xF9, 0x00, 0xF5, 0xD4, 0xFE, 0xE4, 0x40, 0xF1, 0x5B, 0xB5],
      <int>[0xFF, 0x9F, 0x1C, 0xFF, 0xBF, 0x69, 0xFF, 0xFF, 0xFF, 0x2E, 0xC4, 0xB6],
      <int>[0xEF, 0x47, 0x6F, 0xFF, 0xD1, 0x66, 0x06, 0xD6, 0xA0, 0x11, 0x8A, 0xB2],
      <int>[0xA8, 0xDA, 0xDC, 0x45, 0x7B, 0x9D, 0xE6, 0x39, 0x46, 0xF1, 0xFA, 0xEE],
    ];
    for (var i = 0; i < palettes.length; i++) {
      final bytes = generateAnimatedGif(
        frames: 6 + (i % 4),
        delayCs: 6 + (i % 4) * 2,
        paletteRgb: palettes[i],
      );
      final emote = ChatEmote(
        id: 'home_bench_$i',
        code: 'Emote$i',
        url: 'memory://home_bench_$i',
        provider: EmoteProvider.sevenTv,
        animated: true,
      );
      final decoded = await DecodedEmote.decodeBytes(
        key: emote.cacheKey,
        bytes: bytes,
      );
      _cache.putDecoded(emote.cacheKey, decoded);
      _emotes.add(emote);
    }

    final preload = List<ChatMessage>.generate(
      5500,
      _buildSyntheticMessage,
      growable: false,
    );
    for (final m in preload.take(500)) {
      _tab.recentChatters.recordMessage(m, channelLogin: _tab.channel);
    }
    _msgCounter = 5500;
    _buffer.addAllImmediate(preload);

    if (!mounted) return;
    setState(() => _ready = true);

    // Stream 100 msg/s through IrcParser + RecentChattersIndex + MessageBuffer.
    _streamTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      for (var i = 0; i < 2; i++) {
        IrcParser.parseLine(_sampleIrcLine);
        final msg = _buildSyntheticMessage(_msgCounter++);
        _tab.recentChatters.recordMessage(msg, channelLogin: _tab.channel);
        _buffer.enqueue(msg);
      }
    });

    // 1s warmup, then collect 4s of settled 100 msg/s timings.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!mounted) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);

    await Future<void>.delayed(const Duration(seconds: 4));
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);

    final b50 = _SpikeBenchmarkScreenState._percentile(_buildMs, 0.50);
    final b95 = _SpikeBenchmarkScreenState._percentile(_buildMs, 0.95);
    final b99 = _SpikeBenchmarkScreenState._percentile(_buildMs, 0.99);
    final r50 = _SpikeBenchmarkScreenState._percentile(_rasterMs, 0.50);
    final r95 = _SpikeBenchmarkScreenState._percentile(_rasterMs, 0.95);
    final r99 = _SpikeBenchmarkScreenState._percentile(_rasterMs, 0.99);
    final rssMb = ProcessInfo.currentRss / (1024 * 1024);
    final report = StringBuffer()
      ..writeln('panel=${widget.openChatterPanel ? 'open' : 'closed'}')
      ..writeln('frames=${_buildMs.length}')
      ..writeln('messages_stored=${_buffer.storedLength}')
      ..writeln('messages_total=${_buffer.totalAdded}')
      ..writeln('active_listeners=${_clock.activeListenerCount}')
      ..writeln('recent_chatters=${_tab.recentChatters.length}')
      ..writeln('rss_mb=${rssMb.toStringAsFixed(1)}')
      ..writeln(
        'build_ms=p50:${b50.toStringAsFixed(2)},p95:${b95.toStringAsFixed(2)},p99:${b99.toStringAsFixed(2)}',
      )
      ..writeln(
        'raster_ms=p50:${r50.toStringAsFixed(2)},p95:${r95.toStringAsFixed(2)},p99:${r99.toStringAsFixed(2)}',
      );
    await File(widget.profileBenchOutputPath).writeAsString(report.toString());
    exit(0);
  }

  ChatMessage _buildSyntheticMessage(int id) {
    final rng = math.Random(id * 2654435761);
    final segments = <MessageSegment>[];
    final wordCount = 4 + rng.nextInt(8);
    for (var i = 0; i < wordCount; i++) {
      if (i % 3 == 1 && _emotes.isNotEmpty) {
        segments.add(EmoteSegment(emote: _emotes[rng.nextInt(_emotes.length)]));
        segments.add(const TextSegment(' '));
      } else {
        segments.add(
          TextSegment('${_sampleWords[rng.nextInt(_sampleWords.length)]} '),
        );
      }
    }
    return ChatMessage(
      id: 'home_msg_$id',
      platform: ChatPlatform.twitch,
      channel: 'benchmark',
      userId: '${1000 + (id % 500)}',
      username: 'chatter_${id % 500}',
      displayName: 'Chatter_${id % 500}',
      rawText: 'benchmark #$id',
      segments: segments,
      timestamp: DateTime.now(),
      isMod: id % 50 == 0,
    );
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _streamTimer?.cancel();
    _buffer.dispose();
    _cache.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return ProviderScope(
      overrides: <dynamic>[
        emoteCacheProvider.overrideWithValue(_cache),
        sharedEmoteClockProvider.overrideWithValue(_clock),
        settingsProvider.overrideWith(_BenchmarkSettingsNotifier.new),
        chatSessionProvider.overrideWith(() => _BenchmarkSessionNotifier(_tab)),
      ].cast(),
      child: HomeScreen(initialChatterListOpen: widget.openChatterPanel),
    );
  }
}

class _BenchmarkSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _BenchmarkSessionNotifier extends ChatSessionNotifier {
  _BenchmarkSessionNotifier(this._tab);

  final ChannelTabSession _tab;

  @override
  ChatSessionState build() =>
      ChatSessionState(tabs: <ChannelTabSession>[_tab]);
}
