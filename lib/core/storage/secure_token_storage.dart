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
class SecureTokenStorage {
  SecureTokenStorage({this._file}) : _inMemory = false;

  /// In-memory storage backend for deterministic unit tests.
  SecureTokenStorage.memory() : _file = null, _inMemory = true;

  File? _file;
  final bool _inMemory;
  SecureTokens? _memoryTokens;

  Future<File> _resolveFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _file = File('${dir.path}${Platform.pathSeparator}echochat_tokens.dat');
    return _file!;
  }

  Future<SecureTokens?> read() async {
    if (_inMemory) return _memoryTokens;
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return null;
      final rawBytes = await file.readAsBytes();
      if (rawBytes.isEmpty) return null;

      Uint8List plainBytes;
      if (Platform.isWindows) {
        final decrypted = _WindowsDpapi.unprotect(rawBytes);
        if (decrypted != null) {
          plainBytes = decrypted;
        } else {
          // Graceful fallback if an unencrypted file was written in a test or
          // migrated environment.
          plainBytes = rawBytes;
        }
      } else {
        plainBytes = rawBytes;
      }

      final decoded = jsonDecode(utf8.decode(plainBytes));
      return SecureTokens.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(SecureTokens tokens) async {
    if (_inMemory) {
      _memoryTokens = tokens;
      return;
    }
    try {
      final file = await _resolveFile();
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final plainBytes = Uint8List.fromList(
        utf8.encode(jsonEncode(tokens.toJson())),
      );
      final toWrite = Platform.isWindows
          ? (_WindowsDpapi.protect(plainBytes) ?? plainBytes)
          : plainBytes;
      await file.writeAsBytes(toWrite, flush: true);
      if (Platform.isLinux) {
        try {
          await Process.run('chmod', <String>['600', file.path]);
        } catch (_) {}
      }
    } catch (_) {
      // Non-fatal persistence failure.
    }
  }

  Future<void> clear() async {
    if (_inMemory) {
      _memoryTokens = null;
      return;
    }
    try {
      final file = await _resolveFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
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
