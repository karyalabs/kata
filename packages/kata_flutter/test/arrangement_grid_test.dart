import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

// A four-column board 400 pixels wide: each cell is 100 by 100.
Arrangement board() => Arrangement.grid(
  columns: 4,
  tiles: const [
    ArrangementTile(
      id: 'weather',
      label: 'Weather',
      placement: GridPlacement(column: 0, row: 0, width: 2),
    ),
    ArrangementTile(
      id: 'inbox',
      label: 'Inbox',
      placement: GridPlacement(column: 2, row: 0, width: 2),
    ),
  ],
);

Future<void> mountBoard(WidgetTester tester, Arrangement arrangement) async {
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          // Focus starts in the board, so Tab reaches the first tile.
          child: FocusScope(
            autofocus: true,
            child: KataArrangementGrid(
              controller: arrangement,
              rowHeight: 100,
              gap: 0,
              tileBuilder: (
                _,
                tile, {
                required focused,
                required grabbed,
                proposal,
              }) => Text('${tile.label}${grabbed ? ' grabbed' : ''}'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('should grab, nudge and drop a focused tile by keyboard', (
    tester,
  ) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);

    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(arrangement.state.grabbed, isNull);
    expect(
      arrangement.state.tiles.first.placement,
      const GridPlacement(column: 0, row: 1, width: 2),
    );
    expect(
      tester.takeAnnouncements().map((a) => a.message).last,
      'Weather moved to row 2, column 1. 2 columns wide.',
    );
  });

  testWidgets('should move a tile by whole cells with a long press drag', (
    tester,
  ) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Inbox')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(find.text('Inbox grabbed'), findsOneWidget);
    // Past the left edge the tile stops at column one.
    await gesture.moveBy(const Offset(-260, 140));
    await gesture.up();
    await tester.pump();

    expect(arrangement.state.grabbed, isNull);
    expect(
      arrangement.state.tiles.last.placement,
      const GridPlacement(column: 0, row: 1, width: 2),
    );
  });

  testWidgets('should follow the finger while the others make room', (
    tester,
  ) async {
    final list = Arrangement.list(const [
      Choice('news', 'News'),
      Choice('mail', 'Mail'),
      Choice('music', 'Music'),
    ]);
    addTearDown(list.dispose);
    await mountBoard(tester, list);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('News')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(7, 90));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('News grabbed')), const Offset(7, 90));
    expect(tester.getTopLeft(find.text('Mail')), Offset.zero);
    expect(list.state.tiles.first.id, 'news');

    // The system takes the touch away, for a call or a system gesture.
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(list.state.grabbed, isNull);
    expect(tester.getTopLeft(find.text('News')), Offset.zero);
    expect(tester.getTopLeft(find.text('Mail')), const Offset(0, 100));
  });

  testWidgets('should resize a tile in one step from a semantics action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);

    final node = tester.getSemantics(find.text('Weather'));
    expect(node.label, 'Weather');
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Taller'),
      ),
    );
    await tester.pump();

    expect(arrangement.state.grabbed, isNull);
    expect(
      arrangement.state.tiles.first.placement,
      const GridPlacement(column: 0, row: 0, width: 2, height: 2),
    );
    expect(tester.takeAnnouncements().map((a) => a.message), [
      'Weather moved to row 1, column 1. 2 columns wide, 2 rows tall.',
    ]);
    handle.dispose();
  });
}
