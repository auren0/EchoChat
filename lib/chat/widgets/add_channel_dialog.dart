import 'package:material_ui/material_ui.dart';

import '../models/chat_message.dart';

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

  @override
  void dispose() {
    _ctrl.dispose();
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
    return AlertDialog(
      title: const Text('Join Channel'),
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
            TextField(
              controller: _ctrl,
              autofocus: true,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: _platform == ChatPlatform.twitch
                    ? 'Twitch channel login'
                    : 'Kick channel slug',
                hintText: 'e.g. forsen, xqc, caedrel, sodapoppin',
                prefixText: '#',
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Join'),
        ),
      ],
    );
  }
}
