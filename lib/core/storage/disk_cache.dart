import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Lightweight async disk cache for emotes and badges on Windows & Linux.
class DiskCache {
  DiskCache({Directory? directory, this.maxFiles = 6000}) : _dir = directory;

  Directory? _dir;
  final int maxFiles;
  Future<Directory>? _initFuture;

  Future<Directory> _ensureDir() {
    final existing = _dir;
    if (existing != null) return Future<Directory>.value(existing);
    return _initFuture ??= _resolveDir();
  }

  Future<Directory> _resolveDir() async {
    final base = await getApplicationCacheDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}ripple_emotes');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _dir = dir;
    return dir;
  }

  String _fileName(String key) => sha1.convert(utf8.encode(key)).toString();

  Future<Uint8List?> read(String key) async {
    try {
      final dir = await _ensureDir();
      final file = File('${dir.path}${Platform.pathSeparator}${_fileName(key)}');
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, Uint8List bytes) async {
    try {
      final dir = await _ensureDir();
      final file = File('${dir.path}${Platform.pathSeparator}${_fileName(key)}');
      await file.writeAsBytes(bytes);
    } catch (_) {
      // Non-fatal: cache write errors should never interrupt chat rendering.
    }
  }
}
