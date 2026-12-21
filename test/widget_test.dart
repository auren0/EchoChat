import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/app.dart';
import 'package:ripple/chat/services/emote_registry.dart';
import 'package:ripple/chat/state/ripple_providers.dart';

void main() {
  testWidgets('RippleApp boots to Welcome screen cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          emoteRegistryProvider.overrideWith((ref) {
            final reg = EmoteRegistry(enableNetwork: false);
            ref.onDispose(reg.dispose);
            return reg;
          }),
        ],
        child: const RippleApp(),
      ),
    );
    expect(find.text('Welcome to Ripple'), findsOneWidget);
  });
}
