import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';

void main() {
  Future<void> openBoard(WidgetTester tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spatial'));
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key,
    String expected,
  ) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text(expected))).hasPrimaryFocus,
      isTrue,
    );
  }

  testWidgets('the flip button is separate from the spatial tiles', (
    tester,
  ) async {
    await openBoard(tester);
    final flip = tester.getSemantics(find.bySemanticsLabel('Select to flip'));
    expect(
      flip,
      isSemantics(label: 'Select to flip', isButton: true, hasTapAction: true),
    );
    expect(flip.childrenCount, 0);
    final original = tester.getCenter(find.text('Sunward'));
    flip.owner!.performAction(flip.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Sunward')).dx, greaterThan(original.dx));
  });

  testWidgets('a tall tile returns to the lower card on reversal', (
    tester,
  ) async {
    await openBoard(tester);
    await press(tester, LogicalKeyboardKey.arrowDown, 'Monsoon');
    await press(tester, LogicalKeyboardKey.arrowRight, 'Night Swim');
    await press(tester, LogicalKeyboardKey.arrowLeft, 'Monsoon');
    expect(find.textContaining('Return path'), findsOneWidget);
  });

  testWidgets('mirror preserves identity and changes the next physical move', (
    tester,
  ) async {
    await openBoard(tester);
    final original = tester.getCenter(find.text('Sunward'));
    await press(tester, LogicalKeyboardKey.select, 'Sunward');
    expect(tester.getCenter(find.text('Sunward')).dx, greaterThan(original.dx));
    await press(tester, LogicalKeyboardKey.arrowRight, 'Sunward');
    expect(find.textContaining('Edge reached'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft, 'Night Swim');
    await press(tester, LogicalKeyboardKey.arrowLeft, 'Alpine');
    await press(tester, LogicalKeyboardKey.arrowDown, 'Transit');
    await press(tester, LogicalKeyboardKey.arrowUp, 'Alpine');
  });
}
