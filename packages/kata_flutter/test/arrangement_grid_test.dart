import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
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

// With [handles], each tile has a 20 pixel handle in its bottom right corner.
// With [scale], the board is shown at another size.
Future<void> mountBoard(
  WidgetTester tester,
  Arrangement arrangement, {
  bool editable = true,
  bool handles = false,
  double scale = 1,
}) => tester.pumpWidget(
  WidgetsApp(
    color: const Color(0xffffffff),
    builder: (_, _) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400 * scale,
        height: 300,
        // Focus starts in the board, so Tab reaches the first tile.
        child: FocusScope(
          autofocus: true,
          child: SingleChildScrollView(
            child: FittedBox(
              child: SizedBox(
                width: 400,
                child: KataArrangementGrid(
                  controller: arrangement,
                  rowHeight: 100,
                  gap: 0,
                  editable: editable,
                  tileBuilder:
                      (
                        _,
                        tile, {
                        required focused,
                        required grabbed,
                        proposal,
                      }) => Stack(
                        children: [
                          Text('${tile.label}${grabbed ? ' grabbed' : ''}'),
                          if (handles)
                            Align(
                              alignment: Alignment.bottomRight,
                              child: const KataArrangementResizeHandle(
                                child: SizedBox.square(dimension: 20),
                              ),
                            ),
                        ],
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Arrangement listOf(int count) =>
    Arrangement.list([for (var i = 0; i < count; i++) Choice('$i', 'Item $i')]);

// A list in rows of 100 pixels, for tests that build their own page.
Widget rowsOf(
  Arrangement list, {
  Key? key,
  bool editable = true,
  ValueChanged<ArrangementTile>? onActivate,
  Widget? child,
}) => KataArrangementGrid(
  key: key,
  controller: list,
  rowHeight: 100,
  gap: 0,
  editable: editable,
  onActivate: onActivate,
  tileBuilder: (_, tile, {required focused, required grabbed, proposal}) =>
      child ?? Text(tile.label),
);

Future<TestGesture> longPress(WidgetTester tester, Offset position) async {
  final gesture = await tester.startGesture(position);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  return gesture;
}

Offset topOf(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text));

Iterable<String> spoken(WidgetTester tester) =>
    tester.takeAnnouncements().map((announcement) => announcement.message);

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

    final gesture = await longPress(tester, const Offset(210, 10));
    expect(find.text('Inbox grabbed'), findsOneWidget);
    // Past the left edge the tile stops at column one.
    await gesture.moveBy(const Offset(-100, 0));
    await gesture.moveBy(const Offset(-160, 140));
    await gesture.up();
    await tester.pump();

    expect(arrangement.state.grabbed, isNull);
    expect(
      arrangement.state.tiles.last.placement,
      const GridPlacement(column: 0, row: 1, width: 2),
    );
    // Not the cells between, which a finger crosses faster than speech.
    expect(spoken(tester), [
      'Inbox grabbed at row 1, column 3. 2 columns wide.',
      'Inbox moved to row 2, column 1. 2 columns wide.',
    ]);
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

    final gesture = await longPress(tester, const Offset(10, 10));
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

  testWidgets('should give a touch on the handle to the handle alone', (
    tester,
  ) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    // Tall enough for the page to scroll.
    arrangement.replaceTiles([
      ...arrangement.state.tiles,
      const ArrangementTile(
        id: 'notes',
        label: 'Notes',
        placement: GridPlacement(column: 0, row: 5),
      ),
    ]);
    await mountBoard(tester, arrangement, handles: true);
    GridPlacement weather() => arrangement.state.tiles.first.placement;
    final handle = find.byType(KataArrangementResizeHandle).first;

    await tester.drag(handle, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(
      weather(),
      const GridPlacement(column: 0, row: 0, width: 2, height: 2),
    );
    expect(topOf(tester, 'Weather'), Offset.zero);

    // Holding still first does not turn it into a move of the tile.
    final gesture = await longPress(tester, tester.getCenter(handle));
    await gesture.moveBy(const Offset(-100, -100));
    await gesture.up();
    expect(weather(), const GridPlacement(column: 0, row: 0));
  });

  testWidgets('should resize only the tile it started on, or nothing', (
    tester,
  ) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    final tiles = arrangement.state.tiles;
    await mountBoard(tester, arrangement, handles: true);
    final handle = tester.getCenter(
      find.byType(KataArrangementResizeHandle).first,
    );

    var gesture = await tester.startGesture(handle);
    await gesture.moveBy(const Offset(0, 100));
    expect(arrangement.state.proposal!.height, 2);
    await gesture.cancel();
    expect(arrangement.state.grabbed, isNull);
    expect(arrangement.state.tiles, tiles);

    gesture = await tester.startGesture(handle);
    arrangement
      ..apply(const Cancel())
      ..apply(const Grab('inbox'));
    await gesture.moveBy(const Offset(0, 100));
    await gesture.up();
    expect(arrangement.state.grabbed, 'inbox');
    expect(arrangement.state.proposal, tiles.last.placement);
    arrangement.apply(const Cancel());

    gesture = await tester.startGesture(handle);
    await gesture.moveBy(const Offset(0, 100));
    await mountBoard(tester, arrangement, editable: false);
    await gesture.up();
    expect(arrangement.state.grabbed, isNull);
    expect(arrangement.state.tiles, tiles);
  });

  testWidgets('should stay under the finger when an ancestor scales it', (
    tester,
  ) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement, handles: true, scale: .5);

    var gesture = await longPress(tester, const Offset(10, 10));
    await gesture.moveBy(const Offset(7, 50));
    await tester.pump();
    expect(topOf(tester, 'Weather grabbed'), const Offset(7, 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(arrangement.state.tiles.first.placement.row, 1);

    // Weather is now the lower of the two.
    gesture = await tester.startGesture(
      tester.getCenter(find.byType(KataArrangementResizeHandle).last),
    );
    await gesture.moveBy(const Offset(0, 50));
    await gesture.up();
    expect(arrangement.state.tiles.first.placement.height, 2);
  });

  testWidgets('should scroll near an edge with the tile under the finger', (
    tester,
  ) async {
    final list = listOf(8);
    addTearDown(list.dispose);
    await mountBoard(tester, list);

    // The page is 300 pixels tall and shows three of the eight items.
    var gesture = await longPress(tester, const Offset(10, 10));
    await gesture.moveTo(const Offset(10, 290));
    await tester.pumpAndSettle();
    expect(topOf(tester, 'Item 0 grabbed'), const Offset(0, 280));
    expect(topOf(tester, 'Item 7').dy, 100);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(list.state.tiles.last.id, '0');

    // A grid that shrank under a finger moving up would pull the page along.
    final arrangement = Arrangement.grid(
      columns: 1,
      tiles: [
        for (final (id, row) in [('top', 0), ('low', 4)])
          ArrangementTile(
            id: id,
            label: id,
            placement: GridPlacement(column: 0, row: row),
          ),
      ],
    );
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);
    await tester.pumpAndSettle();
    final low = topOf(tester, 'low');
    gesture = await longPress(tester, low + const Offset(10, 60));
    await gesture.moveBy(const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(topOf(tester, 'low grabbed'), low - const Offset(0, 150));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('should scroll the page around a list that does not scroll', (
    tester,
  ) async {
    final list = listOf(8);
    addTearDown(list.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => SingleChildScrollView(
          child: ListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [rowsOf(list)],
          ),
        ),
      ),
    );

    final gesture = await longPress(tester, const Offset(10, 10));
    await gesture.moveTo(const Offset(10, 590));
    await tester.pumpAndSettle();
    await gesture.up();
    expect(list.state.tiles.last.id, '0');
    await tester.pumpAndSettle();
  });

  testWidgets('should scroll the page when the inner edge is off screen', (
    tester,
  ) async {
    final list = listOf(12);
    addTearDown(list.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.only(top: 100),
            child: SizedBox(
              height: 700,
              child: SingleChildScrollView(child: rowsOf(list)),
            ),
          ),
        ),
      ),
    );

    final gesture = await longPress(tester, const Offset(10, 110));
    await gesture.moveTo(const Offset(10, 595));
    await tester.pumpAndSettle();
    await gesture.up();
    expect(list.state.tiles.last.id, '0');
    await tester.pumpAndSettle();
  });

  testWidgets('should keep a drag when the grid moves to another page', (
    tester,
  ) async {
    final list = listOf(12);
    addTearDown(list.dispose);
    final key = GlobalKey();
    Widget page(String name) => WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => ListView(
        key: ValueKey(name),
        children: [rowsOf(list, key: key)],
      ),
    );
    await tester.pumpWidget(page('portrait'));
    final gesture = await longPress(tester, const Offset(10, 10));
    await tester.pumpWidget(page('landscape'));
    await gesture.moveTo(const Offset(10, 595));
    await tester.pumpAndSettle();
    await gesture.up();
    expect(list.state.tiles.last.id, '0');
    await tester.pumpAndSettle();
  });

  testWidgets('should open a tile by tap, Enter and screen reader', (
    tester,
  ) async {
    final list = listOf(2);
    addTearDown(list.dispose);
    final opened = <String>[];
    Widget page({required bool editable}) => WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => FocusScope(
        autofocus: true,
        child: rowsOf(
          list,
          editable: editable,
          onActivate: (tile) => opened.add(tile.id),
        ),
      ),
    );
    await tester.pumpWidget(page(editable: true));

    await tester.tap(find.text('Item 1'));
    tester.semantics.tap(find.semantics.byLabel('Item 1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['1', '1', '0']);

    // Space still picks it up, and Enter then puts it down.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(list.state.grabbed, '0');
    await tester.pump();
    await tester.tap(find.text('Item 1'));
    expect(opened, ['1', '1', '0'], reason: 'nothing opens over a held tile');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(list.state.grabbed, isNull);

    await tester.pumpWidget(page(editable: false));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(opened, ['1', '1', '0', '0']);
  });

  testWidgets('should let a screen reader use controls when not editable', (
    tester,
  ) async {
    final level = Level([LevelItem(id: 'light', label: 'Light', value: 0.5)]);
    final lists = [listOf(1), listOf(1)];
    addTearDown(level.dispose);
    for (final list in lists) {
      addTearDown(list.dispose);
    }
    final light = KataLevelControl(
      controller: level,
      id: 'light',
      builder: (_, _, _, {required focused, required grabbed}) =>
          const SizedBox.expand(),
    );
    Widget page({required bool editable}) => WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => Column(
        children: [
          for (final (index, list) in lists.indexed)
            rowsOf(list, editable: editable, child: index == 0 ? light : null),
        ],
      ),
    );
    await tester.pumpWidget(page(editable: true));
    expect(find.semantics.byAction(SemanticsAction.increase), findsNothing);

    await tester.pumpWidget(page(editable: false));
    expect(find.semantics.byAction(SemanticsAction.increase), findsOne);
    // Each board is read to its end before the next one.
    expect(
      [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          node.label,
      ],
      ['', 'Light', 'Item 0'],
    );
  });

  testWidgets('should finish a drag while the host changes what a tap does', (
    tester,
  ) async {
    final list = listOf(3);
    addTearDown(list.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => StreamBuilder(
          stream: list.transitions,
          builder: (_, _) => rowsOf(
            list,
            onActivate: list.state.grabbed == null ? (_) {} : null,
          ),
        ),
      ),
    );
    final gesture = await longPress(tester, const Offset(10, 10));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 100));
    await gesture.up();
    expect(list.state.grabbed, isNull);
    expect(list.state.tiles[1].id, '0');
    await tester.pumpAndSettle();
  });

  testWidgets('should announce a move made by a button', (tester) async {
    final list = listOf(3);
    addTearDown(list.dispose);
    await mountBoard(tester, list);
    list.apply(const Nudge(dy: 1, id: '0'), origin: Origin.pointer);
    expect(tester.takeAnnouncements().map((said) => said.message), [
      'Item 0 moved to position 2 of 3.',
    ]);
  });

  testWidgets('should cancel a mouse drag with Escape', (tester) async {
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);

    final mouse = await tester.startGesture(
      const Offset(210, 10),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await mouse.moveBy(const Offset(0, 100));
    expect(arrangement.state.grabbed, 'inbox');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await mouse.up();
    expect(arrangement.state.grabbed, isNull);
    expect(arrangement.state['inbox']!.placement.row, 0);
  });

  testWidgets('should scroll a tile moved by keys into view', (tester) async {
    final list = listOf(8);
    addTearDown(list.dispose);
    await mountBoard(tester, list);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);

    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.pumpAndSettle();
    expect(topOf(tester, 'Item 0 grabbed').dy, 200);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(topOf(tester, 'Item 0').dy, 0);
  });

  testWidgets('should say an edge once and keep a held Escape to itself', (
    tester,
  ) async {
    final list = listOf(2);
    addTearDown(list.dispose);
    await mountBoard(tester, list);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    tester.takeAnnouncements();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    expect(spoken(tester), [
      'Item 0 at position 2 of 2.',
      'Item 0 is at the bottom.',
    ]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    expect(list.state.grabbed, isNull);
    expect(await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape), isTrue);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
  });

  testWidgets('should let go and ignore touch when it stops being editable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final arrangement = board();
    addTearDown(arrangement.dispose);
    await mountBoard(tester, arrangement);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(arrangement.state.grabbed, 'weather');

    await mountBoard(tester, arrangement, editable: false);
    expect(arrangement.state.grabbed, isNull);
    final gesture = await longPress(tester, const Offset(10, 10));
    expect(arrangement.state.grabbed, isNull);
    await gesture.up();

    arrangement.replaceTiles([
      ArrangementTile(
        id: 'weather',
        label: 'Weather',
        placement: arrangement.state.tiles.first.placement,
        enabled: false,
      ),
    ]);
    await tester.pump();
    expect(
      tester.getSemantics(find.text('Weather')),
      isSemantics(hasEnabledState: true, isEnabled: false, isFocusable: false),
    );
    handle.dispose();
  });
}
