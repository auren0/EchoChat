import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/spike/synthetic_gif.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_message_row.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/core/emote_engine/decoded_emote.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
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
                    pauseMode: ChatPauseMode.onlyWhenScrolledUp,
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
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

  testWidgets(
    'Hover mod toolbar floats above long wrapped message without overlapping text, reflowing row, or blocking selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(560, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      final buffer = MessageBuffer();
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      const longBody =
          'This is a very long wrapped chat message that spans across multiple lines all the way to the right edge of the chat viewport so any badly placed overlay would cover the top-right words and block text selection.';
      buffer.addAllImmediate(<ChatMessage>[
        ChatMessage(
          id: 'long1',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '99',
          username: 'longwriter',
          displayName: 'LongWriter',
          rawText: longBody,
          segments: const <MessageSegment>[TextSegment(longBody)],
          timestamp: DateTime(2026, 12, 21, 14),
        ),
      ]);

      ChatMessage? copiedMsg;
      final modBtns = AppSettings.defaultModButtons
          .map((b) => b.toButton())
          .toList(growable: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.only(top: 60),
              child: ChatView(
                buffer: buffer,
                emoteCache: cache,
                emoteClock: clock,
                pauseMode: ChatPauseMode.onlyWhenScrolledUp,
                modButtons: modBtns,
                onModAction: (_, _) {},
                onReplyTap: (_) {},
                onCopyMessage: (m) => copiedMsg = m,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byType(ChatMessageRow);
      final textFinder = find.descendant(
        of: rowFinder,
        matching: find.byType(RichText),
      );
      final rowRectBefore = tester.getRect(rowFinder);
      final textRectBefore = tester.getRect(textFinder);
      // Confirm message actually wrapped across multiple lines.
      expect(textRectBefore.height, greaterThan(40));

      // Hover mouse over the message row.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRectBefore.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      final toolbarFinder = find.byKey(
        const ValueKey<String>('hover-mod-toolbar'),
      );
      expect(toolbarFinder, findsOneWidget);

      final rowRectAfter = tester.getRect(rowFinder);
      final toolbarRect = tester.getRect(toolbarFinder);

      // 1. Row never reflows on hover.
      expect(rowRectAfter, rowRectBefore);
      // 2. Floating toolbar never overlaps the message text.
      expect(toolbarRect.overlaps(textRectBefore), isFalse);
      expect(toolbarRect.bottom, lessThanOrEqualTo(textRectBefore.top));

      // 3. Selection still works across the top-right line of the wrapped message.
      final drag = await tester.startGesture(
        Offset(textRectBefore.left + 10, textRectBefore.top + 8),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveTo(
        Offset(textRectBefore.right - 10, textRectBefore.top + 8),
      );
      await tester.pump();
      await drag.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(buffer.isPaused, isTrue);

      // 4. Toolbar Copy button itself is still interactive.
      final copyBtn = find.descendant(
        of: toolbarFinder,
        matching: find.byTooltip('Copy message'),
      );
      await tester.tap(copyBtn);
      await tester.pump();
      expect(copiedMsg?.id, 'long1');

      // Move pointer away and let grace timer hide the toolbar.
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 100));
      expect(toolbarFinder, findsNothing);
    },
  );

  testWidgets(
    'Right-click context menu pauses chat and stays open across incoming messages and mouse moves until item tap or Esc',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      buffer.addAllImmediate(<ChatMessage>[
        ChatMessage(
          id: 'm1',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '1',
          username: 'alice',
          displayName: 'Alice',
          rawText: 'hello world',
          segments: const <MessageSegment>[TextSegment('hello world')],
          timestamp: DateTime(2026, 12, 21, 12, 30),
        ),
        ChatMessage(
          id: 'm2',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: '2',
          username: 'bob',
          displayName: 'Bob',
          rawText: 'second message',
          segments: const <MessageSegment>[TextSegment('second message')],
          timestamp: DateTime(2026, 12, 21, 12, 31),
        ),
      ]);

      ChatMessage? repliedMsg;
      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: <Widget>[
                const SizedBox(
                  key: ValueKey<String>('outside-top'),
                  height: 60,
                  width: double.infinity,
                ),
                Expanded(
                  child: ChatView(
                    buffer: buffer,
                    emoteCache: cache,
                    emoteClock: clock,
                    showTimestamps: false,
                    onReplyTap: (m) => repliedMsg = m,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final rowRect = tester.getRect(find.byType(ChatMessageRow).first);
      final targetPoint = Offset(rowRect.left + 80, rowRect.center.dy);

      // Hover over the row, then right-click to open the context menu.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: targetPoint);
      await tester.pump();

      final rightClick = await tester.startGesture(
        targetPoint,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump();
      await rightClick.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Select all'), findsOneWidget);
      expect(buffer.isPaused, isTrue);
      final visibleBefore = buffer.visibleLength;

      // Move mouse away from the row (outside ChatView) and stream new messages.
      await mouse.moveTo(const Offset(10, 10));
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        buffer.enqueue(
          ChatMessage(
            id: 'incoming_$i',
            platform: ChatPlatform.twitch,
            channel: 'forsen',
            userId: 'u$i',
            username: 'user$i',
            displayName: 'User$i',
            rawText: 'incoming message $i',
            segments: <MessageSegment>[TextSegment('incoming message $i')],
            timestamp: DateTime(2026, 12, 21, 12, 32),
          ),
        );
      }
      await tester.pump(const Duration(milliseconds: 50));

      // Menu must stay open and chat must remain paused with no row disposal.
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Select all'), findsOneWidget);
      expect(buffer.isPaused, isTrue);
      expect(buffer.visibleLength, visibleBefore);

      // Tapping Reply invokes the callback, closes the menu, and resumes chat.
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();

      expect(repliedMsg, isNotNull);
      expect(find.text('Reply'), findsNothing);
      expect(buffer.isPaused, isFalse);
      expect(buffer.visibleLength, greaterThan(visibleBefore));

      // Open menu again, move mouse away + add messages, then dismiss with Esc.
      final rowRect2 = tester.getRect(find.byType(ChatMessageRow).first);
      final targetPoint2 = Offset(rowRect2.left + 80, rowRect2.center.dy);
      await mouse.moveTo(targetPoint2);
      await tester.pump();
      final rightClick2 = await tester.startGesture(
        targetPoint2,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump();
      await rightClick2.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      expect(buffer.isPaused, isTrue);

      await mouse.moveTo(const Offset(10, 10));
      buffer.enqueue(
        ChatMessage(
          id: 'incoming_after_esc_open',
          platform: ChatPlatform.twitch,
          channel: 'forsen',
          userId: 'u999',
          username: 'user999',
          displayName: 'User999',
          rawText: 'queued while menu open',
          segments: const <MessageSegment>[
            TextSegment('queued while menu open'),
          ],
          timestamp: DateTime(2026, 12, 21, 12, 33),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Copy'), findsOneWidget);
      expect(buffer.isPaused, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsNothing);
      expect(buffer.isPaused, isFalse);
    },
  );
}
