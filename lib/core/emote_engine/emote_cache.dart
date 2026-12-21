import 'dart:collection';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../storage/disk_cache.dart';
import 'decoded_emote.dart';

/// Generous in-memory LRU cache of decoded [DecodedEmote] textures with
/// deduplicated async network + disk-cache loading.
class EmoteCache {
  EmoteCache({
    this._diskCache,
    http.Client? httpClient,
    this.maxEntries = 1800,
    this.maxBytes = 256 * 1024 * 1024,
  }) : _httpClient = httpClient ?? http.Client();

  final DiskCache? _diskCache;
  final http.Client _httpClient;
  final int maxEntries;
  final int maxBytes;

  final LinkedHashMap<String, DecodedEmote> _entries =
      LinkedHashMap<String, DecodedEmote>();
  final Map<String, Future<DecodedEmote?>> _inflight =
      <String, Future<DecodedEmote?>>{};

  int _totalBytes = 0;
  int _hits = 0;
  int _misses = 0;

  int get length => _entries.length;
  int get totalBytes => _totalBytes;
  int get hits => _hits;
  int get misses => _misses;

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
    int targetHeight = 64,
  }) {
    final key = cacheKey ?? url;
    final cached = getSync(key);
    if (cached != null) return Future<DecodedEmote?>.value(cached);

    final pending = _inflight[key];
    if (pending != null) return pending;

    _misses++;
    final future = _fetchAndDecode(
      key: key,
      url: url,
      targetHeight: targetHeight,
    );
    _inflight[key] = future;
    future.whenComplete(() => _inflight.remove(key));
    return future;
  }

  Future<DecodedEmote?> _fetchAndDecode({
    required String key,
    required String url,
    required int targetHeight,
  }) async {
    try {
      Uint8List? bytes = await _diskCache?.read(key);
      if (bytes == null) {
        final uri = Uri.tryParse(url);
        if (uri == null || !uri.hasScheme) return null;
        final resp = await _httpClient
            .get(uri)
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
        bytes = resp.bodyBytes;
        // Write to disk cache asynchronously without blocking decode.
        if (_diskCache != null) {
          // ignore: unawaited_futures
          _diskCache.write(key, bytes);
        }
      }
      final decoded = await DecodedEmote.decodeBytes(
        key: key,
        bytes: bytes,
        targetHeight: targetHeight,
      );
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
    for (final e in _entries.values) {
      e.markForDispose();
    }
    _entries.clear();
    _totalBytes = 0;
  }

  void dispose() {
    clear();
    _httpClient.close();
  }
}
