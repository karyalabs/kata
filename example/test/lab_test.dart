import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';

void main() {
  testWidgets('Space selects the first row and switching themes preserves it', (
    tester,
  ) async {
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('[atlas]'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Use dark theme'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Use light theme'), findsOneWidget);
    expect(find.textContaining('[atlas]'), findsOneWidget);
  });

  testWidgets('a person can invalidate a pending agent edit and retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Queue Orbit request');
    await tap('Atlas');
    await tap('Apply · select Orbit');
    expect(find.textContaining('Rejected.'), findsOneWidget);
    expect(find.textContaining('[atlas]'), findsOneWidget);
    await tap('Queue Orbit request');
    await tap('Apply · select Orbit');
    expect(find.textContaining('[atlas, orbit]'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(340, 680));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
