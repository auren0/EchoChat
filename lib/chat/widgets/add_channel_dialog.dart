import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/echochat_motion.dart';
import '../../l10n/l10n.dart';
import '../models/chat_message.dart';
import 'echochat_text_field.dart';

class AddChannelResult {
  const AddChannelResult({required this.platform, required this.channel});

  final ChatPlatform platform;
  final String channel;
}

class AddChannelDialog extends StatefulWidget {
  const AddChannelDialog({super.key});

  @override
  State<AddChannelDialog> createState() => _AddChannelDialogState();
}

class _AddChannelDialogState extends State<AddChannelDialog> {
  final TextEditingController _ctrl = TextEditingController();
  ChatPlatform _platform = ChatPlatform.twitch;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    final has = _ctrl.text.isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  void dispose() {
    _ctrl
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  void _submit([String? preset]) {
    final name = (preset ?? _ctrl.text).trim().toLowerCase().replaceFirst(
      '#',
      '',
    );
    if (name.isEmpty) return;
    Navigator.of(
      context,
    ).pop(AddChannelResult(platform: _platform, channel: name));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.joinChannelTitle),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SegmentedButton<ChatPlatform>(
              segments: const <ButtonSegment<ChatPlatform>>[
                ButtonSegment<ChatPlatform>(
                  value: ChatPlatform.twitch,
                  label: Text('Twitch'),
                ),
                ButtonSegment<ChatPlatform>(
                  value: ChatPlatform.kick,
                  label: Text('Kick'),
                ),
              ],
              selected: <ChatPlatform>{_platform},
              onSelectionChanged: (s) => setState(() => _platform = s.first),
            ),
            const SizedBox(height: 14),
            EchoChatTextField(
              controller: _ctrl,
              autofocus: true,
              onSubmitted: (_) => _submit(),
              label: _platform == ChatPlatform.twitch
                  ? l10n.twitchChannelLabel
                  : l10n.kickChannelLabel,
              hintText: 'forsen',
              prefixIcon: Text(
                '#',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              suffixIcon: EchoChatAnimatedSwitcher(
                useFastDuration: true,
                scaleBegin: 0.7,
                child: _hasText
                    ? IconButton(
                        key: const ValueKey<bool>(true),
                        onPressed: _ctrl.clear,
                        icon: const Icon(
                          FluentIcons.dismiss_16_regular,
                          size: 16,
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey<bool>(false)),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final sample in const <String>[
                  'xqc',
                  'forsen',
                  'caedrel',
                  'lirik',
                ])
                  ActionChip(
                    label: Text('#$sample'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _submit(sample),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.join),
        ),
      ],
    );
  }
}
