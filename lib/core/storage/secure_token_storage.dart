import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Sensitive Twitch OAuth credentials stored outside plain settings JSON.
@immutable
class SecureTokens {
  const SecureTokens({
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
  });

  final String accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;

  Map<String, Object?> toJson() => <String, Object?>{
    'accessToken': accessToken,
    if (refreshToken != null && refreshToken!.isNotEmpty)
      'refreshToken': refreshToken,
    if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
  };

  static SecureTokens? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final access = (raw['accessToken'] as String?)?.trim();
    if (access == null || access.isEmpty) return null;
    final refresh = (raw['refreshToken'] as String?)?.trim();
    final expiresRaw = raw['expiresAt'] as String?;
    return SecureTokens(
      accessToken: access,
      refreshToken: (refresh == null || refresh.isEmpty) ? null : refresh,
      expiresAt: expiresRaw == null ? null : DateTime.tryParse(expiresRaw),
    );
  }
}

/// Desktop secure token storage for Windows (DPAPI per-user encryption via
/// `crypt32.dll`) and Linux (owner-only `0600` file in application support dir).
///
/// Guarantees:
/// - Serialized in-process access via an async mutex so concurrent reads/writes
///   never interleave or corrupt the token file.
/// - Atomic writes (write to temp file -> flush -> chmod 600 on Linux -> rename).
/// - Maintains a `.bak` mirror updated atomically alongside the main file and
///   falls back to `.bak` (self-healing the primary file) if the primary file
///   is missing or corrupted.
class SecureTokenStorage {
  SecureTokenStorage({
    this._file,
    this._onLog,
    bool? useDpapi,
  }) : _inMemory = false,
       _useDpapi = useDpapi ?? Platform.isWindows;

  /// In-memory storage backend for deterministic unit tests.
  SecureTokenStorage.memory({
    this._onLog,
  }) : _file = null,
       _inMemory = true,
       _useDpapi = false;

  File? _file;
  final bool _inMemory;
  final bool _useDpapi;
  final void Function(String event, String? details)? _onLog;

  /// Legacy sentinel key used when migrating v1 single-account files before
  /// the owning account ID is known.
  static const String legacyAccountKey = '__legacy__';

  final Map<String, SecureTokens> _memoryAccountTokens =
      <String, SecureTokens>{};

  Future<void> _mutex = Future<void>.value();
  int _tempSeq = 0;

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _mutex = _mutex.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File> _resolveFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _file = File('${dir.path}${Platform.pathSeparator}echochat_tokens.dat');
    return _file!;
  }

  File _backupFileFor(File mainFile) => File('${mainFile.path}.bak');

  Uint8List _encodeAccountMap(Map<String, SecureTokens> map) {
    final jsonMap = <String, Object?>{
      'v': 2,
      'accounts': <String, Object?>{
        for (final entry in map.entries) entry.key: entry.value.toJson(),
      },
    };
    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(jsonMap)));
    if (_useDpapi) {
      return _WindowsDpapi.protect(plainBytes) ?? plainBytes;
    }
    return plainBytes;
  }

  Map<String, SecureTokens>? _decodeAccountMap(Uint8List rawBytes) {
    if (rawBytes.isEmpty) return null;
    try {
      Uint8List plainBytes;
      if (_useDpapi) {
        final decrypted = _WindowsDpapi.unprotect(rawBytes);
        plainBytes = decrypted ?? rawBytes;
      } else {
        plainBytes = rawBytes;
      }
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) return null;

      // Version 2 multi-account envelope: {"v": 2, "accounts": {id: {...}}}
      final rawAccounts = decoded['accounts'];
      if (rawAccounts is Map<String, dynamic>) {
        final out = <String, SecureTokens>{};
        for (final entry in rawAccounts.entries) {
          final parsed = SecureTokens.fromJson(entry.value);
          if (parsed != null && entry.key.isNotEmpty) {
            out[entry.key] = parsed;
          }
        }
        return out;
      }

      // Version 1 legacy single-account payload: {"accessToken": ..., ...}
      final legacy = SecureTokens.fromJson(decoded);
      if (legacy != null) {
        return <String, SecureTokens>{legacyAccountKey: legacy};
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, SecureTokens>?> _tryReadAccountMapFile(File file) async {
    try {
      if (!await file.exists()) return null;
      final rawBytes = await file.readAsBytes();
      return _decodeAccountMap(rawBytes);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, SecureTokens>> _readMapUnlocked() async {
    if (_inMemory) {
      return Map<String, SecureTokens>.from(_memoryAccountTokens);
    }
    try {
      final file = await _resolveFile();
      final primary = await _tryReadAccountMapFile(file);
      if (primary != null) return primary;

      final primaryExisted = await file.exists();
      final bak = _backupFileFor(file);
      final backup = await _tryReadAccountMapFile(bak);
      if (backup != null) {
        _onLog?.call(
          'storage_fallback_bak',
          primaryExisted
              ? 'Primary token file was corrupt; recovered from .bak.'
              : 'Primary token file missing; recovered from .bak.',
        );
        // Self-heal primary file atomically from the recovered backup.
        try {
          final bytes = _encodeAccountMap(backup);
          await _atomicWriteBytes(file, bytes);
        } catch (_) {}
        return backup;
      }

      if (primaryExisted) {
        _onLog?.call(
          'storage_read_corrupt',
          'Primary token file unreadable and no valid .bak available.',
        );
      }
      return <String, SecureTokens>{};
    } catch (_) {
      return <String, SecureTokens>{};
    }
  }

  Future<void> _writeMapUnlocked(Map<String, SecureTokens> map) async {
    if (_inMemory) {
      _memoryAccountTokens
        ..clear()
        ..addAll(map);
      return;
    }
    if (map.isEmpty) {
      await _deleteFilesUnlocked();
      return;
    }
    try {
      final file = await _resolveFile();
      final bak = _backupFileFor(file);
      final encoded = _encodeAccountMap(map);

      // 1. Atomically replace primary file (previous .bak remains intact
      //    during this rename).
      await _atomicWriteBytes(file, encoded);

      // 2. Atomically mirror latest valid tokens into .bak so recovery
      //    yields the newest rotated refresh tokens.
      try {
        await _atomicWriteBytes(bak, encoded);
      } catch (e) {
        _onLog?.call('storage_bak_write_failed', '$e');
      }
    } catch (e) {
      _onLog?.call('storage_write_failed', '$e');
    }
  }

  Future<void> _deleteFilesUnlocked() async {
    if (_inMemory) {
      _memoryAccountTokens.clear();
      return;
    }
    try {
      final file = await _resolveFile();
      final bak = _backupFileFor(file);
      if (await file.exists()) {
        await file.delete();
      }
      if (await bak.exists()) {
        await bak.delete();
      }
    } catch (_) {}
  }

  Future<void> _atomicWriteBytes(File target, Uint8List bytes) async {
    if (!await target.parent.exists()) {
      await target.parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp.$pid.${++_tempSeq}');
    try {
      final raf = await tmp.open(mode: FileMode.write);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
      } finally {
        await raf.close();
      }
      if (Platform.isLinux) {
        try {
          await Process.run('chmod', <String>['600', tmp.path]);
        } catch (_) {}
      }
      await _renameWithRetry(tmp, target.path);
      if (Platform.isLinux) {
        try {
          await Process.run('chmod', <String>['600', target.path]);
        } catch (_) {}
      }
    } finally {
      try {
        if (await tmp.exists()) {
          await tmp.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> _renameWithRetry(File source, String destinationPath) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        await source.rename(destinationPath);
        return;
      } on FileSystemException {
        if (attempt == 3) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 20 * (attempt + 1)));
      }
    }
  }

  /// Reads all stored per-account tokens atomically.
  Future<Map<String, SecureTokens>> readAllAccounts() {
    return _synchronized<Map<String, SecureTokens>>(_readMapUnlocked);
  }

  /// Reads stored tokens for a specific [accountId] (with fallback to legacy
  /// single-account entry if not yet migrated).
  Future<SecureTokens?> readForAccount(String accountId) {
    return _synchronized<SecureTokens?>(() async {
      final map = await _readMapUnlocked();
      return map[accountId] ?? map[legacyAccountKey];
    });
  }

  /// Atomically writes tokens for [accountId] without affecting any other
  /// stored accounts.
  Future<void> writeForAccount(String accountId, SecureTokens tokens) {
    return _synchronized<void>(() async {
      final map = await _readMapUnlocked();
      map.remove(legacyAccountKey);
      map[accountId] = tokens;
      await _writeMapUnlocked(map);
    });
  }

  /// Atomically replaces the entire per-account token map.
  Future<void> writeAllAccounts(Map<String, SecureTokens> accounts) {
    return _synchronized<void>(() => _writeMapUnlocked(accounts));
  }

  /// Removes ONLY [accountId]'s tokens without affecting other accounts.
  Future<void> removeAccount(String accountId) {
    return _synchronized<void>(() async {
      final map = await _readMapUnlocked();
      final removed = map.remove(accountId) != null;
      if (!removed && map.containsKey(legacyAccountKey) && map.length == 1) {
        map.remove(legacyAccountKey);
      }
      await _writeMapUnlocked(map);
    });
  }

  /// Backwards-compatible single-account read (returns legacy entry or first
  /// stored account's tokens).
  Future<SecureTokens?> read() {
    return _synchronized<SecureTokens?>(() async {
      final map = await _readMapUnlocked();
      if (map.isEmpty) return null;
      return map[legacyAccountKey] ?? map.values.first;
    });
  }

  /// Backwards-compatible single-account write (updates legacy/sole entry).
  Future<void> write(SecureTokens tokens) {
    return _synchronized<void>(() async {
      final map = await _readMapUnlocked();
      if (map.length == 1 && !map.containsKey(legacyAccountKey)) {
        map[map.keys.first] = tokens;
      } else {
        map[legacyAccountKey] = tokens;
      }
      await _writeMapUnlocked(map);
    });
  }

  Future<void> clear() {
    return _synchronized<void>(_deleteFilesUnlocked);
  }
}

// -----------------------------------------------------------------------------
// Windows DPAPI bindings (crypt32.dll + kernel32.dll, zero external packages)
// -----------------------------------------------------------------------------

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _LocalAllocNative = Pointer<Void> Function(Uint32 uFlags, IntPtr uBytes);
typedef _LocalAllocDart = Pointer<Void> Function(int uFlags, int uBytes);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

typedef _CryptProtectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptProtectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptUnprotectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Void>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptUnprotectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Void>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

class _WindowsDpapi {
  static const int _lptr = 0x0040;
  static const int _cryptProtectUiForbidden = 0x01;

  static DynamicLibrary? _crypt32;
  static DynamicLibrary? _kernel32;
  static _LocalAllocDart? _localAlloc;
  static _LocalFreeDart? _localFree;
  static _CryptProtectDataDart? _cryptProtectData;
  static _CryptUnprotectDataDart? _cryptUnprotectData;

  static bool _ensureLoaded() {
    if (_cryptProtectData != null) return true;
    try {
      _kernel32 ??= DynamicLibrary.open('kernel32.dll');
      _crypt32 ??= DynamicLibrary.open('crypt32.dll');
      _localAlloc = _kernel32!
          .lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
      _localFree = _kernel32!
          .lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
      _cryptProtectData = _crypt32!
          .lookupFunction<_CryptProtectDataNative, _CryptProtectDataDart>(
            'CryptProtectData',
          );
      _cryptUnprotectData = _crypt32!
          .lookupFunction<_CryptUnprotectDataNative, _CryptUnprotectDataDart>(
            'CryptUnprotectData',
          );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Uint8List? protect(Uint8List plain) {
    if (!Platform.isWindows || !_ensureLoaded()) return null;
    final alloc = _localAlloc!;
    final free = _localFree!;

    final inBuf = alloc(_lptr, plain.length).cast<Uint8>();
    final inBlob = alloc(_lptr, sizeOf<_DataBlob>()).cast<_DataBlob>();
    final outBlob = alloc(_lptr, sizeOf<_DataBlob>()).cast<_DataBlob>();
    if (inBuf == nullptr || inBlob == nullptr || outBlob == nullptr) {
      if (inBuf != nullptr) free(inBuf.cast());
      if (inBlob != nullptr) free(inBlob.cast());
      if (outBlob != nullptr) free(outBlob.cast());
      return null;
    }

    try {
      inBuf.asTypedList(plain.length).setAll(0, plain);
      inBlob.ref.cbData = plain.length;
      inBlob.ref.pbData = inBuf;

      final ok = _cryptProtectData!(
        inBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _cryptProtectUiForbidden,
        outBlob,
      );
      if (ok == 0 || outBlob.ref.pbData == nullptr || outBlob.ref.cbData <= 0) {
        return null;
      }
      try {
        return Uint8List.fromList(
          outBlob.ref.pbData.asTypedList(outBlob.ref.cbData),
        );
      } finally {
        free(outBlob.ref.pbData.cast());
      }
    } finally {
      free(inBuf.cast());
      free(inBlob.cast());
      free(outBlob.cast());
    }
  }

  static Uint8List? unprotect(Uint8List cipher) {
    if (!Platform.isWindows || !_ensureLoaded()) return null;
    final alloc = _localAlloc!;
    final free = _localFree!;

    final inBuf = alloc(_lptr, cipher.length).cast<Uint8>();
    final inBlob = alloc(_lptr, sizeOf<_DataBlob>()).cast<_DataBlob>();
    final outBlob = alloc(_lptr, sizeOf<_DataBlob>()).cast<_DataBlob>();
    if (inBuf == nullptr || inBlob == nullptr || outBlob == nullptr) {
      if (inBuf != nullptr) free(inBuf.cast());
      if (inBlob != nullptr) free(inBlob.cast());
      if (outBlob != nullptr) free(outBlob.cast());
      return null;
    }

    try {
      inBuf.asTypedList(cipher.length).setAll(0, cipher);
      inBlob.ref.cbData = cipher.length;
      inBlob.ref.pbData = inBuf;

      final ok = _cryptUnprotectData!(
        inBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _cryptProtectUiForbidden,
        outBlob,
      );
      if (ok == 0 || outBlob.ref.pbData == nullptr || outBlob.ref.cbData <= 0) {
        return null;
      }
      try {
        return Uint8List.fromList(
          outBlob.ref.pbData.asTypedList(outBlob.ref.cbData),
        );
      } finally {
        free(outBlob.ref.pbData.cast());
      }
    } finally {
      free(inBuf.cast());
      free(inBlob.cast());
      free(outBlob.cast());
    }
  }
}
