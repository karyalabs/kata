import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';

void main() {
  Future<void> openCatalog(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(640, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.tap(find.text('TV lab'));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  void expectCursor(WidgetTester tester, String title) {
    final card = find.bySemanticsLabel(title);
    expect(card.hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(card),
      matchesSemantics(
        label: title,
        isFocused: true,
        isFocusable: true,
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
  }

  testWidgets('each shelf remembers its cursor and reveals clipped titles', (
    tester,
  ) async {
    await openCatalog(tester);
    expectCursor(tester, 'Sunward');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Night Swim');
    await press(tester, LogicalKeyboardKey.end);
    expectCursor(tester, 'Halcyon');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Monsoon');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expectCursor(tester, 'Halcyon');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectCursor(tester, 'Monsoon');
    for (var i = 0; i < 3; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expectCursor(tester, 'Blue Hour');
  });

  testWidgets(
    'Select opens details and platform Back restores the same title',
    (tester) async {
      await openCatalog(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Back to titles'), findsOneWidget);
      expect(find.text('Night Swim'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectCursor(tester, 'Night Swim');
      await press(tester, LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.browserBack,
        platform: 'web',
      );
      await tester.pumpAndSettle();
      expectCursor(tester, 'Night Swim');
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Selection lab'), findsOneWidget);
    },
  );

  Future<void> toggleSaved(WidgetTester tester) async {
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
  }

  testWidgets('the last removal transfers focus and the shelf can return', (
    tester,
  ) async {
    await openCatalog(tester);
    await toggleSaved(tester);
    expect(find.text('My list'), findsOneWidget);
    expectCursor(tester, 'Sunward, saved');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectCursor(tester, 'Sunward, saved in My list');
    await press(tester, LogicalKeyboardKey.select);
    expectCursor(tester, 'Remove from my list');
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('My list'), findsNothing);
    expectCursor(tester, 'After Rain');

    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.delete);
    expect(find.text('My list'), findsNothing);
    expectCursor(tester, 'After Rain');
  });

  testWidgets('removing a saved title keeps its neighbor in the same shelf', (
    tester,
  ) async {
    await openCatalog(tester);
    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await toggleSaved(tester);
    expect(find.text('My list'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Night Swim'), findsOneWidget);
    expectCursor(tester, 'Remove from my list');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Back to titles');
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.delete);
    expectCursor(tester, 'After Rain');
  });
}
