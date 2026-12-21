import 'dart:io';

import 'package:flutter/painting.dart';

/// Reads the OS system accent color on Windows (DWM registry) and falls back
/// to `null` on Linux so EchoChat uses its default seed color.
abstract final class SystemAccent {
  static Color? _cached;
  static bool _attempted = false;

  /// Returns the cached Windows accent color if already read.
  static Color? get cached => _cached;

  /// Reads the Windows accent color asynchronously (once per session unless
  /// [forceRefresh] is true). On Linux, returns `null`.
  static Future<Color?> read({bool forceRefresh = false}) async {
    if (!Platform.isWindows || Platform.environment['FLUTTER_TEST'] == 'true') {
      return null;
    }
    if (_attempted && !forceRefresh) return _cached;
    _attempted = true;

    try {
      final accentRes = await Process.run('reg', const <String>[
        'query',
        r'HKCU\Software\Microsoft\Windows\DWM',
        '/v',
        'AccentColor',
      ]).timeout(const Duration(seconds: 2));
      if (accentRes.exitCode == 0) {
        final parsed = parseWindowsAbgrRegOutput('${accentRes.stdout}');
        if (parsed != null) {
          _cached = parsed;
          return parsed;
        }
      }

      final colorizationRes = await Process.run('reg', const <String>[
        'query',
        r'HKCU\Software\Microsoft\Windows\DWM',
        '/v',
        'ColorizationColor',
      ]).timeout(const Duration(seconds: 2));
      if (colorizationRes.exitCode == 0) {
        final parsed = parseWindowsArgbRegOutput('${colorizationRes.stdout}');
        if (parsed != null) {
          _cached = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // Fall back to default seed cleanly.
    }
    return _cached;
  }

  /// Parses `REG_DWORD 0xAABBGGRR` from `reg query ...\DWM /v AccentColor`.
  static Color? parseWindowsAbgrRegOutput(String stdout) {
    final match = RegExp(r'0x([0-9a-fA-F]{1,8})').firstMatch(stdout);
    if (match == null) return null;
    final raw = int.tryParse(match.group(1)!, radix: 16);
    if (raw == null) return null;
    final r = raw & 0xFF;
    final g = (raw >> 8) & 0xFF;
    final b = (raw >> 16) & 0xFF;
    return Color.fromARGB(0xFF, r, g, b);
  }

  /// Parses `REG_DWORD 0xAARRGGBB` from `reg query ...\DWM /v ColorizationColor`.
  static Color? parseWindowsArgbRegOutput(String stdout) {
    final match = RegExp(r'0x([0-9a-fA-F]{1,8})').firstMatch(stdout);
    if (match == null) return null;
    final raw = int.tryParse(match.group(1)!, radix: 16);
    if (raw == null) return null;
    final r = (raw >> 16) & 0xFF;
    final g = (raw >> 8) & 0xFF;
    final b = raw & 0xFF;
    return Color.fromARGB(0xFF, r, g, b);
  }
}
