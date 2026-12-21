import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/app.dart';

void main() {
  testWidgets('RippleApp boots cleanly', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: RippleApp()));
    expect(find.text('Ripple'), findsOneWidget);
  });
}
