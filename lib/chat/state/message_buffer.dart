import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/badge.dart';
import '../models/chat_message.dart';

/// High-throughput bounded ring buffer for a single chat channel.
///
/// - O(1) append and O(1) reverse-indexed lookup for [ListView.builder].
/// - Coalesces bursts (100+ msg/s) into at most one UI notification per frame
///   (~16ms), eliminating rebuild storms.
/// - Supports pause-on-hover / scroll-up by freezing the visible tail index
///   while silently buffering new messages and tracking [unreadCount].
class MessageBuffer extends ChangeNotifier {
  MessageBuffer({
    this.capacity = 6000,
    this.flushInterval = const Duration(milliseconds: 16),
  }) : _ring = List<ChatMessage?>.filled(capacity, null);

  final int capacity;
  final Duration flushInterval;

  final List<ChatMessage?> _ring;
  int _totalAdded = 0; // Monotonically increasing write cursor.
  int _preloadWatermark = 0; // Indices below this were bulk-preloaded (skip entrance anim).

  // Compact 1-second sliding window (circular buffer of timestamps in ms) for
  // O(1) burst detection (> 15 msg/s disables per-message entrance animations).
  static const int _rateWindowCap = 32;
  final List<int> _recentArrivalMs = List<int>.filled(_rateWindowCap, 0);
  int _rateHead = 0;
  int _rateCount = 0;
  bool _highVelocityBurst = false;

  final List<ChatMessage> _pending = <ChatMessage>[];
  Timer? _flushTimer;

  bool _paused = false;
  int _frozenTotalAdded = 0;

  final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);
  bool _disposed = false;

  bool get isPaused => _paused;
  int get totalAdded => _totalAdded;
  int get preloadWatermark => _preloadWatermark;

  /// True when recent live ingestion exceeds ~15 messages/second.
  /// ChatView uses this to automatically skip per-message entrance animations
  /// so high-traffic streams and benchmarks stay locked at 60fps.
  bool get isHighVelocityBurst => _highVelocityBurst;

  /// Number of messages currently exposed to the chat list.
  int get visibleLength {
    final cursor = _paused ? _frozenTotalAdded : _totalAdded;
    final oldestAvailable = _totalAdded > capacity ? _totalAdded - capacity : 0;
    if (cursor <= oldestAvailable) return 0;
    return cursor - oldestAvailable;
  }

  /// Total messages currently retained in memory (including buffered while paused).
  int get storedLength => _totalAdded < capacity ? _totalAdded : capacity;

  /// Returns the current cursor (exclusive upper bound of visible absolute indices).
  int get visibleCursor => _paused ? _frozenTotalAdded : _totalAdded;

  /// Returns the message at [reverseIndex] where 0 is the newest visible message.
  ChatMessage? messageAtReverseIndex(int reverseIndex) {
    final cursor = _paused ? _frozenTotalAdded : _totalAdded;
    final absoluteIndex = cursor - 1 - reverseIndex;
    final oldestAvailable = _totalAdded > capacity ? _totalAdded - capacity : 0;
    if (absoluteIndex < oldestAvailable || absoluteIndex >= _totalAdded) {
      return null;
    }
    return _ring[absoluteIndex % capacity];
  }

  /// Returns recent messages authored by [username] (case-insensitive), newest first.
  List<ChatMessage> messagesByUser(String username, {int limit = 100}) {
    final lower = username.toLowerCase();
    final out = <ChatMessage>[];
    final oldest = _totalAdded > capacity ? _totalAdded - capacity : 0;
    for (var idx = _totalAdded - 1; idx >= oldest && out.length < limit; idx--) {
      final msg = _ring[idx % capacity];
      if (msg != null && msg.username.toLowerCase() == lower) {
        out.add(msg);
      }
    }
    return out;
  }

  /// Searches messages by text or username (case-insensitive), newest first.
  List<ChatMessage> searchMessages(String query, {int limit = 200}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <ChatMessage>[];
    final out = <ChatMessage>[];
    final oldest = _totalAdded > capacity ? _totalAdded - capacity : 0;
    for (var idx = _totalAdded - 1; idx >= oldest && out.length < limit; idx--) {
      final msg = _ring[idx % capacity];
      if (msg == null) continue;
      if (msg.rawText.toLowerCase().contains(q) ||
          msg.displayName.toLowerCase().contains(q) ||
          msg.username.toLowerCase().contains(q)) {
        out.add(msg);
      }
    }
    return out;
  }

  /// Immediately inserts a batch of messages (e.g. initial history / spike preload).
  void addAllImmediate(Iterable<ChatMessage> messages) {
    var added = 0;
    for (final m in messages) {
      _ring[_totalAdded % capacity] = m;
      _totalAdded++;
      added++;
    }
    _preloadWatermark = _totalAdded;
    if (added == 0 || _disposed) return;
    if (_paused) {
      unreadCount.value += added;
    } else {
      notifyListeners();
    }
  }

  /// Enqueues a single message for frame-coalesced insertion.
  void enqueue(ChatMessage message) {
    if (_disposed) return;
    _pending.add(message);
    _scheduleFlush();
  }

  /// Enqueues multiple messages for frame-coalesced insertion.
  void enqueueAll(Iterable<ChatMessage> messages) {
    if (_disposed) return;
    _pending.addAll(messages);
    if (_pending.isNotEmpty) _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_flushTimer != null) return;
    _flushTimer = Timer(flushInterval, _flush);
  }

  void _flush() {
    _flushTimer = null;
    if (_disposed || _pending.isEmpty) return;

    final count = _pending.length;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < count; i++) {
      _ring[_totalAdded % capacity] = _pending[i];
      _totalAdded++;
      _recentArrivalMs[_rateHead] = nowMs;
      _rateHead = (_rateHead + 1) % _rateWindowCap;
      if (_rateCount < _rateWindowCap) _rateCount++;
    }
    _pending.clear();
    _updateBurstFlag(nowMs);

    if (_paused) {
      // Keep frozen window within the ring buffer if huge bursts wrap around.
      final oldestAvailable = _totalAdded > capacity
          ? _totalAdded - capacity
          : 0;
      if (_frozenTotalAdded < oldestAvailable) {
        _frozenTotalAdded = oldestAvailable;
      }
      unreadCount.value = _totalAdded - _frozenTotalAdded;
    } else {
      notifyListeners();
    }
  }

  void setPaused(bool paused) {
    if (_paused == paused || _disposed) return;
    _paused = paused;
    if (paused) {
      _frozenTotalAdded = _totalAdded;
      unreadCount.value = 0;
    } else {
      _flush();
      unreadCount.value = 0;
      notifyListeners();
    }
  }

  /// Marks a single message ID as deleted (Twitch CLEARMSG).
  void markDeletedById(String messageId) {
    final oldest = _totalAdded > capacity ? _totalAdded - capacity : 0;
    var changed = false;
    for (var idx = _totalAdded - 1; idx >= oldest; idx--) {
      final slot = idx % capacity;
      final msg = _ring[slot];
      if (msg != null &&
          msg.id == messageId &&
          msg.effectiveRemovalKind == MessageRemovalKind.none) {
        _ring[slot] = msg.copyWith(
          isDeleted: true,
          removalKind: MessageRemovalKind.deleted,
        );
        changed = true;
        break;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  /// Marks messages by a user as cleared (Twitch CLEARCHAT timeout/ban).
  void markDeletedByUser(String username, {int? timeoutDurationSeconds}) {
    final lower = username.toLowerCase();
    final oldest = _totalAdded > capacity ? _totalAdded - capacity : 0;
    final kind = timeoutDurationSeconds != null
        ? MessageRemovalKind.timedOut
        : MessageRemovalKind.banned;
    var changed = false;
    for (var idx = _totalAdded - 1; idx >= oldest; idx--) {
      final slot = idx % capacity;
      final msg = _ring[slot];
      if (msg != null &&
          msg.username.toLowerCase() == lower &&
          msg.effectiveRemovalKind == MessageRemovalKind.none) {
        _ring[slot] = msg.copyWith(
          isDeleted: true,
          removalKind: kind,
          timeoutDurationSeconds: timeoutDurationSeconds,
        );
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  /// Re-resolves badges on recent messages once badge sets finish loading so
  /// messages received right after joining a channel display badges too.
  void rehydrateBadges(
    List<ChatBadge> Function(ChatMessage message) resolveBadges, {
    int maxRecent = 250,
  }) {
    if (_disposed || _totalAdded == 0) return;
    final oldest = _totalAdded > capacity ? _totalAdded - capacity : 0;
    final start = (_totalAdded - maxRecent) > oldest
        ? (_totalAdded - maxRecent)
        : oldest;
    var changed = false;
    for (var idx = _totalAdded - 1; idx >= start; idx--) {
      final slot = idx % capacity;
      final msg = _ring[slot];
      if (msg == null || msg.isSystem) continue;
      if (msg.rawBadgeRefs.isEmpty && msg.userId.isEmpty) continue;
      final next = resolveBadges(msg);
      if (!_sameBadges(msg.badges, next)) {
        _ring[slot] = msg.copyWith(badges: next);
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  static bool _sameBadges(List<ChatBadge> a, List<ChatBadge> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].key != b[i].key ||
          a[i].url != b[i].url ||
          a[i].title != b[i].title ||
          a[i].description != b[i].description) {
        return false;
      }
    }
    return true;
  }

  void _updateBurstFlag(int nowMs) {
    final cutoff = nowMs - 1000;
    var recent = 0;
    for (var i = 0; i < _rateCount; i++) {
      if (_recentArrivalMs[i] >= cutoff) recent++;
    }
    _highVelocityBurst = recent > 15;
  }

  void clearAll() {
    _pending.clear();
    _ring.fillRange(0, capacity, null);
    _totalAdded = 0;
    _preloadWatermark = 0;
    _frozenTotalAdded = 0;
    _rateHead = 0;
    _rateCount = 0;
    _highVelocityBurst = false;
    unreadCount.value = 0;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    _flushTimer = null;
    unreadCount.dispose();
    super.dispose();
  }
}
