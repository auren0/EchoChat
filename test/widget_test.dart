import 'package:echochat/app.dart';
import 'package:echochat/chat/services/emote_registry.dart';
import 'package:echochat/chat/state/echochat_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('EchoChatApp boots to Welcome screen cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          emoteRegistryProvider.overrideWith((ref) {
            final reg = EmoteRegistry(enableNetwork: false);
            ref.onDispose(reg.dispose);
            return reg;
          }),
        ],
        child: const EchoChatApp(),
      ),
    );
    expect(find.text('Welcome to EchoChat'), findsOneWidget);
  });
}
