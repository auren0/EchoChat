import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emote_engine/animated_emote_widget.dart';
import '../../core/emote_engine/emote_cache.dart';
import '../../core/emote_engine/shared_emote_clock.dart';
import '../../core/motion/echochat_motion.dart';
import '../../core/storage/app_storage.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/emote.dart';
import 'echochat_text_field.dart';
import 'emote_hover_preview.dart';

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
    this.emoteHoverPreview = true,
    this.emotePreviewSize = EmotePreviewSize.medium,
    this.emotePreviewDelay = EmotePreviewDelay.short,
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
  final bool emoteHoverPreview;
  final EmotePreviewSize emotePreviewSize;
  final EmotePreviewDelay emotePreviewDelay;

  @override
  State<EmotePicker> createState() => _EmotePickerState();
}

enum _PickerTab { favorites, channel, personal, sevenTv, bttv, ffz, twitch }

class _EmotePickerState extends State<EmotePicker> {
  final TextEditingController _searchCtrl = TextEditingController();
  final SmoothScrollController _chipScrollCtrl = SmoothScrollController();
  final SmoothScrollController _gridScrollCtrl = SmoothScrollController();
  final GlobalKey _gridHitTestKey = GlobalKey();
  final EmoteHoverPreviewController _hoverPreview =
      EmoteHoverPreviewController();
  final Map<_PickerTab, GlobalKey> _chipKeys = <_PickerTab, GlobalKey>{
    for (final tab in _PickerTab.values) tab: GlobalKey(),
  };
  _PickerTab _tab = _PickerTab.channel;
  String _query = '';
  ChatEmote? _hovered;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _chipScrollCtrl.addListener(_updateChipScrollHints);
    _gridScrollCtrl.addListener(_onGridScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateChipScrollHints();
    });
  }

  void _onGridScroll() {
    _hoverPreview.hide(immediate: true);
  }

  @override
  void didUpdateWidget(EmotePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.emoteHoverPreview && oldWidget.emoteHoverPreview) {
      _hoverPreview.hide(immediate: true);
    }
  }

  @override
  void dispose() {
    _hoverPreview.dispose();
    _chipScrollCtrl
      ..removeListener(_updateChipScrollHints)
      ..dispose();
    _gridScrollCtrl
      ..removeListener(_onGridScroll)
      ..dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _updateChipScrollHints() {
    if (!_chipScrollCtrl.hasClients) return;
    final pos = _chipScrollCtrl.position;
    final left = pos.pixels > 1.0;
    final right = pos.pixels < pos.maxScrollExtent - 1.0;
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _onChipWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_chipScrollCtrl.hasClients) return;
    final pos = _chipScrollCtrl.position;
    if (pos.maxScrollExtent <= pos.minScrollExtent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      if (!mounted || !_chipScrollCtrl.hasClients) return;
      final scroll = e as PointerScrollEvent;
      final delta = scroll.scrollDelta.dx.abs() > scroll.scrollDelta.dy.abs()
          ? scroll.scrollDelta.dx
          : scroll.scrollDelta.dy;
      final next = (_chipScrollCtrl.offset + delta).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      _chipScrollCtrl.jumpTo(next);
    });
  }

  void _scrollChipsBy(double delta) {
    if (!_chipScrollCtrl.hasClients) return;
    final pos = _chipScrollCtrl.position;
    final target = (_chipScrollCtrl.offset + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    // ignore: unawaited_futures
    _chipScrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  void _scrollTabIntoView(_PickerTab tab) {
    final ctx = _chipKeys[tab]?.currentContext;
    if (ctx == null) return;
    // ignore: unawaited_futures
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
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
    final motion = EchoChatMotion.of(context);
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
                    child: EchoChatTextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      hintText: l10n.searchEmotesHint,
                      prefixIcon: Icon(
                        FluentIcons.search_20_regular,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      suffixIcon: EchoChatAnimatedSwitcher(
                        useFastDuration: true,
                        scaleBegin: 0.7,
                        child: _query.isNotEmpty
                            ? IconButton(
                                key: const ValueKey<bool>(true),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(
                                  FluentIcons.dismiss_16_regular,
                                  size: 16,
                                ),
                              )
                            : const SizedBox.shrink(key: ValueKey<bool>(false)),
                      ),
                      onChanged: (v) => setState(() => _query = v.trim()),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: widget.onClose,
                    style: EchoChatSizing.rowIconButtonStyle(
                      size: EchoChatSizing.inputHeight,
                      radius: EchoChatSizing.inputRadius,
                    ),
                    icon: const Icon(FluentIcons.dismiss_20_regular, size: 20),
                  ),
                ],
              ),
            ),
            // Horizontally scrollable category chips (wheel + drag + edge fades/arrows)
            SizedBox(
              height: 34,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _updateChipScrollHints();
                  return false;
                },
                child: Listener(
                  onPointerSignal: _onChipWheel,
                  child: Stack(
                    children: <Widget>[
                      ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(
                          scrollbars: false,
                          dragDevices: const <PointerDeviceKind>{
                            PointerDeviceKind.touch,
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.trackpad,
                            PointerDeviceKind.stylus,
                            PointerDeviceKind.invertedStylus,
                            PointerDeviceKind.unknown,
                          },
                        ),
                        child: SingleChildScrollView(
                          key: const ValueKey<String>('emote-chips-scroll'),
                          controller: _chipScrollCtrl,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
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
                      ),
                      // Left fade + arrow button
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: AnimatedOpacity(
                          opacity: _canScrollLeft ? 1.0 : 0.0,
                          duration: motion.fast,
                          curve: motion.curve,
                          child: SizedBox(
                            width: 34,
                            child: Stack(
                              alignment: Alignment.centerLeft,
                              children: <Widget>[
                                IgnorePointer(
                                  child: Container(
                                    width: 34,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: <Color>[
                                          scheme.surfaceContainerHigh,
                                          scheme.surfaceContainerHigh
                                              .withValues(alpha: 0.85),
                                          scheme.surfaceContainerHigh
                                              .withValues(alpha: 0.0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                IgnorePointer(
                                  ignoring: !_canScrollLeft,
                                  child: IconButton(
                                    key: const ValueKey<String>(
                                      'emote-chips-scroll-left',
                                    ),
                                    onPressed: () => _scrollChipsBy(-160),
                                    style: EchoChatSizing.rowIconButtonStyle(
                                      size: 26,
                                      radius: 7,
                                    ),
                                    icon: const Icon(
                                      FluentIcons.chevron_left_20_regular,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Right fade + arrow button
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: AnimatedOpacity(
                          opacity: _canScrollRight ? 1.0 : 0.0,
                          duration: motion.fast,
                          curve: motion.curve,
                          child: SizedBox(
                            width: 34,
                            child: Stack(
                              alignment: Alignment.centerRight,
                              children: <Widget>[
                                IgnorePointer(
                                  child: Container(
                                    width: 34,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerRight,
                                        end: Alignment.centerLeft,
                                        colors: <Color>[
                                          scheme.surfaceContainerHigh,
                                          scheme.surfaceContainerHigh
                                              .withValues(alpha: 0.85),
                                          scheme.surfaceContainerHigh
                                              .withValues(alpha: 0.0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                IgnorePointer(
                                  ignoring: !_canScrollRight,
                                  child: IconButton(
                                    key: const ValueKey<String>(
                                      'emote-chips-scroll-right',
                                    ),
                                    onPressed: () => _scrollChipsBy(160),
                                    style: EchoChatSizing.rowIconButtonStyle(
                                      size: 26,
                                      radius: 7,
                                    ),
                                    icon: const Icon(
                                      FluentIcons.chevron_right_20_regular,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            // Grid
            Expanded(
              child: EchoChatAnimatedSwitcher(
                useFastDuration: true,
                layoutBuilder: EchoChatMotion.expandStackLayoutBuilder,
                child: items.isEmpty
                    ? Center(
                        key: ValueKey<String>('empty-${_tab.name}-$_query'),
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
                    : MouseRegion(
                        key: ValueKey<String>('grid-${_tab.name}'),
                        onExit: (_) => _hoverPreview.hide(),
                      child: Listener(
                        key: _gridHitTestKey,
                        behavior: HitTestBehavior.translucent,
                        onPointerHover: (event) {
                          final box =
                              _gridHitTestKey.currentContext?.findRenderObject()
                                  as RenderBox?;
                          final target = box == null
                              ? null
                              : resolveEmoteHoverTarget(box, event.position);
                          final hoveredEmote = target is EmoteHoverItem
                              ? target.emote
                              : null;
                          if (hoveredEmote != null &&
                              hoveredEmote.code != _hovered?.code) {
                            setState(() => _hovered = hoveredEmote);
                          }
                          if (!widget.emoteHoverPreview) {
                            _hoverPreview.hide();
                            return;
                          }
                          _hoverPreview.handleHover(
                            context: context,
                            globalPosition: event.position,
                            target: target,
                            emoteCache: widget.emoteCache,
                            emoteClock: widget.emoteClock,
                            enabled: widget.emoteHoverPreview,
                            size: widget.emotePreviewSize,
                            delay: widget.emotePreviewDelay,
                          );
                        },
                        onPointerDown: (_) =>
                            _hoverPreview.hide(immediate: true),
                        child: GridView.builder(
                          controller: _gridScrollCtrl,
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
                            return GestureDetector(
                              onSecondaryTap: () =>
                                  widget.onToggleFavorite(emote.code),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  _hoverPreview.hide(immediate: true);
                                  widget.onSelectEmote(emote);
                                },
                                child: MetaData(
                                  metaData: emote,
                                  behavior: HitTestBehavior.translucent,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: <Widget>[
                                      Container(
                                        decoration: BoxDecoration(
                                          color: scheme.surfaceContainerHighest
                                              .withValues(alpha: 0.45),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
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
                                          hoverData: emote,
                                        ),
                                      ),
                                      if (isFav)
                                        Positioned(
                                          top: 2,
                                          right: 2,
                                          child: Icon(
                                            FluentIcons.star_20_filled,
                                            size: 12,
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
                    ),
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
                            ? FluentIcons.star_20_filled
                            : FluentIcons.star_20_regular,
                        size: 20,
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
      key: _chipKeys[tab],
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
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scrollTabIntoView(tab);
          });
        },
      ),
    );
  }
}
