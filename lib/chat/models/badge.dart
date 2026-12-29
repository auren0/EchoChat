import 'package:flutter/foundation.dart';

enum BadgeProvider { twitch, ffz, bttv, sevenTv, kick }

@immutable
class ChatBadge {
  const ChatBadge({
    required this.key,
    required this.title,
    required this.url,
    this.description,
    this.provider = BadgeProvider.twitch,
    this.backgroundColor,
    this.cacheKeyOverride,
  });

  /// E.g. `broadcaster/1`, `subscriber/12`, `7tv:<id>`, `ffz:<id>`, `bttv:<type>`.
  final String key;
  final String title;
  final String url;
  final String? description;
  final BadgeProvider provider;

  /// Optional ARGB background fill color used by transparent FFZ/BTTV badges.
  final int? backgroundColor;

  /// Optional channel-scoped cache key so channel badges (`subscriber/12`) do
  /// not collide across channels in [EmoteCache] / [DiskCache].
  final String? cacheKeyOverride;

  String get cacheKey => cacheKeyOverride ?? 'badge:$key';

  bool get isSvgUrl => url.toLowerCase().endsWith('.svg');

  ChatBadge copyWith({
    String? key,
    String? title,
    String? url,
    String? description,
    BadgeProvider? provider,
    int? backgroundColor,
    String? cacheKeyOverride,
  }) {
    return ChatBadge(
      key: key ?? this.key,
      title: title ?? this.title,
      url: url ?? this.url,
      description: description ?? this.description,
      provider: provider ?? this.provider,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      cacheKeyOverride: cacheKeyOverride ?? this.cacheKeyOverride,
    );
  }
}
