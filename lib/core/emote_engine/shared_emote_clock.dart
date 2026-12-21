import 'package:flutter/scheduler.dart';

typedef EmoteTickListener = void Function(int elapsedMs);

/// Single shared animation clock driving all currently visible animated emotes.
///
/// Uses one [Ticker] that runs ONLY while at least one listener is attached.
/// Off-screen emotes detach from the render tree and remove themselves, so
/// hidden rows consume zero CPU or GPU work.
class SharedEmoteClock {
  SharedEmoteClock();

  final Set<EmoteTickListener> _listeners = <EmoteTickListener>{};
  final List<EmoteTickListener> _pendingAdd = <EmoteTickListener>[];
  final List<EmoteTickListener> _pendingRemove = <EmoteTickListener>[];

  Ticker? _ticker;
  int _elapsedMs = 0;
  int _accumulatedMs = 0;
  bool _notifying = false;
  bool _disposed = false;

  int get elapsedMs => _elapsedMs;
  int get activeListenerCount => _listeners.length;
  bool get isTicking => _ticker?.isActive ?? false;

  void addListener(EmoteTickListener listener) {
    if (_disposed) return;
    if (_notifying) {
      _pendingRemove.remove(listener);
      _pendingAdd.add(listener);
      return;
    }
    if (_listeners.add(listener) && _listeners.length == 1) {
      _startTicker();
    }
  }

  void removeListener(EmoteTickListener listener) {
    if (_disposed) return;
    if (_notifying) {
      _pendingAdd.remove(listener);
      _pendingRemove.add(listener);
      return;
    }
    if (_listeners.remove(listener) && _listeners.isEmpty) {
      _stopTicker();
    }
  }

  void _startTicker() {
    if (_disposed) return;
    _ticker ??= Ticker(_onTick, debugLabel: 'SharedEmoteClock');
    if (!_ticker!.isActive) {
      _ticker!.start();
    }
  }

  void _stopTicker() {
    if (_ticker != null && _ticker!.isActive) {
      _accumulatedMs = _elapsedMs;
      _ticker!.stop();
    }
  }

  void _onTick(Duration elapsed) {
    _elapsedMs = _accumulatedMs + elapsed.inMilliseconds;
    _notifying = true;
    for (final listener in _listeners) {
      listener(_elapsedMs);
    }
    _notifying = false;

    if (_pendingAdd.isNotEmpty) {
      _listeners.addAll(_pendingAdd);
      _pendingAdd.clear();
    }
    if (_pendingRemove.isNotEmpty) {
      _listeners.removeAll(_pendingRemove);
      _pendingRemove.clear();
    }
    if (_listeners.isEmpty) {
      _stopTicker();
    }
  }

  void dispose() {
    _disposed = true;
    _listeners.clear();
    _pendingAdd.clear();
    _pendingRemove.clear();
    _ticker?.dispose();
    _ticker = null;
  }
}
