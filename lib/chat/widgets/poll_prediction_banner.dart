import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/echochat_theme.dart';
import '../services/twitch_helix_service.dart';

/// Compact live Polls & Predictions bar pinned cleanly beneath the chat list.
class PollPredictionBanner extends StatefulWidget {
  const PollPredictionBanner({
    super.key,
    this.poll,
    this.prediction,
  });

  final ChannelPoll? poll;
  final ChannelPrediction? prediction;

  @override
  State<PollPredictionBanner> createState() => _PollPredictionBannerState();
}

class _PollPredictionBannerState extends State<PollPredictionBanner> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final prediction = widget.prediction;
    if (poll == null && prediction == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final ripple = context.echoChatTheme;

    return AnimatedSize(
      duration: ripple.motionNormal,
      curve: ripple.motionCurve,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.3),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (poll != null) _buildPoll(context, poll),
            if (poll != null && prediction != null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Divider(height: 1),
              ),
            if (prediction != null) _buildPrediction(context, prediction),
          ],
        ),
      ),
    );
  }

  Widget _buildPoll(BuildContext context, ChannelPoll poll) {
    final scheme = Theme.of(context).colorScheme;
    final total = poll.totalVotes;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Row(
            children: <Widget>[
              Icon(FluentIcons.poll_20_regular, size: 20, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  poll.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$total vote${total == 1 ? '' : 's'}',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
              Icon(
                _expanded
                    ? FluentIcons.chevron_down_20_regular
                    : FluentIcons.chevron_right_20_regular,
                size: 20,
              ),
            ],
          ),
        ),
        if (_expanded) ...<Widget>[
          const SizedBox(height: 6),
          for (final c in poll.choices)
            _progressRow(
              context,
              label: c.title,
              trailing:
                  '${total > 0 ? ((c.votes * 100) / total).round() : 0}% (${c.votes})',
              fraction: total > 0 ? c.votes / total : 0,
              color: scheme.primary,
            ),
        ],
      ],
    );
  }

  Widget _buildPrediction(BuildContext context, ChannelPrediction pred) {
    final scheme = Theme.of(context).colorScheme;
    final total = pred.totalPoints;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Row(
            children: <Widget>[
              Icon(
                FluentIcons.data_trending_20_regular,
                size: 20,
                color: scheme.tertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pred.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: pred.status == 'LOCKED'
                      ? scheme.tertiaryContainer
                      : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  pred.status,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: pred.status == 'LOCKED'
                        ? scheme.onTertiaryContainer
                        : scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_expanded) ...<Widget>[
          const SizedBox(height: 6),
          for (final o in pred.outcomes)
            _progressRow(
              context,
              label: o.title,
              trailing:
                  '${total > 0 ? ((o.channelPoints * 100) / total).round() : 0}% · ${_fmtPoints(o.channelPoints)} pts (${o.users})',
              fraction: total > 0 ? o.channelPoints / total : 0,
              color: o.color == 'PINK'
                  ? const Color(0xFFF5009B)
                  : const Color(0xFF387AFF),
            ),
        ],
      ],
    );
  }

  Widget _progressRow(
    BuildContext context, {
    required String label,
    required String trailing,
    required double fraction,
    required Color color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          height: 22,
          child: Stack(
            children: <Widget>[
              Container(color: scheme.surfaceContainerHighest),
              FractionallySizedBox(
                widthFactor: fraction.clamp(0.0, 1.0),
                child: Container(color: color.withValues(alpha: 0.32)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      trailing,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmtPoints(int pts) {
    if (pts >= 1000000) return '${(pts / 1000000).toStringAsFixed(1)}M';
    if (pts >= 1000) return '${(pts / 1000).toStringAsFixed(1)}k';
    return '$pts';
  }
}
