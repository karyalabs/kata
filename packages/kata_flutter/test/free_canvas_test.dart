import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

const moonStart = FreePlacement(x: 0, y: 0, width: 100, height: 100);

FreeArrangement sky() {
  final arrangement = FreeArrangement(
    width: 400,
    height: 400,
    items: const [
      FreeItem(id: 'moon', label: 'Moon', placement: moonStart),
      FreeItem(
        id: 'star',
        label: 'Star',
        placement: FreePlacement(x: 300, y: 0, width: 100, height: 100),
      ),
    ],
  );
  addTearDown(arrangement.dispose);
  return arrangement;
}

Future<void> mountCanvas(
  WidgetTester tester,
  FreeArrangement arrangement, {
  bool immediateDrag = false,
  TextDirection direction = TextDirection.ltr,
}) => tester.pumpWidget(
  WidgetsApp(
    color: const Color(0xffffffff),
    builder: (_, _) => Directionality(
      textDirection: direction,
      child: Align(
        alignment: Alignment.topLeft,
        // Focus starts on the canvas, so Tab reaches the first item. The
        // short viewport makes the page scrollable.
        child: FocusScope(
          autofocus: true,
          child: SizedBox(
            width: 400,
            height: 300,
            child: SingleChildScrollView(
              child: KataFreeCanvas(
                controller: arrangement,
                immediateDrag: immediateDrag,
                itemBuilder: (_, item, {required focused, required grabbed}) =>
                    Center(child: Text(item.label)),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<TestGesture> longPress(WidgetTester tester, String label) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  return gesture;
}

Iterable<String> spoken(WidgetTester tester) =>
    tester.takeAnnouncements().map((announcement) => announcement.message);

void main() {
  testWidgets('should stay with the finger and speak only grab and drop', (
    tester,
  ) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);

    final gesture = await longPress(tester, 'Moon');
    // Past the left edge and back, the finger is on the same spot again.
    await gesture.moveBy(const Offset(-90, 0));
    expect(arrangement.state.proposal, moonStart);
    await gesture.moveBy(const Offset(90, 0));
    await gesture.moveBy(const Offset(150, 150));
    await gesture.up();

    expect(arrangement.state.grabbed, isNull);
    expect(
      arrangement.state['moon']!.placement,
      const FreePlacement(x: 150, y: 150, width: 100, height: 100),
    );
    expect(spoken(tester), [
      'Moon grabbed at the upper left.',
      'Moon moved to the center.',
    ]);
  });

  testWidgets('should leave a drag without a long press to a scroll view '
      'unless it is immediate', (tester) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);
    await tester.drag(find.text('Moon'), const Offset(0, -40));
    expect(arrangement.state['moon']!.placement, moonStart);
    expect(tester.getTopLeft(find.byType(KataFreeCanvas)).dy, lessThan(0));

    await mountCanvas(tester, arrangement, immediateDrag: true);
    await tester.drag(find.text('Moon'), const Offset(0, 60));
    expect(arrangement.state['moon']!.placement.y, 60);
  });

  testWidgets('should scale and move with two fingers in one change', (
    tester,
  ) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);

    final first = await tester.startGesture(const Offset(30, 50));
    final second = await tester.startGesture(const Offset(70, 50));
    expect(arrangement.state.grabbed, 'moon');
    // Twice as far apart, with the middle moved from x 50 to 150.
    await first.moveTo(const Offset(110, 50));
    await second.moveTo(const Offset(190, 50));
    expect(arrangement.state.proposal!.width, closeTo(200, 0.001));
    expect(arrangement.state.proposal!.centerX, closeTo(150, 0.001));

    // The remaining finger still holds the item, even when it lifts
    // without moving again.
    await first.up();
    expect(arrangement.state.grabbed, 'moon');
    await second.up();
    expect(arrangement.state.grabbed, isNull);
    expect(spoken(tester).length, 2);
  });

  testWidgets('should put the item back when the pointer is cancelled', (
    tester,
  ) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);

    final gesture = await longPress(tester, 'Moon');
    await gesture.moveBy(const Offset(100, 100));
    await gesture.cancel();

    expect(arrangement.state.grabbed, isNull);
    expect(arrangement.state['moon']!.placement, moonStart);
  });

  testWidgets('should read from the right in RTL but move as arrows point', (
    tester,
  ) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement, direction: TextDirection.rtl);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(arrangement.state.grabbed, 'star');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(arrangement.state['star']!.placement.x, 291);
    // The grab, both steps and the drop.
    expect(spoken(tester).length, 4);
  });

  testWidgets('should move in one step from a semantics action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final arrangement = sky();
    await mountCanvas(tester, arrangement);

    void perform(String action) {
      final node = tester.getSemantics(find.text('Moon'));
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: action),
        ),
      );
    }

    perform('Move right');
    expect(arrangement.state.grabbed, isNull);
    expect(arrangement.state['moon']!.placement.x, 40);
    expect(spoken(tester), ['Moon moved within the upper left.']);

    perform('Move up');
    expect(arrangement.state.grabbed, isNull);
    expect(spoken(tester), ['Moon is at the top edge.']);
    handle.dispose();
  });

  testWidgets('should stay cancelled until every finger has lifted', (
    tester,
  ) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);

    final first = await tester.startGesture(const Offset(30, 50));
    final second = await tester.startGesture(const Offset(70, 50));
    await first.moveBy(const Offset(50, 50));
    await second.cancel();
    expect(arrangement.state.grabbed, isNull);
    // The fingers change once more, which restarts the pinch underneath.
    await first.moveBy(const Offset(-20, -20));
    final third = await tester.startGesture(const Offset(50, 20));
    await third.moveBy(const Offset(40, 40));
    expect(arrangement.state.grabbed, isNull);
    await first.up();
    await third.up();
    expect(arrangement.state['moon']!.placement, moonStart);

    final gesture = await longPress(tester, 'Moon');
    expect(arrangement.state.grabbed, 'moon');
    await gesture.up();
  });

  testWidgets('should bring a moved item into view and let go of it at the '
      'end', (tester) async {
    final arrangement = sky();
    await mountCanvas(tester, arrangement);
    await tester.pump();
    Offset moon() => tester.getCenter(find.text('Moon'));

    // The canvas is 400 pixels tall, in a view of 300.
    final gesture = await longPress(tester, 'Moon');
    await gesture.moveTo(const Offset(50, 290));
    await tester.pumpAndSettle();
    expect(moon().dy, closeTo(250, 0.001));
    expect(arrangement.state.proposal!.bottom, 400);
    await gesture.cancel();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(moon().dy, 50);

    await tester.pumpWidget(const SizedBox());
    expect(arrangement.state.grabbed, isNull);
  });
}
