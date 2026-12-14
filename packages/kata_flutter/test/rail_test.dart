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

  testWidgets('an old semantic action cannot open a recycled ID', (
    tester,
  ) async {
    await mount(tester);
    final last = tester.getSemantics(find.bySemanticsLabel('Last'));
    controller.replaceItems(const [Choice('c', 'New title')]);
    last.owner!.performAction(last.id, SemanticsAction.tap);
    expect(opened, isEmpty);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(opened, ['c']);
  });

  testWidgets('a queued semantic tap cannot open a rebuilt replacement', (
    tester,
  ) async {
    await mount(tester);
    final old = tester.getSemantics(find.bySemanticsLabel('First'));
    final owner = old.owner!;
    controller.replaceItems(const [Choice('a', 'Replacement')]);
    await tester.pumpAndSettle();

    owner.performAction(old.id, SemanticsAction.tap);
    expect(opened, isEmpty);

    final current = tester.getSemantics(find.bySemanticsLabel('Replacement'));
    owner.performAction(current.id, SemanticsAction.tap);
    expect(opened, ['a']);
  });

  testWidgets('reordering the same choices preserves their semantic targets', (
    tester,
  ) async {
    await mount(tester);
    final target = tester.getSemantics(find.bySemanticsLabel('Last'));
    final owner = target.owner!;
    controller.replaceItems(controller.state.items.reversed);
    await tester.pumpAndSettle();

    owner.performAction(target.id, SemanticsAction.tap);
    expect(opened, ['c']);
  });

  testWidgets('a pointer tap on a removed card cannot open it', (tester) async {
    await mount(tester);
    controller.replaceItems([]);
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('First'), findsNothing);
  });

  testWidgets(
    'reordering reveals the focused ID and removal reveals its neighbor',
    (tester) async {
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          builder: (_, _) => Center(
            child: SizedBox(
              width: 120,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: KataList(
                  controller: controller,
                  axis: Axis.horizontal,
                  autofocus: true,
                  itemBuilder:
                      (_, item, {required active, required selected}) =>
                          SizedBox(
                            width: 120,
                            child: Text(
                              active ? 'Active ${item.id}' : item.label,
                            ),
                          ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Active a').hitTestable(), findsOneWidget);

      controller.replaceItems(controller.state.items.reversed);
      await tester.pumpAndSettle();
      expect(find.text('Active a').hitTestable(), findsOneWidget);
      controller.replaceItems(const [Choice('c', 'Last'), Choice('d', 'New')]);
      await tester.pumpAndSettle();
      expect(find.text('Active c').hitTestable(), findsOneWidget);
    },
  );
}
