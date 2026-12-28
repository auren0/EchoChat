import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A single redacted auth diagnostic event (never contains OAuth tokens).
@immutable
class AuthLogEntry {
  const AuthLogEntry({
    required this.timestamp,
    required this.event,
    this.details,
  });

  final DateTime timestamp;
  final String event;
  final String? details;

  String formatLine() {
    final ts = timestamp.toUtc().toIso8601String();
    if (details == null || details!.isEmpty) {
      return '[$ts] $event';
    }
    return '[$ts] $event — $details';
  }
}

/// Redacted auth event log persisted to `<appSupportDir>/echochat_auth.log`.
///
/// Never stores access tokens, refresh tokens, device codes, or `oauth:`
/// strings — any accidentally included secret patterns are scrubbed before
/// keeping in memory or writing to disk.
class AuthEventLogger {
  AuthEventLogger({
    this._file,
    DateTime Function()? clock,
    this.maxInMemoryEntries = 250,
    this.maxFileBytes = 256 * 1024,
  }) : _inMemory = false,
       _clock = clock ?? (() => DateTime.now().toUtc());

  /// In-memory logger for deterministic unit tests.
  AuthEventLogger.memory({
    DateTime Function()? clock,
    this.maxInMemoryEntries = 250,
    this.maxFileBytes = 256 * 1024,
  }) : _file = null,
       _inMemory = true,
       _clock = clock ?? (() => DateTime.now().toUtc());

  File? _file;
  final bool _inMemory;
  final DateTime Function() _clock;
  final int maxInMemoryEntries;
  final int maxFileBytes;

  final List<AuthLogEntry> _entries = <AuthLogEntry>[];
  Future<void> _writeQueue = Future<void>.value();

  List<AuthLogEntry> get entries => List<AuthLogEntry>.unmodifiable(_entries);

  static final RegExp _oauthPrefixPattern = RegExp(
    r'oauth:[^\s,;"]+',
    caseSensitive: false,
  );
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[^\s,;"]+',
    caseSensitive: false,
  );
  static final RegExp _oauthHeaderPattern = RegExp(
    r'OAuth\s+[^\s,;"]+',
    caseSensitive: false,
  );
  static final RegExp _kvSecretPattern = RegExp(
    r'(access_token|refresh_token|device_code|client_secret|authorization)\s*[:=]\s*[^\s,&;"]+',
    caseSensitive: false,
  );

  /// Scrubs any secret-looking values from [raw] so tokens can never leak.
  static String redact(String raw) {
    var out = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    out = out.replaceAll(_oauthPrefixPattern, 'oauth:[REDACTED]');
    out = out.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
    out = out.replaceAll(_oauthHeaderPattern, 'OAuth [REDACTED]');
    out = out.replaceAllMapped(
      _kvSecretPattern,
      (m) => '${m.group(1)}=[REDACTED]',
    );
    return out;
  }

  Future<File> _resolveFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _file = File('${dir.path}${Platform.pathSeparator}echochat_auth.log');
    return _file!;
  }

  /// Records a redacted event synchronously in memory and queues an append to
  /// the local log file.
  void log(String event, {String? details}) {
    final safeEvent = redact(event);
    final safeDetails = details == null ? null : redact(details);
    final entry = AuthLogEntry(
      timestamp: _clock().toUtc(),
      event: safeEvent,
      details: safeDetails,
    );
    _entries.add(entry);
    while (_entries.length > maxInMemoryEntries) {
      _entries.removeAt(0);
    }
    if (!_inMemory) {
      final line = '${entry.formatLine()}\n';
      _writeQueue = _writeQueue.then((_) => _appendLine(line)).catchError((_) {});
    }
  }

  /// Waits for any pending disk appends to finish (useful in tests).
  Future<void> flush() => _writeQueue;

  Future<void> _appendLine(String line) async {
    try {
      final file = await _resolveFile();
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      if (await file.exists()) {
        final len = await file.length();
        if (len > maxFileBytes) {
          final existing = await file.readAsString();
          final lines = existing.split('\n');
          final keep = lines.length > 150
              ? lines.sublist(lines.length - 150).join('\n')
              : existing;
          await file.writeAsString('$keep$line', flush: true);
          return;
        }
      }
      await file.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // Diagnostic logging must never crash auth flows.
    }
  }

  /// Reads persisted + in-memory log lines and formats a safe, redacted report
  /// suitable for the "Copy diagnostic log" button.
  Future<String> buildSupportReport({
    required String clientIdMasked,
    required String authStatus,
    String? accountLogin,
    bool hasRefreshToken = false,
    DateTime? expiresAt,
    bool needsRelogin = false,
    String? lastError,
  }) async {
    await flush();
    final buf = StringBuffer()
      ..writeln('EchoChat Auth Diagnostic Log (redacted)')
      ..writeln('Generated: ${_clock().toUtc().toIso8601String()}')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Client ID: $clientIdMasked')
      ..writeln('Auth status: $authStatus')
      ..writeln('Signed in user: ${accountLogin ?? "(none)"}')
      ..writeln('Has refresh token: $hasRefreshToken')
      ..writeln(
        'Token expires at: ${expiresAt?.toUtc().toIso8601String() ?? "(unknown)"}',
      )
      ..writeln('Needs re-login: $needsRelogin');
    if (lastError != null && lastError.isNotEmpty) {
      buf.writeln('Last error: ${redact(lastError)}');
    }
    buf.writeln('--- Events ---');

    List<String> lines = const <String>[];
    if (!_inMemory) {
      try {
        final file = await _resolveFile();
        if (await file.exists()) {
          final raw = await file.readAsString();
          lines = raw
              .split('\n')
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty)
              .map(redact)
              .toList(growable: false);
        }
      } catch (_) {}
    }

    if (lines.isEmpty) {
      lines = _entries.map((e) => e.formatLine()).toList(growable: false);
    }

    if (lines.isEmpty) {
      buf.writeln('(no auth events recorded yet)');
    } else {
      final start = lines.length > 150 ? lines.length - 150 : 0;
      for (var i = start; i < lines.length; i++) {
        buf.writeln(lines[i]);
      }
    }
    return buf.toString().trim();
  }
}
