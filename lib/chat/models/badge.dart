import 'package:flutter/foundation.dart';

@immutable
class ChatBadge {
  const ChatBadge({
    required this.key,
    required this.title,
    required this.url,
  });

  /// E.g. `broadcaster/1`, `subscriber/12`, `7tv:<id>`, `ffz:<id>`.
  final String key;
  final String title;
  final String url;

  String get cacheKey => 'badge:$key';
}
