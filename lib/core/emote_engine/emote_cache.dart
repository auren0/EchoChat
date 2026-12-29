import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import '../../chat/models/chat_message.dart';
import '../../chat/models/emote.dart';
import '../storage/disk_cache.dart';
import 'decoded_emote.dart';

/// Generous in-memory LRU cache of decoded [DecodedEmote] textures with:
/// - Disk-cache-first lookup before HTTP
/// - Deduplicated in-flight requests
/// - Bounded-concurrency background prefetching for incoming messages & channel sets
/// - Generous memory budget (3600 entries / 512 MB) favoring instant rendering
class EmoteCache {
  EmoteCache({
    this._diskCache,
    http.Client? httpClient,
    this.maxEntries = 3600,
    this.maxBytes = 512 * 1024 * 1024,
    this.maxPrefetchConcurrency = 8,
  }) : _httpClient = httpClient ?? http.Client();

  final DiskCache? _diskCache;
  final http.Client _httpClient;
  final int maxEntries;
  final int maxBytes;
  final int maxPrefetchConcurrency;

  final LinkedHashMap<String, DecodedEmote> _entries =
      LinkedHashMap<String, DecodedEmote>();
  final Map<String, Future<DecodedEmote?>> _inflight =
      <String, Future<DecodedEmote?>>{};

  final Queue<({String key, String url, int targetHeight})> _prefetchQueue =
      Queue<({String key, String url, int targetHeight})>();
  final Set<String> _prefetchQueuedKeys = <String>{};
  int _activePrefetches = 0;
  bool _disposed = false;

  int _totalBytes = 0;
  int _hits = 0;
  int _misses = 0;

  int get length => _entries.length;
  int get totalBytes => _totalBytes;
  int get hits => _hits;
  int get misses => _misses;
  int get inflightCount => _inflight.length;

  /// Picks the smallest sharp decode pixel height for the current display scale.
  static int recommendedTargetHeight({
    double logicalHeight = 28.0,
    double? devicePixelRatio,
  }) {
    final dpr =
        devicePixelRatio ??
        ui.PlatformDispatcher.instance.views.firstOrNull?.devicePixelRatio ??
        1.0;
    final scale = dpr <= 1.25 ? 1.0 : (dpr <= 2.25 ? 2.0 : 3.0);
    return (logicalHeight * scale).round().clamp(24, 96);
  }

  /// Synchronous lookup; touches LRU order on hit.
  DecodedEmote? getSync(String key) {
    final existing = _entries.remove(key);
    if (existing != null && !existing.isDisposed) {
      _entries[key] = existing;
      _hits++;
      return existing;
    }
    return null;
  }

  /// Directly inserts an already-decoded emote (e.g. tests or synthetic spike).
  void putDecoded(String key, DecodedEmote emote) {
    final old = _entries.remove(key);
    if (old != null) {
      _totalBytes -= old.approxBytes;
      old.markForDispose();
    }
    _entries[key] = emote;
    _totalBytes += emote.approxBytes;
    _evictIfNeeded();
  }

  /// Fetches (disk cache -> HTTP) and decodes an emote, deduplicating callers.
  Future<DecodedEmote?> load(
    String url, {
    String? cacheKey,
    int? targetHeight,
  }) {
    if (_disposed) return Future<DecodedEmote?>.value();
    final key = cacheKey ?? url;
    final cached = getSync(key);
    if (cached != null) return Future<DecodedEmote?>.value(cached);

    final pending = _inflight[key];
    if (pending != null) return pending;

    _misses++;
    final resolvedTarget =
        targetHeight ?? recommendedTargetHeight();
    final future = _fetchAndDecode(
      key: key,
      url: url,
      targetHeight: resolvedTarget,
    );
    _inflight[key] = future;
    future.whenComplete(() => _inflight.remove(key));
    return future;
  }

  /// Immediately kicks off deduplicated prefetching for all badges, emotes,
  /// and zero-width overlays in an incoming [ChatMessage] before it is flushed
  /// to the UI.
  void prefetchMessage(ChatMessage message, {double logicalHeight = 28.0}) {
    if (_disposed) return;
    final emoteTarget = recommendedTargetHeight(logicalHeight: logicalHeight);
    final badgeTarget = recommendedTargetHeight(logicalHeight: 18.0);

    for (final b in message.badges) {
      if (b.isSvgUrl ||
          _entries.containsKey(b.cacheKey) ||
          _inflight.containsKey(b.cacheKey)) {
        continue;
      }
      unawaited(load(b.url, cacheKey: b.cacheKey, targetHeight: badgeTarget));
    }
    for (final seg in message.segments) {
      if (seg is! EmoteSegment) continue;
      final e = seg.emote;
      if (!_entries.containsKey(e.cacheKey) &&
          !_inflight.containsKey(e.cacheKey)) {
        unawaited(load(e.url, cacheKey: e.cacheKey, targetHeight: emoteTarget));
      }
      for (final o in seg.overlays) {
        if (!_entries.containsKey(o.cacheKey) &&
            !_inflight.containsKey(o.cacheKey)) {
          unawaited(
            load(o.url, cacheKey: o.cacheKey, targetHeight: emoteTarget),
          );
        }
      }
    }
  }

  /// Background warm-prefetch for a batch of channel/global emotes with bounded
  /// concurrency so visible on-screen emotes always keep priority.
  void prefetchEmotes(
    Iterable<ChatEmote> emotes, {
    int limit = 40,
    double logicalHeight = 28.0,
  }) {
    if (_disposed) return;
    final target = recommendedTargetHeight(logicalHeight: logicalHeight);
    var count = 0;
    for (final e in emotes) {
      if (count >= limit) break;
      final key = e.cacheKey;
      if (_entries.containsKey(key) ||
          _inflight.containsKey(key) ||
          _prefetchQueuedKeys.contains(key)) {
        continue;
      }
      _prefetchQueuedKeys.add(key);
      _prefetchQueue.add((key: key, url: e.url, targetHeight: target));
      count++;
    }
    _pumpPrefetchQueue();
  }

  void _pumpPrefetchQueue() {
    while (!_disposed &&
        _activePrefetches < maxPrefetchConcurrency &&
        _prefetchQueue.isNotEmpty) {
      final job = _prefetchQueue.removeFirst();
      _prefetchQueuedKeys.remove(job.key);
      if (_entries.containsKey(job.key) || _inflight.containsKey(job.key)) {
        continue;
      }
      _activePrefetches++;
      load(job.url, cacheKey: job.key, targetHeight: job.targetHeight)
          .whenComplete(() {
            _activePrefetches--;
            _pumpPrefetchQueue();
          });
    }
  }

  Future<DecodedEmote?> _fetchAndDecode({
    required String key,
    required String url,
    required int targetHeight,
  }) async {
    try {
      // 1. Always check disk cache first (instant local hit across restarts).
      if (url.toLowerCase().endsWith('.svg')) {
        return null;
      }
      Uint8List? bytes = await _diskCache?.read(key);
      if (bytes == null) {
        final uri = Uri.tryParse(url);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          return null;
        }
        final resp = await _httpClient
            .get(uri)
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
        bytes = resp.bodyBytes;
        // Write to disk cache asynchronously without blocking decode.
        if (_diskCache != null) {
          unawaited(_diskCache.write(key, bytes));
        }
      }
      if (_disposed) return null;
      final decoded = await DecodedEmote.decodeBytes(
        key: key,
        bytes: bytes,
        targetHeight: targetHeight,
      );
      if (_disposed) {
        decoded.markForDispose();
        return null;
      }
      putDecoded(key, decoded);
      return decoded;
    } catch (_) {
      return null;
    }
  }

  void _evictIfNeeded() {
    while (_entries.length > maxEntries || _totalBytes > maxBytes) {
      if (_entries.isEmpty) break;
      final oldestKey = _entries.keys.first;
      final evicted = _entries.remove(oldestKey);
      if (evicted != null) {
        _totalBytes -= evicted.approxBytes;
        evicted.markForDispose();
      }
    }
  }

  void clear() {
    _prefetchQueue.clear();
    _prefetchQueuedKeys.clear();
    for (final e in _entries.values) {
      e.markForDispose();
    }
    _entries.clear();
    _totalBytes = 0;
  }

  void dispose() {
    _disposed = true;
    clear();
    _httpClient.close();
  }
}
