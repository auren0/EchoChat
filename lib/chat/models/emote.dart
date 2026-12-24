import 'package:flutter/foundation.dart';

import '../../core/emote_engine/animated_emote_widget.dart';

enum EmoteProvider { twitch, sevenTv, bttv, ffz, kick }

enum EmoteScope { global, channel, personal }

@immutable
class ChatEmote {
  const ChatEmote({
    required this.id,
    required this.code,
    required this.url,
    required this.provider,
    this.scope = EmoteScope.channel,
    this.hasExplicitScope = true,
    this.animated = false,
    this.zeroWidth = false,
    this.effects = EmoteEffects.none,
    this.aspectRatio,
    this.author,
    this.previewUrl,
  });

  final String id;
  final String code;
  final String url;
  final EmoteProvider provider;
  final EmoteScope scope;

  /// False when an emote's scope (global/channel/personal) is unknown, e.g. an
  /// inline Twitch IRC tag emote not present in the local registry.
  final bool hasExplicitScope;
  final bool animated;
  final bool zeroWidth;
  final EmoteEffects effects;

  /// Known width/height ratio from emote metadata so layout reserves the exact
  /// box before the image finishes loading.
  final double? aspectRatio;
  final String? author;

  /// Highest available resolution URL for hover preview cards.
  final String? previewUrl;

  String get cacheKey => '${provider.name}:$id';

  String get effectivePreviewUrl => previewUrl ?? url;

  /// Separate cache key for high-resolution preview textures so they don't
  /// collide with smaller inline chat textures.
  String get previewCacheKey =>
      (previewUrl == null || previewUrl == url) ? cacheKey : '$cacheKey:hi';

  String get providerLabel => switch (provider) {
    EmoteProvider.twitch => 'Twitch',
    EmoteProvider.sevenTv => '7TV',
    EmoteProvider.bttv => 'BTTV',
    EmoteProvider.ffz => 'FFZ',
    EmoteProvider.kick => 'Kick',
  };
}
