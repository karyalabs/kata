import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';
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
      tester.getSemantics(find.bySemanticsLabel('Task board')),
      isSemantics(isHeader: true),
    );
    final back = tester.getSemantics(find.bySemanticsLabel('Back to lab'));
    expect(back, isSemantics(isButton: true, isLiveRegion: false));
    expect(back.childrenCount, 0);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Add keyboard shortcuts moved to In progress.'),
      ),
      isSemantics(isLiveRegion: true, isButton: false),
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

  testWidgets('task hints follow a move and describe the return from Done', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => const TaskBoard(),
      ),
    );
    await tester.pumpAndSettle();
    final cursor = tester
        .widget<KataGroupedList>(find.byType(KataGroupedList))
        .cursor;
    final review = tester.getSemantics(
      find.bySemanticsLabel('Review, Update examples'),
    );
    expect(review, isSemantics(hint: 'Move to Done.'));

    review.owner!.performAction(review.id, SemanticsAction.focus);
    await tester.pumpAndSettle();
    expect(cursor.active, (groupId: '2', itemId: 'K-120'));
    final revision = cursor.revision;
    review.owner!.performAction(review.id, SemanticsAction.tap);
    await tester.pumpAndSettle();

    expect(cursor.revision, revision + 1);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Done, Update examples')),
      isSemantics(isFocused: true, hint: 'Move to Backlog.'),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Review, 1 task')),
      isSemantics(isHeader: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Done, 3 tasks')),
      isSemantics(isHeader: true),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Backlog, Update examples')),
      isSemantics(isFocused: true, hint: 'Move to In progress.'),
    );
  });

  testWidgets('Page Down advances a page of tasks within Backlog', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1112, 552));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => const TaskBoard(),
      ),
    );
    await tester.pumpAndSettle();

    // Three complete cards fit beneath the column heading.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Check contrast moved to In progress.'), findsOneWidget);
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
