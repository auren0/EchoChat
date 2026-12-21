import 'package:echochat/chat/models/emote.dart';
import 'package:echochat/chat/widgets/emote_picker.dart';
import 'package:echochat/core/emote_engine/emote_cache.dart';
import 'package:echochat/core/emote_engine/shared_emote_clock.dart';
import 'package:echochat/l10n/l10n.dart';
import 'package:echochat/theme/echochat_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'EmotePicker category chips scroll via mouse wheel, mouse drag, arrow buttons, and auto-scroll selected chip into view',
    (tester) async {
      final cache = EmoteCache();
      final clock = SharedEmoteClock();
      addTearDown(() {
        cache.dispose();
        clock.dispose();
      });

      const twitchEmote = ChatEmote(
        id: 't1',
        code: 'Kappa',
        url: 'memory://kappa',
        provider: EmoteProvider.twitch,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: EchoChatTheme.build(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: EmotePicker(
                channelEmotes: const <ChatEmote>[],
                globalEmotes: const <ChatEmote>[twitchEmote],
                personalEmotes: const <ChatEmote>[],
                favorites: const <String>{},
                emoteCache: cache,
                emoteClock: clock,
                onSelectEmote: (_) {},
                onToggleFavorite: (_) {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollViewFinder = find.byKey(
        const ValueKey<String>('emote-chips-scroll'),
      );
      final scrollView = tester.widget<SingleChildScrollView>(scrollViewFinder);
      final ctrl = scrollView.controller!;
      expect(ctrl.position.maxScrollExtent, greaterThan(0));
      expect(ctrl.offset, 0);

      // 1. Vertical mouse wheel over chips converts to horizontal scroll.
      final chipsCenter = tester.getCenter(scrollViewFinder);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: chipsCenter);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: chipsCenter,
          scrollDelta: const Offset(0, 80),
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.offset, greaterThan(0));

      // 2. Mouse drag scrolls horizontally back toward 0.
      final offsetAfterWheel = ctrl.offset;
      final drag = await tester.startGesture(
        chipsCenter,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(ctrl.offset, lessThan(offsetAfterWheel));

      // 3. Clicking the right arrow scrolls toward the end so Twitch chip is reachable.
      await tester.tap(
        find.byKey(const ValueKey<String>('emote-chips-scroll-right')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('emote-chips-scroll-right')),
      );
      await tester.pumpAndSettle();
      expect(ctrl.offset, greaterThan(0));

      // 4. Selecting the Twitch chip selects it, shows Twitch emotes, and keeps it in view.
      await tester.tap(find.text('Twitch'));
      await tester.pumpAndSettle();
      final pickerRect = tester.getRect(scrollViewFinder);
      final twitchRect = tester.getRect(find.text('Twitch'));
      expect(twitchRect.left, greaterThanOrEqualTo(pickerRect.left));
      expect(twitchRect.right, lessThanOrEqualTo(pickerRect.right));
    },
  );
}
