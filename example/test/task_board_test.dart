import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';
import 'package:kata_lab/task_board.dart';

void main() {
  testWidgets('a moved task retains semantic focus in the destination column', (
    tester,
  ) async {
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.text('Add keyboard shortcuts moved to In progress.'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('In progress, Add keyboard shortcuts'),
      ),
      isSemantics(isFocused: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TaskBoard), findsNothing);
  });

  testWidgets('End and keypad Enter advance the last backlog task', (
    tester,
  ) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => const TaskBoard(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pumpAndSettle();

    expect(find.text('Test large text moved to In progress.'), findsOneWidget);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('In progress, Test large text'),
      ),
      isSemantics(isFocused: true),
    );
  });

  testWidgets('a narrow board reveals the next column with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const TaskBoard(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Document the API').hitTestable(), findsOneWidget);
  });
}
