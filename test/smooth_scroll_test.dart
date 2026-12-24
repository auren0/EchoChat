import 'package:echochat/app.dart';
import 'package:echochat/chat/models/chat_message.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:echochat/chat/state/message_buffer.dart';
import 'package:echochat/chat/widgets/chat_view.dart';
import 'package:echochat/chat/widgets/settings_dialog.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/core/motion/smooth_scroll.dart';
import 'package:echochat/core/storage/app_storage.dart';
import 'package:echochat/l10n/generated/app_localizations.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ChatMessage _makeMsg(int i) => ChatMessage(
  id: 'm-$i',
  platform: ChatPlatform.twitch,
  channel: 'test',
  userId: 'u-$i',
  username: 'user$i',
  displayName: 'User$i',
  rawText: 'Smooth scroll message $i',
  segments: <MessageSegment>[TextSegment('Smooth scroll message $i')],
  timestamp: DateTime(2026, 1, 1, 12, 0, i % 60),
);

Widget _buildListHarness({
  required SmoothScrollController controller,
  required SmoothScrollMode mode,
  int itemCount = 200,
}) {
  return SmoothScrollScope(
    key: ValueKey<SmoothScrollMode>(mode),
    mode: mode,
    child: MaterialApp(
      scrollBehavior: const EchoChatScrollBehavior(),
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        ...echoChatScrollShortcuts,
      },
      actions: <Type, Action<Intent>>{
        ...WidgetsApp.defaultActions,
        ScrollIntent: SmoothScrollAction(),
        ScrollToEdgeIntent: ScrollToEdgeAction(),
      },
      theme: EchoChatTheme.build(brightness: Brightness.dark),
      home: Scaffold(
        body: PrimaryScrollController(
          controller: controller,
          child: Focus(
            autofocus: true,
            child: SizedBox(
              width: 400,
              height: 300,
              child: Scrollbar(
                controller: controller,
                thumbVisibility: true,
                child: ListView.builder(
                  primary: true,
                  itemCount: itemCount,
                  itemExtent: 40,
                  itemBuilder: (context, index) => Text('Item $index'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _buildChatHarness({
  required MessageBuffer buffer,
  required EmoteCache cache,
  required SharedEmoteClock clock,
  SmoothScrollMode mode = SmoothScrollMode.smooth,
  ChatPauseMode pauseMode = ChatPauseMode.onlyWhenScrolledUp,
}) {
  return SmoothScrollScope(
    mode: mode,
    child: MaterialApp(
      scrollBehavior: const EchoChatScrollBehavior(),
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
            smoothScrollMode: mode,
            showTimestamps: false,
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('AppSettings persists SmoothScrollMode with smooth default', () {
    const defaults = AppSettings();
    expect(defaults.smoothScrollMode, SmoothScrollMode.smooth);

    final fromEmpty = AppSettings.fromJson(const <String, dynamic>{});
    expect(fromEmpty.smoothScrollMode, SmoothScrollMode.smooth);

    for (final mode in SmoothScrollMode.values) {
      final updated = defaults.copyWith(smoothScrollMode: mode);
      final roundTrip = AppSettings.fromJson(updated.toJson());
      expect(roundTrip.smoothScrollMode, mode);
    }
  });

  testWidgets('wheel ticks accumulate into one target and ticker stops idle', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(
        controller: controller,
        mode: SmoothScrollMode.smooth,
      ),
    );
    await tester.pump();

    final center = tester.getCenter(find.byType(ListView));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(pointer.hover(center));

    // Fire 3 consecutive mouse-wheel ticks (100px each -> 300px total target).
    tester.binding.handlePointerEvent(pointer.scroll(const Offset(0, 100)));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(pointer.scroll(const Offset(0, 100)));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(pointer.scroll(const Offset(0, 100)));
    await tester.pump(const Duration(milliseconds: 16));

    // Mid-animation: partially moved, ticker active, target accumulated to 300.
    expect(controller.isSmoothScrolling, isTrue);
    expect(controller.smoothPosition!.smoothTarget, closeTo(300.0, 0.5));
    expect(controller.offset, greaterThan(0.0));
    expect(controller.offset, lessThan(290.0));

    // After settling, offset reaches accumulated target and ticker stops.
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(300.0, 0.5));
    expect(controller.isSmoothScrolling, isFalse);
  });

  testWidgets('Off mode keeps default immediate wheel scroll behaviour', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(controller: controller, mode: SmoothScrollMode.off),
    );
    await tester.pump();

    final center = tester.getCenter(find.byType(ListView));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(pointer.hover(center));
    tester.binding.handlePointerEvent(pointer.scroll(const Offset(0, 120)));
    await tester.pump();

    // Immediately jumped by full delta with no active smooth ticker.
    expect(controller.offset, closeTo(120.0, 0.5));
    expect(controller.isSmoothScrolling, isFalse);
  });

  testWidgets('Very smooth mode has larger step and longer glide than Smooth', (
    tester,
  ) async {
    final smoothCtrl = SmoothScrollController();
    final veryCtrl = SmoothScrollController();
    addTearDown(() {
      smoothCtrl.dispose();
      veryCtrl.dispose();
    });

    await tester.pumpWidget(
      _buildListHarness(controller: smoothCtrl, mode: SmoothScrollMode.smooth),
    );
    await tester.pump();
    final center1 = tester.getCenter(find.byType(ListView));
    final p1 = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(p1.hover(center1));
    tester.binding.handlePointerEvent(p1.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    final smoothFinal = smoothCtrl.offset;

    await tester.pumpWidget(
      _buildListHarness(
        controller: veryCtrl,
        mode: SmoothScrollMode.verySmooth,
      ),
    );
    await tester.pump();
    final center2 = tester.getCenter(find.byType(ListView));
    final p2 = TestPointer(2, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(p2.hover(center2));
    tester.binding.handlePointerEvent(p2.scroll(const Offset(0, 100)));
    await tester.pump(const Duration(milliseconds: 120));
    // Still gliding smoothly after 120ms.
    expect(veryCtrl.isSmoothScrolling, isTrue);
    await tester.pumpAndSettle();
    final veryFinal = veryCtrl.offset;

    expect(veryFinal, greaterThan(smoothFinal));
    expect(veryCtrl.isSmoothScrolling, isFalse);
  });

  testWidgets('trackpad scroll passes through unchanged without smoothing', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(
        controller: controller,
        mode: SmoothScrollMode.verySmooth,
      ),
    );
    await tester.pump();

    final center = tester.getCenter(find.byType(ListView));
    final trackpad = TestPointer(1, PointerDeviceKind.trackpad);
    tester.binding.handlePointerEvent(trackpad.hover(center));
    tester.binding.handlePointerEvent(trackpad.scroll(const Offset(0, 110)));
    await tester.pump();

    expect(controller.offset, closeTo(110.0, 0.5));
    expect(controller.isSmoothScrolling, isFalse);
  });

  testWidgets('direct jumpTo / scrollbar drag cancels smooth scroll immediately', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(
        controller: controller,
        mode: SmoothScrollMode.verySmooth,
      ),
    );
    await tester.pump();

    final center = tester.getCenter(find.byType(ListView));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(mouse.hover(center));
    tester.binding.handlePointerEvent(mouse.scroll(const Offset(0, 400)));
    await tester.pump(const Duration(milliseconds: 32));
    expect(controller.isSmoothScrolling, isTrue);

    // Direct jump (as performed by scrollbar thumb drag) stops smooth ticker.
    controller.jumpTo(900);
    await tester.pump();
    expect(controller.isSmoothScrolling, isFalse);
    expect(controller.offset, closeTo(900.0, 0.5));
  });

  testWidgets('PageDown/PageUp/End/Home/Arrow keys animate smoothly', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(
        controller: controller,
        mode: SmoothScrollMode.smooth,
        itemCount: 80,
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.isSmoothScrolling, isTrue);
    await tester.pumpAndSettle();
    final afterPageDown = controller.offset;
    expect(afterPageDown, greaterThan(150.0));

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.isSmoothScrolling, isTrue);
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(controller.position.maxScrollExtent, 1.0));

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.isSmoothScrolling, isTrue);
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(0.0, 1.0));
  });

  testWidgets(
    'programmatic incoming auto-scroll and jump-to-bottom do not pause chat',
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
        _buildChatHarness(
          buffer: buffer,
          cache: cache,
          clock: clock,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(buffer.isPaused, isFalse);

      // Enqueue a single incoming message (non-burst) -> triggers programmatic
      // smooth auto-scroll without pausing chat!
      buffer.enqueue(_makeMsg(100));
      await tester.pump(const Duration(milliseconds: 25));
      expect(buffer.isPaused, isFalse);
      await tester.pump(const Duration(milliseconds: 60));
      expect(buffer.isPaused, isFalse);
      await tester.pumpAndSettle();
      expect(buffer.isPaused, isFalse);

      // Now user scrolls up -> pauses chat and shows jump-to-bottom pill.
      final center = tester.getCenter(find.byType(ChatView));
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(mouse.hover(center));
      tester.binding.handlePointerEvent(mouse.scroll(const Offset(0, -240)));
      await tester.pumpAndSettle();
      expect(buffer.isPaused, isTrue);

      // Clicking the jump-to-bottom pill smoothly animates back to 0 without
      // re-triggering paused state mid-animation.
      await tester.tap(find.byType(FilledButton));
      await tester.pump(const Duration(milliseconds: 32));
      expect(buffer.isPaused, isFalse);
      await tester.pumpAndSettle();
      expect(buffer.isPaused, isFalse);
    },
  );

  testWidgets('fast wheel spinning in a 1000-item list stays fluid and settles', (
    tester,
  ) async {
    final controller = SmoothScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _buildListHarness(
        controller: controller,
        mode: SmoothScrollMode.verySmooth,
        itemCount: 1000,
      ),
    );
    await tester.pump();

    final center = tester.getCenter(find.byType(ListView));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(mouse.hover(center));

    // Rapid 25-tick wheel spin.
    for (var i = 0; i < 25; i++) {
      tester.binding.handlePointerEvent(mouse.scroll(const Offset(0, 120)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.isSmoothScrolling, isTrue);
    expect(controller.offset, greaterThan(500.0));

    await tester.pumpAndSettle();
    expect(controller.isSmoothScrolling, isFalse);
    expect(controller.offset, greaterThan(2500.0));
  });

  testWidgets('Settings -> Chat shows Smooth scrolling ChoiceChips and updates state', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const EchoChatApp(
          home: Scaffold(
            body: SettingsDialog(initialPage: SettingsPage.chat),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Smooth scrolling'), findsOneWidget);
    expect(find.text('Off'), findsWidgets);
    expect(find.text('Smooth'), findsOneWidget);
    expect(find.text('Very smooth'), findsOneWidget);

    final verySmoothChip = find.widgetWithText(ChoiceChip, 'Very smooth');
    await tester.ensureVisible(verySmoothChip);
    await tester.pumpAndSettle();
    await tester.tap(verySmoothChip);
    await tester.pumpAndSettle();

    expect(
      container.read(settingsProvider).smoothScrollMode,
      SmoothScrollMode.verySmooth,
    );
    expect(
      container.read(smoothScrollModeProvider),
      SmoothScrollMode.verySmooth,
    );
  });
}
