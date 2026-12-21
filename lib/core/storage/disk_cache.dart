import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Lightweight async disk cache for emotes and badges on Windows & Linux.
///
/// Performs a one-time migration from the legacy `ripple_emotes` cache
/// directory if the new `echochat_emotes` directory does not yet exist.
class DiskCache {
  DiskCache({
    Directory? directory,
    List<Directory>? legacyDirectories,
    this.maxFiles = 6000,
  }) : _dir = directory,
       _legacyDirs = legacyDirectories;

  Directory? _dir;
  final List<Directory>? _legacyDirs;
  final int maxFiles;
  Future<Directory>? _initFuture;
  bool _migrated = false;

  Future<Directory> _ensureDir() {
    final existing = _dir;
    if (existing != null && _migrated) return Future<Directory>.value(existing);
    return _initFuture ??= _resolveDir();
  }

  List<Directory> _defaultLegacyCandidates(Directory base) {
    final sep = Platform.pathSeparator;
    final candidates = <Directory>[
      Directory('${base.path}${sep}ripple_emotes'),
    ];
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        candidates.add(
          Directory('$localAppData\\dev.ripple\\ripple\\ripple_emotes'),
        );
      }
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        candidates.add(
          Directory('$appData\\dev.ripple\\ripple\\ripple_emotes'),
        );
      }
    } else if (Platform.isLinux) {
      final xdgCache = Platform.environment['XDG_CACHE_HOME'];
      if (xdgCache != null && xdgCache.isNotEmpty) {
        candidates.add(
          Directory('$xdgCache/dev.ripple.ripple/ripple_emotes'),
        );
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(
          Directory('$home/.cache/dev.ripple.ripple/ripple_emotes'),
        );
      }
      candidates.add(
        Directory('${base.parent.path}/dev.ripple.ripple/ripple_emotes'),
      );
    }
    return candidates;
  }

  Future<Directory> _resolveDir() async {
    final Directory dir;
    final Directory base;
    if (_dir != null) {
      dir = _dir!;
      base = dir.parent;
    } else {
      base = await getApplicationCacheDirectory();
      dir = Directory('${base.path}${Platform.pathSeparator}echochat_emotes');
    }

    final existedBefore = await dir.exists();
    if (!existedBefore) {
      await dir.create(recursive: true);
    }

    if (!_migrated) {
      _migrated = true;
      final isEmpty = !existedBefore || await dir.list().isEmpty;
      if (isEmpty) {
        final candidates = _legacyDirs ?? _defaultLegacyCandidates(base);
        for (final legacy in candidates) {
          try {
            if (legacy.path == dir.path || !await legacy.exists()) continue;
            await for (final entity in legacy.list(followLinks: false)) {
              if (entity is File) {
                final name = entity.uri.pathSegments.last;
                final dest = File('${dir.path}${Platform.pathSeparator}$name');
                if (!await dest.exists()) {
                  await entity.copy(dest.path);
                }
              }
            }
            break;
          } catch (_) {
            // Non-fatal: ignore unreadable legacy cache.
          }
        }
      }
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
