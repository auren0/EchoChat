import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/spike/synthetic_gif.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/core/emote_engine/decoded_emote.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'ChatView selects across messages, copies decoded inline emote names, right-click Copies, auto-pauses, and resumes on Esc/outside tap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? clipboardText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboardText = (call.arguments as Map<Object?, Object?>)['text']
                  as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final buffer = MessageBuffer(
        flushInterval: const Duration(milliseconds: 5),
      );
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      const kappa = ChatEmote(
        id: 'e1',
        code: 'Kappa',
        url: 'memory://kappa',
        provider: EmoteProvider.twitch,
        animated: true,
      );
      const pog = ChatEmote(
        id: 'e2',
        code: 'PogChamp',
        url: 'memory://pog',
        provider: EmoteProvider.sevenTv,
        animated: true,
      );

      await tester.runAsync(() async {
        final d1 = await DecodedEmote.decodeBytes(
          key: kappa.cacheKey,
          bytes: generateAnimatedGif(frames: 3),
        );
        final d2 = await DecodedEmote.decodeBytes(
          key: pog.cacheKey,
          bytes: generateAnimatedGif(frames: 3),
        );
        cache.putDecoded(kappa.cacheKey, d1);
        cache.putDecoded(pog.cacheKey, d2);
      });

      buffer.addAllImmediate(<ChatMessage>[
        ChatMessage(
          id: 'm1',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '1',
          username: 'alice',
          displayName: 'Alice',
          rawText: 'hello Kappa world',
          segments: const <MessageSegment>[
            TextSegment('hello '),
            EmoteSegment(emote: kappa),
            TextSegment(' world'),
          ],
          timestamp: DateTime(2026, 12, 21, 12, 30),
        ),
        ChatMessage(
          id: 'm2',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '2',
          username: 'bob',
          displayName: 'Bob',
          rawText: 'nice PogChamp play',
          segments: const <MessageSegment>[
            TextSegment('nice '),
            EmoteSegment(emote: pog),
            TextSegment(' play'),
          ],
          timestamp: DateTime(2026, 12, 21, 12, 31),
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: <Widget>[
                const SizedBox(
                  key: ValueKey<String>('outside-header'),
                  height: 48,
                  width: double.infinity,
                  child: Center(child: Text('Header')),
                ),
                Expanded(
                  child: ChatView(
                    buffer: buffer,
                    emoteCache: cache,
                    emoteClock: clock,
                    pauseOnHover: false,
                    showTimestamps: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(buffer.isPaused, isFalse);

      // Drag across both messages from top-left of Alice's row to bottom-right of Bob's row.
      final chatRect = tester.getRect(find.byType(ChatView));
      final gesture = await tester.startGesture(
        Offset(chatRect.left + 10, chatRect.bottom - 52),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(Offset(chatRect.right - 20, chatRect.bottom - 8));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Selection auto-pauses the message buffer even when pauseOnHover is false.
      expect(buffer.isPaused, isTrue);

      // Copy with Ctrl+C and verify exact text with emote names and newline separator.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(clipboardText, 'Alice: hello Kappa world\nBob: nice PogChamp play');

      // Right-click on the active selection shows a Copy item that copies selection.
      clipboardText = null;
      final rightClick = await tester.startGesture(
        Offset(chatRect.left + 80, chatRect.bottom - 14),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump();
      await rightClick.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(clipboardText, 'Alice: hello Kappa world\nBob: nice PogChamp play');

      // Pressing Esc clears selection and resumes chat scrolling.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 50));
      expect(buffer.isPaused, isFalse);

      // Select again, then click outside ChatView to clear & resume.
      final g2 = await tester.startGesture(
        Offset(chatRect.left + 10, chatRect.bottom - 52),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await g2.moveTo(Offset(chatRect.left + 200, chatRect.bottom - 52));
      await tester.pump();
      await g2.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(buffer.isPaused, isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('outside-header')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(buffer.isPaused, isFalse);
    },
  );
}
