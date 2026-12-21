import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/emote.dart';

/// Material 3 Emote Picker popover with tabs (Favorites, Channel, Personal,
/// 7TV, BTTV, FFZ, Twitch), instant search, and right-click/star favorites.
class EmotePicker extends StatefulWidget {
  const EmotePicker({
    super.key,
    required this.channelEmotes,
    required this.globalEmotes,
    required this.personalEmotes,
    required this.favorites,
    required this.emoteCache,
    required this.emoteClock,
    required this.onSelectEmote,
    required this.onToggleFavorite,
    required this.onClose,
  });

  final List<ChatEmote> channelEmotes;
  final List<ChatEmote> globalEmotes;
  final List<ChatEmote> personalEmotes;
  final Set<String> favorites;
  final EmoteCache emoteCache;
  final SharedEmoteClock emoteClock;
  final ValueChanged<ChatEmote> onSelectEmote;
  final ValueChanged<String> onToggleFavorite;
  final VoidCallback onClose;

  @override
  State<EmotePicker> createState() => _EmotePickerState();
}

enum _PickerTab { favorites, channel, personal, sevenTv, bttv, ffz, twitch }

class _EmotePickerState extends State<EmotePicker> {
  final TextEditingController _searchCtrl = TextEditingController();
  _PickerTab _tab = _PickerTab.channel;
  String _query = '';
  ChatEmote? _hovered;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ChatEmote> _filteredEmotes() {
    final allMap = <String, ChatEmote>{};
    for (final e in widget.globalEmotes) {
      allMap[e.code] = e;
    }
    for (final e in widget.channelEmotes) {
      allMap[e.code] = e;
    }
    for (final e in widget.personalEmotes) {
      allMap[e.code] = e;
    }

    Iterable<ChatEmote> source;
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      source = allMap.values.where((e) => e.code.toLowerCase().contains(q));
    } else {
      source = switch (_tab) {
        _PickerTab.favorites =>
          widget.favorites.map((c) => allMap[c]).whereType<ChatEmote>(),
        _PickerTab.channel => widget.channelEmotes,
        _PickerTab.personal => widget.personalEmotes,
        _PickerTab.sevenTv => allMap.values.where(
          (e) => e.provider == EmoteProvider.sevenTv,
        ),
        _PickerTab.bttv => allMap.values.where(
          (e) => e.provider == EmoteProvider.bttv,
        ),
        _PickerTab.ffz => allMap.values.where(
          (e) => e.provider == EmoteProvider.ffz,
        ),
        _PickerTab.twitch => allMap.values.where(
          (e) => e.provider == EmoteProvider.twitch,
        ),
      };
    }

    final list = source.toList(growable: false);
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list.sort((a, b) {
        final aStarts = a.code.toLowerCase().startsWith(q) ? 0 : 1;
        final bStarts = b.code.toLowerCase().startsWith(q) ? 0 : 1;
        if (aStarts != bStarts) return aStarts.compareTo(bStarts);
        return a.code.compareTo(b.code);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final items = _filteredEmotes();

    return Material(
      elevation: 10,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: SizedBox(
        width: 390,
        height: 360,
        child: Column(
          children: <Widget>[
            // Search header
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: EchoChatSizing.compactHeight,
                      child: TextField(
                        controller: _searchCtrl,
                        autofocus: true,
                        onChanged: (v) => setState(() => _query = v.trim()),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: l10n.searchEmotesHint,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          prefixIcon: const Icon(Icons.search_rounded, size: 17),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: EchoChatSizing.compactHeight,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              EchoChatSizing.compactRadius,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              EchoChatSizing.compactRadius,
                            ),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant.withValues(alpha: 0.35),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              EchoChatSizing.compactRadius,
                            ),
                            borderSide: BorderSide(
                              color: scheme.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: widget.onClose,
                    style: EchoChatSizing.rowIconButtonStyle(
                      size: EchoChatSizing.compactHeight,
                      radius: EchoChatSizing.compactRadius,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ),
            // Category chips
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: <Widget>[
                  _tabChip(_PickerTab.favorites, l10n.pickerFav),
                  _tabChip(_PickerTab.channel, l10n.pickerChannel),
                  _tabChip(_PickerTab.personal, l10n.pickerPersonal),
                  _tabChip(_PickerTab.sevenTv, '7TV'),
                  _tabChip(_PickerTab.bttv, 'BTTV'),
                  _tabChip(_PickerTab.ffz, 'FFZ'),
                  _tabChip(_PickerTab.twitch, 'Twitch'),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Grid
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        _tab == _PickerTab.favorites && _query.isEmpty
                            ? l10n.noFavEmotes
                            : l10n.noMatchingEmotes,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 54,
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 6,
                          ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final emote = items[index];
                        final isFav = widget.favorites.contains(emote.code);
                        return MouseRegion(
                          onEnter: (_) => setState(() => _hovered = emote),
                          child: GestureDetector(
                            onSecondaryTap: () =>
                                widget.onToggleFavorite(emote.code),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => widget.onSelectEmote(emote),
                              child: Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  Container(
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerHighest
                                          .withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.all(4),
                                    child: CachedEmoteWidget(
                                      url: emote.url,
                                      cacheKey: emote.cacheKey,
                                      fallbackCode: emote.code,
                                      cache: widget.emoteCache,
                                      clock: widget.emoteClock,
                                      height: 32,
                                      aspectRatio: emote.aspectRatio,
                                    ),
                                  ),
                                  if (isFav)
                                    Positioned(
                                      top: 2,
                                      right: 2,
                                      child: Icon(
                                        Icons.star_rounded,
                                        size: 11,
                                        color: scheme.primary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            // Hover preview footer
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(16),
                ),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _hovered == null
                          ? l10n.pickerFooterHint
                          : '${_hovered!.code}  ·  ${_hovered!.providerLabel}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _hovered == null
                            ? FontWeight.w400
                            : FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (_hovered != null)
                    IconButton(
                      onPressed: () =>
                          widget.onToggleFavorite(_hovered!.code),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      icon: Icon(
                        widget.favorites.contains(_hovered!.code)
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 17,
                        color: scheme.primary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabChip(_PickerTab tab, String label) {
    final selected = _query.isEmpty && _tab == tab;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 11.5)),
        selected: selected,
        visualDensity: VisualDensity.compact,
        showCheckmark: false,
        onSelected: (_) {
          _searchCtrl.clear();
          setState(() {
            _query = '';
            _tab = tab;
          });
        },
      ),
    );
  }
}
