import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../../theme/echochat_theme.dart';
import '../models/chat_message.dart';
import '../models/chatter_list.dart';
import '../state/echochat_providers.dart';
import 'echochat_text_field.dart';

/// Smoothly animated, repaint-isolated host for [ChatterListPanel].
///
/// Mount this widget only while the panel is open or animating closed, and
/// unmount it from the parent when [onDismissed] fires so a closed panel adds
/// zero widgets, render objects, clip/opacity layers, or animation listeners.
class ChatterListDrawer extends StatefulWidget {
  const ChatterListDrawer({
    super.key,
    required this.open,
    required this.onDismissed,
    required this.child,
    this.width = 280,
    this.animateOnMount = true,
  });

  final bool open;
  final VoidCallback onDismissed;
  final Widget child;
  final double width;
  final bool animateOnMount;

  @override
  State<ChatterListDrawer> createState() => _ChatterListDrawerState();
}

class _ChatterListDrawerState extends State<ChatterListDrawer>
    with TickerProviderStateMixin {
  final GlobalKey _childKey = GlobalKey();
  AnimationController? _ctrl;
  Animation<double>? _curved;
  bool _initialized = false;

  void _ensureController(EchoChatMotionData motion, {required double value}) {
    final existing = _ctrl;
    if (existing != null) {
      existing
        ..duration = motion.normal
        ..reverseDuration = motion.fast;
      return;
    }
    final ctrl = AnimationController(
      vsync: this,
      duration: motion.normal,
      reverseDuration: motion.fast,
      value: value,
    );
    _curved = CurvedAnimation(
      parent: ctrl,
      curve: motion.curve,
      reverseCurve: motion.reverseCurve,
    );
    ctrl.addStatusListener(_onStatus);
    _ctrl = ctrl;
  }

  void _disposeController() {
    final c = _ctrl;
    if (c != null) {
      c.removeStatusListener(_onStatus);
      c.dispose();
      _ctrl = null;
      _curved = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = EchoChatMotion.of(context);
    if (!_initialized) {
      _initialized = true;
      if (motion.isOff) {
        if (!widget.open) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !widget.open) widget.onDismissed();
          });
        }
        return;
      }
      if (widget.open && widget.animateOnMount) {
        _ensureController(motion, value: 0.0);
        // ignore: unawaited_futures
        _ctrl!.forward();
      }
      return;
    }
    if (motion.isOff) {
      _disposeController();
    } else if (_ctrl != null) {
      _ctrl!
        ..duration = motion.normal
        ..reverseDuration = motion.fast;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open) {
      _disposeController();
      widget.onDismissed();
    } else if (status == AnimationStatus.completed && mounted) {
      // Dispose controller on settle so idle open drawer holds zero tickers.
      _disposeController();
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(ChatterListDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open != oldWidget.open) {
      final motion = EchoChatMotion.readOf(context);
      if (motion.isOff) {
        _disposeController();
        if (!widget.open) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !widget.open) widget.onDismissed();
          });
        }
        setState(() {});
        return;
      }
      if (widget.open) {
        _ensureController(motion, value: 0.0);
        // ignore: unawaited_futures
        _ctrl!.forward();
      } else {
        _ensureController(motion, value: 1.0);
        // ignore: unawaited_futures
        _ctrl!.reverse();
      }
      setState(() {});
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (curved == null) {
      if (!widget.open) return const SizedBox.shrink();
      return RepaintBoundary(
        child: SizedBox(
          width: widget.width,
          child: KeyedSubtree(key: _childKey, child: widget.child),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: curved,
        child: SizedBox(
          width: widget.width,
          child: KeyedSubtree(key: _childKey, child: widget.child),
        ),
        builder: (context, child) {
          final v = curved.value;
          return ClipRect(
            child: Align(
              alignment: Alignment.topLeft,
              widthFactor: v.clamp(0.0, 1.0),
              child: Opacity(opacity: v.clamp(0.0, 1.0), child: child),
            ),
          );
        },
      ),
    );
  }
}

/// Chatterino-style side panel displaying channel chatters grouped by role
/// (Broadcaster, Staff/Admins, Moderators, VIPs, Chatters) with live search,
/// virtualized [ListView.builder], user card click, and right-click actions.
class ChatterListPanel extends ConsumerStatefulWidget {
  const ChatterListPanel({
    super.key,
    required this.tab,
    required this.onClose,
    required this.onSelectUser,
    required this.onMentionUser,
    required this.onCopyUsername,
    required this.onOpenAccountSettings,
    this.initialSnapshot,
    this.customLoader,
  });

  final ChannelTabSession tab;
  final VoidCallback onClose;
  final ValueChanged<ChatterEntry> onSelectUser;
  final ValueChanged<ChatterEntry> onMentionUser;
  final ValueChanged<ChatterEntry> onCopyUsername;
  final VoidCallback onOpenAccountSettings;
  final ChatterListSnapshot? initialSnapshot;
  final Future<ChatterListSnapshot> Function()? customLoader;

  @override
  ConsumerState<ChatterListPanel> createState() => _ChatterListPanelState();
}

class _ChatterListPanelState extends ConsumerState<ChatterListPanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  final SmoothScrollController _scrollCtrl = SmoothScrollController();

  ChatterListSnapshot? _snapshot;
  bool _loading = false;
  String _query = '';
  int _loadGeneration = 0;
  Timer? _recentBatchTimer;
  ChatterListSnapshot? _cachedItemsSnapshot;
  String? _cachedItemsQuery;
  List<ChatterListItem> _cachedItems = const <ChatterListItem>[];

  List<ChatterListItem> _itemsFor(ChatterListSnapshot? snap, String query) {
    if (identical(snap, _cachedItemsSnapshot) && query == _cachedItemsQuery) {
      return _cachedItems;
    }
    _cachedItemsSnapshot = snap;
    _cachedItemsQuery = query;
    _cachedItems = snap == null
        ? const <ChatterListItem>[]
        : buildChatterListItems(snap.entries, query: query);
    return _cachedItems;
  }

  void _onRecentChattersChanged() {
    // Only update quietly when displaying the recent-chatters fallback.
    // Never re-enter skeleton loading, never trigger a Helix fetch, and never
    // mutate updatedAt so the "Updated at" label only changes on fetch completion.
    final snap = _snapshot;
    if (!mounted ||
        _loading ||
        snap == null ||
        snap.source != ChatterListSource.recentFallback) {
      return;
    }
    if (_recentBatchTimer != null) return;
    _recentBatchTimer = Timer(const Duration(milliseconds: 500), () {
      _recentBatchTimer = null;
      if (!mounted) return;
      final current = _snapshot;
      if (_loading ||
          current == null ||
          current.source != ChatterListSource.recentFallback) {
        return;
      }
      setState(() {
        _snapshot = ChatterListSnapshot(
          entries: widget.tab.recentChatters.snapshotEntries(),
          source: current.source,
          updatedAt: current.updatedAt,
          fallbackReason: current.fallbackReason,
          totalReported: current.totalReported,
          truncated: current.truncated,
          errorMessage: current.errorMessage,
        );
      });
    });
  }

  @override
  void initState() {
    super.initState();
    widget.tab.recentChatters.addListener(_onRecentChattersChanged);
    _snapshot = widget.initialSnapshot;
    if (_snapshot == null) {
      _loading = true;
      // ignore: unawaited_futures
      _runFetch(forceRefresh: false);
    }
  }

  @override
  void didUpdateWidget(ChatterListPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab.id != widget.tab.id) {
      oldWidget.tab.recentChatters.removeListener(_onRecentChattersChanged);
      widget.tab.recentChatters.addListener(_onRecentChattersChanged);
      _recentBatchTimer?.cancel();
      _recentBatchTimer = null;
      _searchCtrl.clear();
      _query = '';
      _snapshot = widget.initialSnapshot;
      if (_snapshot == null) {
        _loading = true;
        // ignore: unawaited_futures
        _runFetch(forceRefresh: false);
      } else {
        _loading = false;
      }
    }
  }

  @override
  void dispose() {
    widget.tab.recentChatters.removeListener(_onRecentChattersChanged);
    _recentBatchTimer?.cancel();
    _recentBatchTimer = null;
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() {
    if (_loading) return Future<void>.value();
    _recentBatchTimer?.cancel();
    _recentBatchTimer = null;
    setState(() => _loading = true);
    return _runFetch(forceRefresh: true);
  }

  Future<void> _runFetch({required bool forceRefresh}) async {
    final gen = ++_loadGeneration;

    try {
      final ChatterListSnapshot next;
      if (widget.customLoader != null) {
        next = await widget.customLoader!();
      } else {
        final account = ref.read(authControllerProvider).account;
        final broadcasterId =
            widget.tab.roomId ??
            ref
                .read(emoteRegistryProvider)
                .roomIdForChannel(widget.tab.channel);
        next = await ref
            .read(twitchHelixServiceProvider)
            .fetchChatterListSnapshot(
              platform: widget.tab.platform,
              channelLogin: widget.tab.channel,
              recentIndex: widget.tab.recentChatters,
              broadcasterId: broadcasterId,
              account: account,
              forceRefresh: forceRefresh,
            );
      }
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _snapshot = next;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _snapshot = ChatterListSnapshot(
          entries: widget.tab.recentChatters.snapshotEntries(),
          source: ChatterListSource.recentFallback,
          fallbackReason: ChatterFallbackReason.error,
          updatedAt: DateTime.now(),
          errorMessage: '$e',
        );
        _loading = false;
      });
    }
  }

  Future<void> _showContextMenu(
    ChatterEntry entry,
    Offset globalPosition,
  ) async {
    final l10n = context.l10n;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selected = await EchoChatMotion.showAnimatedMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'copy',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(FluentIcons.copy_20_regular, size: 18),
              const SizedBox(width: 10),
              Text(l10n.chattersCopyName),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'mention',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(FluentIcons.mention_20_regular, size: 18),
              const SizedBox(width: 10),
              Text(l10n.chattersMention),
            ],
          ),
        ),
      ],
    );
    if (!mounted || selected == null) return;
    if (selected == 'copy') {
      widget.onCopyUsername(entry);
    } else if (selected == 'mention') {
      widget.onMentionUser(entry);
    }
  }

  /// Predicts fallback reasons that are already known synchronously before the
  /// first paint (Kick platform, signed out, or missing OAuth scope) so the
  /// notice banner occupies its space from frame 0 without pushing the list
  /// down after loading completes.
  ChatterFallbackReason? _predictedFallbackReason() {
    if (widget.customLoader != null) return null;
    if (widget.tab.platform == ChatPlatform.kick) {
      return ChatterFallbackReason.kickPlatform;
    }
    final account = ref.read(authControllerProvider).account;
    if (account == null || account.userId.isEmpty) {
      return ChatterFallbackReason.notSignedIn;
    }
    if (account.scopes.isNotEmpty &&
        !account.hasScope('moderator:read:chatters')) {
      return ChatterFallbackReason.missingScope;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final snap = _snapshot;
    final entries = snap?.entries ?? const <ChatterEntry>[];
    final items = _itemsFor(snap, _query);
    final ChatterFallbackReason? bannerReason = snap != null
        ? (snap.source == ChatterListSource.recentFallback
              ? (snap.fallbackReason ?? ChatterFallbackReason.notModerator)
              : null)
        : _predictedFallbackReason();
    final isLoadingEmpty = _loading && snap == null;

    return Material(
      color: scheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Fixed-height header
            SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                child: Row(
                  children: <Widget>[
                    SizedBox.square(
                      dimension: 20,
                      child: Center(
                        child: Icon(
                          FluentIcons.people_20_regular,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.chattersTitle(widget.tab.channel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: _loading ? null : _refresh,
                      tooltip: l10n.chattersRefresh,
                      style: EchoChatSizing.rowIconButtonStyle(
                        size: EchoChatSizing.compactHeight,
                        radius: EchoChatSizing.compactRadius,
                      ),
                      icon: EchoChatSpinningIcon(
                        icon: FluentIcons.arrow_clockwise_20_regular,
                        spinning: _loading,
                        size: 18,
                        color: _loading ? scheme.primary : null,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      style: EchoChatSizing.rowIconButtonStyle(
                        size: EchoChatSizing.compactHeight,
                        radius: EchoChatSizing.compactRadius,
                      ),
                      icon: const Icon(
                        FluentIcons.dismiss_20_regular,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Fixed-height search input
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: EchoChatTextField(
                controller: _searchCtrl,
                hintText: l10n.chattersSearchHint,
                prefixIcon: Icon(
                  FluentIcons.search_20_regular,
                  size: 18,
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
                onChanged: (v) => setState(() => _query = v),
              ),
            ),

            // Fixed-height meta row: source count + last updated (or skeleton)
            SizedBox(
              height: 28,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: EchoChatAnimatedSwitcher(
                  useFastDuration: true,
                  alignment: Alignment.centerLeft,
                  layoutBuilder: EchoChatMotion.expandStackLayoutBuilder,
                  child: snap == null
                      ? const Row(
                          key: ValueKey<String>('chatters-meta-loading'),
                          children: <Widget>[
                            EchoChatShimmerBox(
                              width: 28,
                              height: 16,
                              borderRadius: 6,
                            ),
                            SizedBox(width: 8),
                            EchoChatShimmerBox(
                              width: 96,
                              height: 12,
                              borderRadius: 6,
                            ),
                          ],
                        )
                      : Row(
                          key: const ValueKey<String>('chatters-meta-ready'),
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer.withValues(
                                  alpha: 0.7,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: EchoChatAnimatedText(
                                snap.truncated && snap.totalReported != null
                                    ? '${entries.length} / ${snap.totalReported}'
                                    : '${entries.length}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSecondaryContainer,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: EchoChatAnimatedText(
                                l10n.chattersUpdatedAt(
                                  _formatTime(snap.updatedAt),
                                ),
                                slide: false,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),

            // Fallback / scope / error notice (known before first paint where possible)
            EchoChatAnimatedReveal(
              visible: bannerReason != null,
              useFastDuration: true,
              child: bannerReason == null
                  ? const SizedBox.shrink()
                  : _FallbackNoticeBanner(
                      reason: bannerReason,
                      errorMessage: snap?.errorMessage,
                      onOpenAccountSettings: widget.onOpenAccountSettings,
                      onRetry: _refresh,
                    ),
            ),

            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.25),
            ),

            // Exactly one body state at a time in a fixed-size Expanded container:
            // loading skeleton -> content OR empty OR error
            Expanded(
              child: EchoChatAnimatedSwitcher(
                useFastDuration: true,
                alignment: Alignment.topCenter,
                layoutBuilder: EchoChatMotion.expandStackLayoutBuilder,
                child: _buildBody(
                  context,
                  snap: snap,
                  items: items,
                  isLoadingEmpty: isLoadingEmpty,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required ChatterListSnapshot? snap,
    required List<ChatterListItem> items,
    required bool isLoadingEmpty,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;

    if (isLoadingEmpty) {
      return Padding(
        key: const ValueKey<String>('chatters-loading'),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const EchoChatShimmerBox(width: 90, height: 12, borderRadius: 6),
            const SizedBox(height: 10),
            for (final w in const <double>[160, 120, 180, 140, 150, 110])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: <Widget>[
                    const EchoChatShimmerBox(
                      width: 16,
                      height: 16,
                      borderRadius: 6,
                    ),
                    const SizedBox(width: 10),
                    EchoChatShimmerBox(width: w, height: 14, borderRadius: 7),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    if (items.isEmpty && snap?.fallbackReason == ChatterFallbackReason.error) {
      return Center(
        key: const ValueKey<String>('chatters-error'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                FluentIcons.warning_20_regular,
                size: 28,
                color: scheme.error.withValues(alpha: 0.8),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.chattersFallbackError(snap?.errorMessage ?? ''),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _refresh,
                style: EchoChatSizing.rowButtonStyle(
                  height: EchoChatSizing.compactHeight,
                  radius: EchoChatSizing.compactRadius,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(
                  FluentIcons.arrow_clockwise_20_regular,
                  size: 16,
                ),
                label: Text(l10n.chattersRefresh),
              ),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) {
      final hasQuery = _query.trim().isNotEmpty;
      return Center(
        key: ValueKey<String>(hasQuery ? 'chatters-nomatch' : 'chatters-empty'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                hasQuery
                    ? FluentIcons.search_20_regular
                    : FluentIcons.people_20_regular,
                size: 28,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 8),
              Text(
                hasQuery ? l10n.chattersNoMatches : l10n.chattersEmpty,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SmoothWheelScrollWrapper(
      key: const ValueKey<String>('chatters-list'),
      controller: _scrollCtrl,
      child: ListView.builder(
        controller: _scrollCtrl,
        padding: const EdgeInsets.symmetric(vertical: 6),
        scrollCacheExtent: const ScrollCacheExtent.pixels(60),
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return switch (item) {
            ChatterSectionHeaderItem() => _SectionHeader(
              key: ValueKey<String>('chatter-section-${item.role.name}'),
              role: item.role,
              count: item.count,
            ),
            ChatterUserItem() => _ChatterRow(
              key: ValueKey<String>('chatter-user-${item.entry.login}'),
              entry: item.entry,
              onTap: () => widget.onSelectUser(item.entry),
              onSecondaryTapDown: (d) =>
                  _showContextMenu(item.entry, d.globalPosition),
            ),
          };
        },
      ),
    );
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

class _FallbackNoticeBanner extends StatelessWidget {
  const _FallbackNoticeBanner({
    required this.reason,
    required this.onOpenAccountSettings,
    required this.onRetry,
    this.errorMessage,
  });

  final ChatterFallbackReason reason;
  final String? errorMessage;
  final VoidCallback onOpenAccountSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final isError = reason == ChatterFallbackReason.error;
    final isMissingScope = reason == ChatterFallbackReason.missingScope;
    final isSignIn = reason == ChatterFallbackReason.notSignedIn;

    final String message = switch (reason) {
      ChatterFallbackReason.kickPlatform => l10n.chattersFallbackKick,
      ChatterFallbackReason.notSignedIn => l10n.chattersFallbackSignIn,
      ChatterFallbackReason.missingScope => l10n.chattersFallbackMissingScope,
      ChatterFallbackReason.notModerator => l10n.chattersFallbackNotMod,
      ChatterFallbackReason.error => l10n.chattersFallbackError(
        errorMessage ?? '',
      ),
    };

    final bg = isError
        ? scheme.errorContainer.withValues(alpha: 0.45)
        : scheme.surfaceContainerHigh.withValues(alpha: 0.85);
    final fg = isError ? scheme.onErrorContainer : scheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (isError ? scheme.error : scheme.outlineVariant).withValues(
            alpha: 0.3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                isError
                    ? FluentIcons.warning_20_regular
                    : FluentIcons.info_20_regular,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(fontSize: 11.5, height: 1.35, color: fg),
                ),
              ),
            ],
          ),
          if (isMissingScope || isSignIn) ...<Widget>[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: onOpenAccountSettings,
              style: EchoChatSizing.rowButtonStyle(
                height: 30,
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(FluentIcons.person_key_20_regular, size: 15),
              label: Text(
                isMissingScope ? l10n.reloginAction : l10n.signIn,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ] else if (isError) ...<Widget>[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: onRetry,
              style: EchoChatSizing.rowButtonStyle(
                height: 30,
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(
                FluentIcons.arrow_clockwise_20_regular,
                size: 15,
              ),
              label: Text(
                l10n.chattersRefresh,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.role, required this.count});

  final ChatterRole role;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final label = switch (role) {
      ChatterRole.broadcaster => l10n.chattersRoleBroadcaster,
      ChatterRole.staff => l10n.chattersRoleStaff,
      ChatterRole.moderator => l10n.chattersRoleModerators,
      ChatterRole.vip => l10n.chattersRoleVips,
      ChatterRole.chatter => l10n.chattersRoleChatters,
    };
    final color = _roleColor(role, scheme);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: <Widget>[
          SizedBox.square(
            dimension: 16,
            child: Center(child: Icon(_roleIcon(role), size: 14, color: color)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: color,
              ),
            ),
          ),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatterRow extends StatelessWidget {
  const _ChatterRow({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onSecondaryTapDown,
  });

  final ChatterEntry entry;
  final VoidCallback onTap;
  final GestureTapDownCallback onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roleColor = _roleColor(entry.role, scheme);
    final nameColor = entry.userColor ?? scheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: onSecondaryTapDown,
        child: ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          titleAlignment: ListTileTitleAlignment.center,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 2,
          ),
          minLeadingWidth: 20,
          leading: SizedBox.square(
            dimension: 18,
            child: Center(
              child: Icon(_roleIcon(entry.role), size: 15, color: roleColor),
            ),
          ),
          title: Text(
            entry.effectiveDisplayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: nameColor,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}

IconData _roleIcon(ChatterRole role) => switch (role) {
  ChatterRole.broadcaster => FluentIcons.video_person_20_regular,
  ChatterRole.staff => FluentIcons.wrench_20_regular,
  ChatterRole.moderator => FluentIcons.shield_20_regular,
  ChatterRole.vip => FluentIcons.diamond_20_regular,
  ChatterRole.chatter => FluentIcons.person_20_regular,
};

Color _roleColor(ChatterRole role, ColorScheme scheme) => switch (role) {
  ChatterRole.broadcaster => const Color(0xFFFF453A),
  ChatterRole.staff => const Color(0xFFFF9F0A),
  ChatterRole.moderator => const Color(0xFF30D158),
  ChatterRole.vip => const Color(0xFFFF375F),
  ChatterRole.chatter => scheme.onSurfaceVariant,
};
