import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late SelectionController controller;
  final opened = <String>[];

  setUp(() {
    opened.clear();
    controller = SelectionController(const [
      Choice('a', 'First'),
      Choice('b', 'Unavailable', enabled: false),
      Choice('c', 'Last'),
    ]);
    addTearDown(controller.dispose);
  });

  Future<void> mount(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: direction,
        child: KataList(
          controller: controller,
          axis: Axis.horizontal,
          autofocus: true,
          onActivate: opened.add,
          itemBuilder: (_, item, {required active, required selected}) =>
              Text(item.label),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('rapid Right then Select opens the enabled destination once', (
    tester,
  ) async {
    await mount(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(opened, ['c']);
    expect(controller.state.selected, isEmpty);
  });

  testWidgets('RTL reverses the arrows and stops at the edge', (tester) async {
    await mount(tester, direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(controller.state.active, 'c');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(controller.state.active, 'a');
  });

  testWidgets('semantic activation moves the cursor without selecting', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('Unavailable'));
    expect(opened, isEmpty);
    final last = tester.getSemantics(find.bySemanticsLabel('Last'));
    last.owner!.performAction(last.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(opened, ['c']);
    expect(controller.state.active, 'c');
    expect(controller.state.selected, isEmpty);
  });
}
