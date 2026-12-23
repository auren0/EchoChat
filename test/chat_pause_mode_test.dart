import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/generated/app_localizations.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ChatMessage _makeMsg(int i) => ChatMessage(
  id: 'm-$i',
  platform: ChatPlatform.twitch,
  channel: 'test',
  userId: 'u-$i',
  username: 'user$i',
  displayName: 'User$i',
  rawText: 'Message number $i in chat',
  segments: <MessageSegment>[TextSegment('Message number $i in chat')],
  timestamp: DateTime(2026, 1, 1, 12, 0, i % 60),
);

Widget _buildHarness({
  required MessageBuffer buffer,
  required EmoteCache cache,
  required SharedEmoteClock clock,
  required ChatPauseMode pauseMode,
}) {
  return MaterialApp(
    theme: EchoChatTheme.build(brightness: Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: 500,
        height: 260,
        child: ChatView(
          buffer: buffer,
          emoteCache: cache,
          emoteClock: clock,
          pauseMode: pauseMode,
          showTimestamps: false,
        ),
      ),
    ),
  );
}

void main() {
  test('AppSettings migrates legacy pauseOnHover boolean to ChatPauseMode', () {
    final fromTrue = AppSettings.fromJson(<String, dynamic>{
      'pauseOnHover': true,
    });
    expect(fromTrue.chatPauseMode, ChatPauseMode.onHover);
    expect(fromTrue.pauseOnHover, isTrue);

    final fromFalse = AppSettings.fromJson(<String, dynamic>{
      'pauseOnHover': false,
    });
    expect(fromFalse.chatPauseMode, ChatPauseMode.onlyWhenScrolledUp);
    expect(fromFalse.pauseOnHover, isFalse);

    final roundTrip = AppSettings.fromJson(fromFalse.toJson());
    expect(roundTrip.chatPauseMode, ChatPauseMode.onlyWhenScrolledUp);
  });

  testWidgets('onHover mode pauses on hover and resumes on exit', (
    tester,
  ) async {
    final buffer = MessageBuffer();
    final cache = EmoteCache();
    final clock = SharedEmoteClock();
    addTearDown(() {
      buffer.dispose();
      cache.dispose();
      clock.dispose();
    });

    buffer.addAllImmediate(List<ChatMessage>.generate(30, _makeMsg));

    await tester.pumpWidget(
      _buildHarness(
        buffer: buffer,
        cache: cache,
        clock: clock,
        pauseMode: ChatPauseMode.onHover,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(buffer.isPaused, isFalse);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    final center = tester.getCenter(find.byType(ChatView));
    await mouse.moveTo(center);
    await tester.pump();

    expect(buffer.isPaused, isTrue);

    await mouse.moveTo(const Offset(800, 800));
    await tester.pump();

    expect(buffer.isPaused, isFalse);
  });

  testWidgets(
    'onlyWhenScrolledUp mode ignores hover, pauses on wheel-up, and resumes at bottom',
    (tester) async {
      final buffer = MessageBuffer();
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      addTearDown(() {
        buffer.dispose();
        cache.dispose();
        clock.dispose();
      });

      buffer.addAllImmediate(List<ChatMessage>.generate(40, _makeMsg));

      await tester.pumpWidget(
        _buildHarness(
          buffer: buffer,
          cache: cache,
          clock: clock,
          pauseMode: ChatPauseMode.onlyWhenScrolledUp,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(buffer.isPaused, isFalse);

      // Hovering over the chat does NOT pause in onlyWhenScrolledUp mode.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      final center = tester.getCenter(find.byType(ChatView));
      await mouse.moveTo(center);
      await tester.pump();
      expect(buffer.isPaused, isFalse);

      // Mouse wheel up scrolls away from bottom and pauses chat.
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.hover(center));
      tester.binding.handlePointerEvent(
        pointer.scroll(const Offset(0, -180)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(buffer.isPaused, isTrue);

      // New messages arriving while scrolled up increment unreadCount on pill.
      buffer.addAllImmediate(<ChatMessage>[_makeMsg(100), _makeMsg(101)]);
      await tester.pump();
      expect(buffer.unreadCount.value, 2);
      expect(find.textContaining('2'), findsWidgets);

      // Scrolling back to bottom resumes chat.
      tester.binding.handlePointerEvent(
        pointer.scroll(const Offset(0, 600)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(buffer.isPaused, isFalse);
      expect(buffer.unreadCount.value, 0);
    },
  );
}
