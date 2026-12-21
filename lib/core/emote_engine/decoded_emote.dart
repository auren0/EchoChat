import 'dart:typed_data';
import 'dart:ui' as ui;

/// Single decoded animation frame stored as a GPU-ready [ui.Image].
class EmoteFrame {
  const EmoteFrame({required this.image, required this.durationMs});

  final ui.Image image;
  final int durationMs;
}

/// Decoded static or animated emote (WebP, GIF, PNG) shared across all rows.
///
/// Uses reference counting so LRU eviction never disposes a [ui.Image] that
/// is still attached to a visible [RenderAnimatedEmote].
class DecodedEmote {
  DecodedEmote({
    required this.key,
    required this.frames,
    required this.width,
    required this.height,
  }) : cumulativeMs = _buildCumulative(frames),
       totalDurationMs = _sumDuration(frames);

  final String key;
  final List<EmoteFrame> frames;
  final List<int> cumulativeMs;
  final int totalDurationMs;
  final int width;
  final int height;

  int _refCount = 0;
  bool _pendingDispose = false;
  bool _disposed = false;

  bool get isAnimated => frames.length > 1 && totalDurationMs > 0;
  bool get isDisposed => _disposed;
  double get aspectRatio => height > 0 ? width / height : 1.0;
  int get approxBytes => frames.length * width * height * 4;

  static List<int> _buildCumulative(List<EmoteFrame> frames) {
    final result = List<int>.filled(frames.length, 0);
    var acc = 0;
    for (var i = 0; i < frames.length; i++) {
      acc += frames[i].durationMs;
      result[i] = acc;
    }
    return result;
  }

  static int _sumDuration(List<EmoteFrame> frames) {
    var acc = 0;
    for (final f in frames) {
      acc += f.durationMs;
    }
    return acc;
  }

  /// Binary search for the active frame index at [elapsedMs].
  int frameIndexAt(int elapsedMs) {
    if (!isAnimated) return 0;
    final t = elapsedMs % totalDurationMs;
    var lo = 0;
    var hi = cumulativeMs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cumulativeMs[mid] <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  ui.Image frameAt(int elapsedMs) => frames[frameIndexAt(elapsedMs)].image;

  void retain() {
    _refCount++;
  }

  void release() {
    if (_refCount > 0) _refCount--;
    if (_refCount == 0 && _pendingDispose && !_disposed) {
      _disposeNow();
    }
  }

  void markForDispose() {
    if (_disposed) return;
    if (_refCount <= 0) {
      _disposeNow();
    } else {
      _pendingDispose = true;
    }
  }

  void _disposeNow() {
    if (_disposed) return;
    _disposed = true;
    for (final frame in frames) {
      frame.image.dispose();
    }
  }

  /// Decodes raw WebP/GIF/PNG bytes into GPU-backed [ui.Image] frames.
  static Future<DecodedEmote> decodeBytes({
    required String key,
    required Uint8List bytes,
    int? targetHeight,
  }) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetHeight: targetHeight,
    );
    try {
      final count = codec.frameCount.clamp(1, 300);
      final frames = <EmoteFrame>[];
      var width = 28;
      var height = 28;
      for (var i = 0; i < count; i++) {
        final info = await codec.getNextFrame();
        if (i == 0) {
          width = info.image.width;
          height = info.image.height;
        }
        var ms = info.duration.inMilliseconds;
        // Standard browser/Chatterino clamp for 0ms/10ms GIF/WebP frames.
        if (ms < 20) ms = 100;
        frames.add(EmoteFrame(image: info.image, durationMs: ms));
      }
      return DecodedEmote(
        key: key,
        frames: frames,
        width: width,
        height: height,
      );
    } finally {
      codec.dispose();
    }
  }
}
