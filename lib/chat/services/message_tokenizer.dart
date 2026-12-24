import '../../core/emote_engine/animated_emote_widget.dart';
import '../irc/irc_parser.dart';
import '../models/chat_message.dart';
import '../models/emote.dart';
import 'emote_registry.dart';

/// Fast single-pass tokenizer turning raw chat text into [MessageSegment]s.
///
/// Supports:
/// - Twitch native emote spans (`emotes` IRC tag)
/// - Kick native `[emote:id:name]` tags
/// - 7TV / BTTV / FFZ channel, global & personal emotes
/// - Zero-width emote stacking onto the preceding emote (`overlays`)
/// - BTTV / FFZ emote effects (`flipX`, `flipY`, `wide`, `cursed`, `rainbow`, `shake`, `slide`, `jam`)
/// - `@mentions` (with self-highlight detection) and clickable `http(s)://` links
class MessageTokenizer {
  static const Map<String, EmoteEffects> _bttvModifierCodes =
      <String, EmoteEffects>{
        'h!': EmoteEffects(flipX: true),
        'v!': EmoteEffects(flipY: true),
        'w!': EmoteEffects(wide: true),
        'c!': EmoteEffects(cursed: true),
        'r!': EmoteEffects(rainbow: true),
        's!': EmoteEffects(shake: true),
        'z!': EmoteEffects(slide: true),
        'j!': EmoteEffects(jam: true),
      };

  static final RegExp _kickEmoteRegex = RegExp(r'\[emote:(\d+):([^\]]+)\]');

  static ({List<MessageSegment> segments, bool mentionsSelf}) tokenize({
    required String text,
    required ChatEmote? Function(String word) resolveEmote,
    List<TwitchEmoteOccurrence> twitchEmotes = const <TwitchEmoteOccurrence>[],
    String? selfUsername,
    bool parseKickEmotes = false,
  }) {
    if (text.isEmpty) {
      return (segments: const <MessageSegment>[], mentionsSelf: false);
    }

    final lowerSelf = selfUsername?.toLowerCase();
    var mentionsSelf = false;
    final segments = <MessageSegment>[];

    // Map Twitch emote start offsets (in UTF-16/Unicode rune indices — Twitch
    // uses Unicode code point offsets, so handle surrogates accurately).
    final twitchByRuneStart = <int, TwitchEmoteOccurrence>{};
    for (final occ in twitchEmotes) {
      twitchByRuneStart[occ.start] = occ;
    }

    // Fast path when there are no Twitch tag offsets: split by spaces directly.
    if (twitchByRuneStart.isEmpty) {
      _tokenizeChunk(
        chunk: text,
        resolveEmote: resolveEmote,
        lowerSelf: lowerSelf,
        parseKickEmotes: parseKickEmotes,
        out: segments,
        onSelfMention: () => mentionsSelf = true,
      );
      return (segments: segments, mentionsSelf: mentionsSelf);
    }

    // Rune-indexed pass for Twitch native emote ranges.
    final runes = text.runes.toList(growable: false);
    final chunkBuf = StringBuffer();
    var rIdx = 0;

    void flushChunk() {
      if (chunkBuf.isEmpty) return;
      _tokenizeChunk(
        chunk: chunkBuf.toString(),
        resolveEmote: resolveEmote,
        lowerSelf: lowerSelf,
        parseKickEmotes: parseKickEmotes,
        out: segments,
        onSelfMention: () => mentionsSelf = true,
      );
      chunkBuf.clear();
    }

    while (rIdx < runes.length) {
      final occ = twitchByRuneStart[rIdx];
      if (occ != null && occ.end < runes.length && occ.end >= occ.start) {
        flushChunk();
        final code = String.fromCharCodes(runes.sublist(occ.start, occ.end + 1));
        final known = resolveEmote(code);
        final emote =
            (known != null &&
                known.provider == EmoteProvider.twitch &&
                known.id == occ.id)
            ? known
            : ChatEmote(
                id: occ.id,
                code: code,
                url:
                    'https://static-cdn.jtvnw.net/emoticons/v2/${occ.id}/default/dark/${EmoteRegistry.twitchScaleSuffix}',
                previewUrl:
                    'https://static-cdn.jtvnw.net/emoticons/v2/${occ.id}/default/dark/3.0',
                provider: EmoteProvider.twitch,
                scope: EmoteScope.global,
                hasExplicitScope: false,
                animated: true, // Twitch v2 /default/ serves animated GIF when available
              );
        segments.add(EmoteSegment(emote: emote));
        rIdx = occ.end + 1;
      } else {
        chunkBuf.writeCharCode(runes[rIdx]);
        rIdx++;
      }
    }
    flushChunk();

    return (segments: segments, mentionsSelf: mentionsSelf);
  }

  static void _tokenizeChunk({
    required String chunk,
    required ChatEmote? Function(String word) resolveEmote,
    required String? lowerSelf,
    required bool parseKickEmotes,
    required List<MessageSegment> out,
    required void Function() onSelfMention,
  }) {
    final textBuf = StringBuffer();

    void flushText() {
      if (textBuf.isEmpty) return;
      out.add(TextSegment(textBuf.toString()));
      textBuf.clear();
    }

    // Helper to attach a zero-width overlay or modifier effect onto the previous emote.
    bool tryApplyToPreviousEmote({ChatEmote? overlay, EmoteEffects? effects}) {
      // Look back past at most a single whitespace TextSegment.
      var idx = out.length - 1;
      if (idx >= 0 && out[idx] is TextSegment) {
        if ((out[idx] as TextSegment).text.trim().isEmpty) {
          idx--;
        } else {
          return false;
        }
      }
      if (idx < 0 || out[idx] is! EmoteSegment) return false;
      final prev = out[idx] as EmoteSegment;
      final updated = EmoteSegment(
        emote: prev.emote,
        overlays: overlay == null
            ? prev.overlays
            : <ChatEmote>[...prev.overlays, overlay],
        effects: effects == null ? prev.effects : prev.effects.merge(effects),
      );
      out[idx] = updated;
      // Remove any trailing whitespace between base emote and zero-width modifier.
      if (out.length > idx + 1) {
        out.removeRange(idx + 1, out.length);
      }
      return true;
    }

    final words = chunk.split(' ');
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final trailingSpace = i < words.length - 1 ? ' ' : '';

      if (word.isEmpty) {
        textBuf.write(trailingSpace);
        continue;
      }

      // 1. Kick inline emote syntax: [emote:12345:KEKW]
      if (parseKickEmotes && word.contains('[emote:')) {
        final matches = _kickEmoteRegex.allMatches(word);
        if (matches.isNotEmpty) {
          flushText();
          var lastEnd = 0;
          for (final m in matches) {
            if (m.start > lastEnd) {
              out.add(TextSegment(word.substring(lastEnd, m.start)));
            }
            final id = m.group(1)!;
            final name = m.group(2)!;
            final known = resolveEmote(name);
            out.add(
              EmoteSegment(
                emote:
                    (known != null &&
                        known.provider == EmoteProvider.kick &&
                        known.id == id)
                    ? known
                    : ChatEmote(
                        id: id,
                        code: name,
                        url: 'https://files.kick.com/emotes/$id/fullsize',
                        provider: EmoteProvider.kick,
                        hasExplicitScope: false,
                        animated: true,
                      ),
              ),
            );
            lastEnd = m.end;
          }
          if (lastEnd < word.length) {
            out.add(TextSegment(word.substring(lastEnd)));
          }
          if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
          continue;
        }
      }

      // 2. BTTV shorthand effect modifiers (`h!`, `v!`, `w!`, `c!`, `r!`, ...)
      final modEffect = _bttvModifierCodes[word];
      if (modEffect != null) {
        flushText();
        if (tryApplyToPreviousEmote(effects: modEffect)) {
          if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
          continue;
        }
      }

      // 3. 7TV / BTTV / FFZ / personal emote lookup
      final emote = resolveEmote(word);
      if (emote != null) {
        flushText();
        if (emote.effects.hasAny) {
          if (tryApplyToPreviousEmote(effects: emote.effects)) {
            if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
            continue;
          }
        }
        if (emote.zeroWidth) {
          if (tryApplyToPreviousEmote(overlay: emote)) {
            if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
            continue;
          }
        }
        out.add(EmoteSegment(emote: emote));
        if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
        continue;
      }

      // 4. Clickable HTTP/HTTPS links
      if (word.startsWith('https://') || word.startsWith('http://')) {
        flushText();
        out.add(LinkSegment(word));
        if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
        continue;
      }

      // 5. @mentions
      if (word.length > 1 && word.codeUnitAt(0) == 0x40 /* @ */ ) {
        final cleanName = word
            .substring(1)
            .replaceAll(RegExp(r'[,.:;!?]+$'), '')
            .toLowerCase();
        final isSelf = lowerSelf != null && cleanName == lowerSelf;
        if (isSelf) onSelfMention();
        flushText();
        out.add(MentionSegment(word, isSelf: isSelf));
        if (trailingSpace.isNotEmpty) textBuf.write(trailingSpace);
        continue;
      }

      // 6. Plain word (also check bare self-username mention)
      if (lowerSelf != null &&
          word.toLowerCase().replaceAll(RegExp(r'[,.:;!?]+$'), '') ==
              lowerSelf) {
        onSelfMention();
      }
      textBuf.write(word);
      textBuf.write(trailingSpace);
    }

    flushText();
  }
}
