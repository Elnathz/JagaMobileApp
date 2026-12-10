import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/jaga_app.dart';

void main() {
  testWidgets('JAGA app renders welcome screen without crash', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: JagaApp(skipSplash: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('JAGA'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Akses Publik'), findsOneWidget);
  });
}
