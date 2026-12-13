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
              autofocus: true,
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
}
