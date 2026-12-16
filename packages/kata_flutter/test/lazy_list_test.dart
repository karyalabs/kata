import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late SelectionController controller;
  final built = <String>{};
  final opened = <String>[];

  setUp(() {
    built.clear();
    opened.clear();
    controller = SelectionController([
      for (var i = 0; i < 10000; i++)
        Choice('$i', 'Title $i', enabled: i == 0 || i == 9999),
    ]);
    addTearDown(controller.dispose);
  });

  Widget rail({
    Axis axis = Axis.horizontal,
    bool autofocus = true,
    double width = 300,
    bool selection = false,
    String Function(BuildContext, Choice)? itemSemanticLabel,
  }) {
    return SizedBox(
      width: width,
      height: 200,
      child: KataList.lazy(
        controller: controller,
        axis: axis,
        itemExtent: 100,
        autofocus: autofocus,
        onActivate: selection ? null : opened.add,
        itemSemanticLabel: itemSemanticLabel,
        itemBuilder: (_, item, {required active, required selected}) {
          built.add(item.id);
          return Text(active ? '*${item.label}' : item.label);
        },
      ),
    );
  }

  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: direction,
        child: Center(child: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'lazy labels update for enabled and disabled rows without replacing choices',
    (tester) async {
      final before = controller.state;
      await mount(
        tester,
        rail(itemSemanticLabel: (_, item) => 'Film ${item.id}'),
      );
      expect(find.bySemanticsLabel('Film 0'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Film 1')),
        isSemantics(hasTapAction: false, hasFocusAction: false),
      );

      await mount(tester, rail());
      expect(find.bySemanticsLabel('Film 0'), findsNothing);
      expect(find.bySemanticsLabel('Title 0'), findsOneWidget);
      expect(controller.state, same(before));
    },
  );

  testWidgets('semantic focus reveals a clipped action without opening it', (
    tester,
  ) async {
    controller.replaceItems([
      for (var i = 0; i < 20; i++) Choice('$i', 'Title $i'),
    ]);
    await mount(tester, rail(width: 240, autofocus: false));
    final target = tester.getSemantics(find.bySemanticsLabel('Title 2'));
    target.owner!.performAction(target.id, SemanticsAction.focus);
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(controller.state.selected, isEmpty);
    expect(find.text('*Title 2').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['2']);
  });

  testWidgets('page keys use whole slots in the current RTL viewport', (
    tester,
  ) async {
    controller.replaceItems([
      for (var i = 0; i < 20; i++) Choice('$i', 'Title $i', enabled: i != 1),
    ]);
    await mount(tester, rail(width: 350), direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(controller.state.active, '3');
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['6']);
    expect(controller.state.selected, isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('*Title 6').hitTestable(), findsOneWidget);

    await mount(tester, rail(width: 90), direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    expect(controller.state.active, '5');
  });

  testWidgets('Shift pages extend a vertical range across disabled rows', (
    tester,
  ) async {
    controller.replaceItems([
      for (var i = 0; i < 10; i++) Choice('$i', 'Title $i', enabled: i != 2),
    ]);
    await mount(tester, rail(axis: Axis.vertical, selection: true));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(controller.state.active, '3');
    expect(controller.state.selected, orderedEquals(['0', '1', '3']));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(controller.state.selected, orderedEquals(['0', '1']));
    expect(controller.state.anchor, '0');
  });

  testWidgets('paging can activate an unmounted destination immediately', (
    tester,
  ) async {
    await mount(tester, rail());
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(built, isNot(contains('9999')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['9999']);
    await tester.pumpAndSettle();
    expect(find.text('*Title 9999').hitTestable(), findsOneWidget);
  });

  testWidgets('releasing an old press cannot open a replacement tile', (
    tester,
  ) async {
    await mount(tester, rail());
    final press = await tester.startGesture(
      tester.getCenter(find.text('*Title 0')),
    );
    controller.replaceItems(const [Choice('0', 'Replacement')]);
    await tester.pumpAndSettle();
    await press.up();
    expect(opened, isEmpty);

    await tester.tap(find.text('*Replacement'));
    expect(opened, ['0']);
  });

  testWidgets('Right and Select cross an unbuilt gap before the next frame', (
    tester,
  ) async {
    await mount(tester, rail());
    expect(built, isNot(contains('9999')));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(opened, ['9999']);
    await tester.pumpAndSettle();

    expect(find.text('*Title 9999').hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Title 9999')),
      isSemantics(
        label: 'Title 9999',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        isFocused: true,
        hasTapAction: true,
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('*Title 0').hitTestable(), findsOneWidget);
    expect(built.length, lessThan(30));
  });

  testWidgets('Shift+Space leaves an activation-only list untouched', (
    tester,
  ) async {
    await mount(tester, rail());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(opened, isEmpty);
    expect(controller.state.revision, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    expect(opened, ['0']);
    expect(controller.state.selected, isEmpty);
  });

  testWidgets('Left advances to the physical left in RTL', (tester) async {
    await mount(tester, rail(), direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('*Title 9999')).dx,
      tester.getTopLeft(find.byType(KataList)).dx,
    );
  });

  testWidgets(
    'swapping controllers reveals a new active row at the same index',
    (tester) async {
      await mount(tester, rail());
      await tester.drag(find.byType(ListView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('*Title 0').hitTestable(), findsNothing);

      controller = SelectionController([
        for (var i = 0; i < 100; i++) Choice('new-$i', 'New $i'),
      ]);
      addTearDown(controller.dispose);
      await mount(tester, rail());
      expect(find.text('*New 0').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opened, ['new-0']);
    },
  );

  testWidgets('a retained disabled tile follows its ID through reordering', (
    tester,
  ) async {
    const first = Choice('a', 'First');
    const locked = Choice('b', 'Locked', enabled: false);
    const last = Choice('c', 'Last');
    controller.replaceItems([first, locked, last]);
    await mount(tester, rail());
    final tile = tester.element(find.text('Locked'));
    controller.replaceItems([locked, last, first]);
    await tester.pumpAndSettle();
    expect(tester.element(find.text('Locked')), same(tile));
    expect(
      tester.getTopLeft(find.text('Locked')).dx,
      tester.getTopLeft(find.byType(KataList)).dx,
    );
    expect(controller.state.active, 'a');
  });

  testWidgets('reordering reveals the same ID at its new vertical offset', (
    tester,
  ) async {
    await mount(tester, rail(axis: Axis.vertical));
    controller.replaceItems(controller.state.items.reversed);
    await tester.pumpAndSettle();
    expect(find.text('*Title 0').hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text('*Title 9999').hitTestable(), findsOneWidget);
    expect(built.length, lessThan(30));
  });

  testWidgets(
    'returning to a shelf reveals its new cursor without stealing focus',
    (tester) async {
      await mount(
        tester,
        KataFocusRegion(
          autofocus: true,
          groups: [
            KataFocusGroup(id: 'rail', child: rail(autofocus: false)),
            const KataFocusGroup(
              id: 'next',
              child: Focus(child: Text('Next')),
            ),
          ],
          builder: (_, children) => Column(children: children),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      controller.apply(const MoveActive(by: 1));
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.text('Next'))).hasPrimaryFocus,
        isTrue,
      );
      expect(built, isNot(contains('9999')));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('*Title 9999').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('a blocked arrow restores a cursor hidden by a touch scroll', (
    tester,
  ) async {
    await mount(tester, rail());
    await tester.drag(find.byType(ListView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('*Title 0').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('*Title 0').hitTestable(), findsOneWidget);
  });

  testWidgets('activation reveals a hidden row without moving the cursor', (
    tester,
  ) async {
    await mount(tester, rail());
    await tester.drag(find.byType(ListView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('*Title 0').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(opened, ['0']);
    expect(controller.state.revision, 0);
    expect(find.text('*Title 0').hitTestable(), findsOneWidget);
  });

  testWidgets('shrinking the viewport keeps the active choice fully visible', (
    tester,
  ) async {
    controller.replaceItems([
      for (var i = 0; i < 50; i++) Choice('$i', 'Title $i'),
    ]);
    await mount(tester, rail());
    controller.apply(const MoveActive(by: 2));
    await tester.pumpAndSettle();

    await mount(tester, rail(width: 150));
    expect(
      tester.getTopRight(find.text('*Title 2')).dx,
      tester.getTopRight(find.byType(KataList)).dx,
    );
  });
}
