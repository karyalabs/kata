import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  const left = LogicalKeyboardKey.arrowLeft;
  const right = LogicalKeyboardKey.arrowRight;
  const up = LogicalKeyboardKey.arrowUp;
  const down = LogicalKeyboardKey.arrowDown;

  late GroupedCursor cursor;
  final opened = <GroupedLocation>[];
  final built = <String>{};

  ChoiceGroup column(int index) {
    return ChoiceGroup(
      id: '$index',
      label: 'Column $index',
      items: [
        for (var task = 0; task < 100; task++)
          Choice(
            '$task',
            'Task $task',
            enabled: (index == 0 || index == 99) && (task == 0 || task == 99),
          ),
      ],
    );
  }

  setUp(() {
    opened.clear();
    built.clear();
    cursor = GroupedCursor(List.generate(100, column));
    addTearDown(cursor.dispose);
  });

  Future<void> mount(
    WidgetTester tester, {
    Axis axis = Axis.horizontal,
    Axis? pageAxis,
    double headerExtent = 0,
    FocusNode? focusNode,
    TextDirection direction = TextDirection.ltr,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: KataGroupedList(
              cursor: cursor,
              groupAxis: axis,
              pageAxis: pageAxis,
              groupBuilder: headerExtent == 0
                  ? null
                  : (_, _, items) => Padding(
                      padding: EdgeInsets.only(top: headerExtent),
                      child: items,
                    ),
              focusNode: focusNode,
              autofocus: focusNode == null,
              groupExtent: 180,
              itemExtent: 100,
              onActivate: opened.add,
              itemBuilder: (_, group, task, {required active}) {
                final id = '${group.id}/${task.id}';
                built.add(id);
                return Text(active ? '*$id' : id);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> replaceTarget(
    WidgetTester tester, {
    required bool swapCursor,
  }) async {
    if (swapCursor) {
      // Reuse even the same group instances to isolate cursor identity.
      cursor = GroupedCursor(cursor.groups);
      addTearDown(cursor.dispose);
      await mount(tester);
      return;
    }

    cursor.replaceGroups([cursor.groups.first, column(99)]);
    await tester.pumpAndSettle();
  }

  testWidgets('item pages measure below the heading and adapt to resize', (
    tester,
  ) async {
    cursor.replaceGroups([
      ChoiceGroup(
        id: 'a',
        label: 'Tasks',
        items: [
          for (var i = 0; i < 10; i++) Choice('$i', 'Task $i', enabled: i != 1),
        ],
      ),
    ]);
    await mount(tester, pageAxis: Axis.vertical, headerExtent: 60);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(cursor.active, (groupId: 'a', itemId: '2'));

    // With 60 pixels left for cards, page by the minimum of one.
    await tester.binding.setSurfaceSize(const Size(400, 120));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(cursor.active, (groupId: 'a', itemId: '3'));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(find.text('*a/2').hitTestable(), findsOneWidget);
  });

  testWidgets('RTL item pages advance in reading order on a shelf', (
    tester,
  ) async {
    cursor.replaceGroups([
      ChoiceGroup(
        id: 'a',
        label: 'Shelf',
        items: [for (var i = 0; i < 12; i++) Choice('$i', 'Title $i')],
      ),
    ]);
    await mount(
      tester,
      axis: Axis.vertical,
      pageAxis: Axis.horizontal,
      direction: TextDirection.rtl,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened.single, (groupId: 'a', itemId: '4'));
    await tester.pumpAndSettle();
    expect(find.text('*a/4').hitTestable(), findsOneWidget);
  });

  testWidgets('a page uses the previous viewport until a new column mounts', (
    tester,
  ) async {
    cursor.replaceGroups([
      ...cursor.groups.take(99),
      ChoiceGroup(
        id: '99',
        label: 'Last column',
        items: [for (var i = 0; i < 10; i++) Choice('$i', 'Task $i')],
      ),
    ]);
    await mount(tester, pageAxis: Axis.vertical, headerExtent: 60);
    await tester.sendKeyEvent(right);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened.single, (groupId: '99', itemId: '2'));
    expect(built, isNot(contains('99/2')));
    await tester.pumpAndSettle();
    expect(find.text('*99/2').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'RTL board pages by two columns and restores the remembered card',
    (tester) async {
      cursor.replaceGroups([
        for (var i = 0; i < 6; i++)
          ChoiceGroup(
            id: '$i',
            label: 'Column $i',
            items: const [Choice('0', 'First'), Choice('1', 'Second')],
          ),
      ]);
      await mount(tester, direction: TextDirection.rtl);
      await tester.sendKeyEvent(down);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      expect(cursor.active, (groupId: '2', itemId: '0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opened.single, (groupId: '0', itemId: '1'));
      await tester.pumpAndSettle();
      expect(find.text('*0/1').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('paging a shelf skips unavailable groups before layout', (
    tester,
  ) async {
    await mount(tester, axis: Axis.vertical);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(opened.single, (groupId: '99', itemId: '0'));
    expect(built, isNot(contains('99/0')));
    await tester.pumpAndSettle();
    expect(find.text('*99/0').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'a task board can activate an unmounted destination before layout',
    (tester) async {
      await mount(tester);
      expect(built, isNot(contains('99/99')));
      await tester.sendKeyEvent(right);
      await tester.sendKeyEvent(down);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(opened, [(groupId: '99', itemId: '99')]);
      await tester.pumpAndSettle();
      expect(find.text('*99/99').hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Column 99, Task 99')),
        isSemantics(isButton: true, isFocused: true, hasTapAction: true),
      );
      expect(built.length, lessThan(200));
    },
  );

  testWidgets(
    'End uses the new column before layout and skips disabled edges',
    (tester) async {
      cursor.replaceGroups([
        column(0),
        ChoiceGroup(
          id: 'review',
          label: 'Review',
          items: [
            for (var i = 0; i < 1000; i++)
              Choice('$i', 'Task $i', enabled: i > 0 && i < 999),
          ],
        ),
      ]);
      await mount(tester);
      expect(built, isNot(contains('review/998')));

      await tester.sendKeyEvent(right);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.numpadEnter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.numpadEnter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.numpadEnter);
      expect(opened, [(groupId: 'review', itemId: '998')]);
      await tester.pumpAndSettle();

      expect(find.text('*review/998').hitTestable(), findsOneWidget);
      expect(built.length, lessThan(100));
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(find.text('*review/1').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('Home and End follow item order in RTL and remember each row', (
    tester,
  ) async {
    await mount(tester, axis: Axis.vertical, direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.text('*0/99').hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(down);
    expect(cursor.active, (groupId: '99', itemId: '0'));
    await tester.sendKeyEvent(up);
    expect(cursor.active, (groupId: '0', itemId: '99'));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text('*0/0').hitTestable(), findsOneWidget);
  });

  for (final (name, key, offset) in [
    (
      'Select in a scrolled column',
      LogicalKeyboardKey.select,
      const Offset(0, -850),
    ),
    (
      'Space on a scrolled board',
      LogicalKeyboardKey.space,
      const Offset(-850, 0),
    ),
  ]) {
    testWidgets('$name reveals the active task', (tester) async {
      await mount(tester);
      final changes = <GroupedLocation?>[];
      final subscription = cursor.transitions.listen(
        (_) => changes.add(cursor.active),
      );
      addTearDown(subscription.cancel);
      await tester.drag(find.text('*0/0'), offset);
      await tester.pumpAndSettle();
      expect(find.text('*0/0', skipOffstage: false), findsNothing);

      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();

      expect(opened, [(groupId: '0', itemId: '0')]);
      expect(changes, isEmpty);
      expect(find.text('*0/0').hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Column 0, Task 0')),
        isSemantics(isButton: true, isFocused: true, hasTapAction: true),
      );
    });
  }

  testWidgets('modified boundary and activation keys stay with the host', (
    tester,
  ) async {
    await mount(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.end), isFalse);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter), isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(cursor.active, (groupId: '0', itemId: '0'));
    expect(opened, isEmpty);
  });

  testWidgets('each column restores its task after eviction', (tester) async {
    await mount(tester);
    await tester.sendKeyEvent(down);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(right);
    await tester.pumpAndSettle();
    expect(find.text('0/99', skipOffstage: false), findsNothing);
    expect(find.text('*99/0').hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(left);
    await tester.pumpAndSettle();
    expect(find.text('*0/99').hitTestable(), findsOneWidget);
  });

  testWidgets('RTL reverses horizontal group travel and preserves Down', (
    tester,
  ) async {
    await mount(tester, direction: TextDirection.rtl);
    await tester.sendKeyEvent(left);
    await tester.sendKeyEvent(down);
    await tester.pumpAndSettle();
    expect(find.text('*99/99').hitTestable(), findsOneWidget);
  });

  testWidgets('vertical groups recover after reordering both axes', (
    tester,
  ) async {
    await mount(tester, axis: Axis.vertical);
    await tester.sendKeyEvent(down);
    await tester.sendKeyEvent(right);
    await tester.pumpAndSettle();
    expect(find.text('*99/99').hitTestable(), findsOneWidget);
    cursor.replaceGroups([
      ChoiceGroup(
        id: '99',
        label: 'Reordered',
        items: cursor.groups.last.items.reversed,
      ),
      cursor.groups.first,
    ]);
    await tester.pumpAndSettle();
    expect(find.text('*99/99').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(up);
    expect(cursor.active, (groupId: '99', itemId: '99'));
  });

  testWidgets('semantic focus enters a card without activating it', (
    tester,
  ) async {
    cursor.replaceGroups([column(0), column(99)]);
    await mount(tester);
    primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('*0/0'), findsNothing);

    final destination = find.bySemanticsLabel('Column 99, Task 0');
    final target = tester.getSemantics(destination);
    expect(target, isSemantics(isFocusable: true, hasFocusAction: true));

    target.owner!.performAction(target.id, SemanticsAction.focus);
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(cursor.active, (groupId: '99', itemId: '0'));
    expect(tester.getSemantics(destination), isSemantics(isFocused: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, [(groupId: '99', itemId: '0')]);
  });

  testWidgets('a host can withhold input focus without disabling taps', (
    tester,
  ) async {
    final node = FocusNode(canRequestFocus: false);
    addTearDown(node.dispose);
    await mount(tester, focusNode: node);
    final card = tester.getSemantics(find.bySemanticsLabel('Column 0, Task 0'));

    expect(
      card,
      isSemantics(
        isFocusable: false,
        hasFocusAction: false,
        hasTapAction: true,
      ),
    );
    card.owner!.performAction(card.id, SemanticsAction.tap);
    expect(opened, [(groupId: '0', itemId: '0')]);
    expect(node.hasFocus, isFalse);
  });

  testWidgets('disabled cards offer neither input focus nor activation', (
    tester,
  ) async {
    await mount(tester);
    final disabled = tester.getSemantics(
      find.bySemanticsLabel('Column 0, Task 1'),
    );
    expect(
      disabled,
      isSemantics(
        isFocusable: false,
        hasFocusAction: false,
        hasTapAction: false,
      ),
    );
  });

  testWidgets(
    'semantic focus ignores a replaced card before and after layout',
    (tester) async {
      cursor.replaceGroups([column(0), column(99)]);
      await mount(tester);
      final old = tester.getSemantics(
        find.bySemanticsLabel('Column 99, Task 0'),
      );
      final owner = old.owner!;
      final before = cursor.active;
      cursor.replaceGroups([column(0), column(99)]);

      owner.performAction(old.id, SemanticsAction.focus);
      expect(cursor.active, before);
      await tester.pumpAndSettle();
      owner.performAction(old.id, SemanticsAction.focus);
      expect(cursor.active, before);
      expect(opened, isEmpty);
    },
  );

  testWidgets('pointer activation uses both IDs and skips disabled items', (
    tester,
  ) async {
    cursor.replaceGroups([column(0), column(99)]);
    await mount(tester);
    await tester.tap(find.text('99/1'));
    await tester.tap(find.text('99/0'));
    await tester.pumpAndSettle();
    expect(opened, [(groupId: '99', itemId: '0')]);
    expect(find.text('*99/0'), findsOneWidget);
  });

  testWidgets(
    'a reused group keeps its semantic action across unrelated updates',
    (tester) async {
      cursor.replaceGroups([column(0), column(99)]);
      await mount(tester);
      final target = tester.getSemantics(
        find.bySemanticsLabel('Column 99, Task 0'),
      );
      final owner = target.owner!;

      cursor.replaceGroups([column(0), cursor.groups.last]);
      await tester.pumpAndSettle();
      owner.performAction(target.id, SemanticsAction.tap);

      expect(opened, [(groupId: '99', itemId: '0')]);
    },
  );

  for (final swapCursor in [false, true]) {
    final change = swapCursor ? 'cursor swap' : 'group refresh';
    testWidgets('pending tap cannot activate reused IDs after a $change', (
      tester,
    ) async {
      cursor.replaceGroups([column(0), column(99)]);
      await mount(tester);
      final tap = await tester.startGesture(
        tester.getCenter(find.text('99/0')),
      );
      await replaceTarget(tester, swapCursor: swapCursor);
      await tap.up();
      await tester.pumpAndSettle();

      expect(opened, isEmpty);
      expect(cursor.active, (groupId: '0', itemId: '0'));

      await tester.tap(find.text('99/0'));
      expect(opened, [(groupId: '99', itemId: '0')]);
    });

    testWidgets('old semantic tap cannot activate reused IDs after a $change', (
      tester,
    ) async {
      cursor.replaceGroups([column(0), column(99)]);
      await mount(tester);
      final old = tester.getSemantics(
        find.bySemanticsLabel('Column 99, Task 0'),
      );
      final owner = old.owner!;
      await replaceTarget(tester, swapCursor: swapCursor);
      owner.performAction(old.id, SemanticsAction.tap);
      await tester.pumpAndSettle();

      expect(opened, isEmpty);
      expect(cursor.active, (groupId: '0', itemId: '0'));

      final current = tester.getSemantics(
        find.bySemanticsLabel('Column 99, Task 0'),
      );
      owner.performAction(current.id, SemanticsAction.tap);
      expect(opened, [(groupId: '99', itemId: '0')]);
    });
  }
}
