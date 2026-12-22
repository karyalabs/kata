import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

Level lightAt(double value) {
  final level = Level([
    LevelItem(
      id: 'light',
      label: 'Light',
      value: value,
      max: 100,
      step: 10,
      unit: '%',
    ),
  ]);
  addTearDown(level.dispose);
  return level;
}

// The control is 200 pixels long in both directions, so 20 pixels are one
// step.
Future<void> mountControl(
  WidgetTester tester,
  Level level, {
  Axis axis = Axis.vertical,
  TextDirection direction = TextDirection.ltr,
}) => tester.pumpWidget(
  Directionality(
    textDirection: direction,
    child: Center(
      child: SizedBox.square(
        dimension: 200,
        child: KataLevelControl(
          controller: level,
          id: 'light',
          axis: axis,
          autofocus: true,
          builder: (_, _, _, {required focused, required grabbed}) =>
              const SizedBox.expand(),
        ),
      ),
    ),
  ),
);

// Starts a drag past the touch slop without moving the value yet.
Future<TestGesture> startDrag(WidgetTester tester, Offset slop) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(KataLevelControl)),
  );
  await gesture.moveBy(slop);
  return gesture;
}

Iterable<String> spoken(WidgetTester tester) =>
    tester.takeAnnouncements().map((announcement) => announcement.message);

void main() {
  testWidgets('should commit one change and say it once after a drag', (
    tester,
  ) async {
    final level = lightAt(40);
    await mountControl(tester, level);

    final gesture = await startDrag(tester, const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -20));
    expect(level.state.proposal, 60);
    expect(level.state['light']!.value, 40);
    await gesture.up();

    expect(level.state['light']!.value, 60);
    expect(spoken(tester), ['Light set to 60%.']);
  });

  testWidgets('should not move until a finger comes back from past an end', (
    tester,
  ) async {
    final level = lightAt(90);
    await mountControl(tester, level);

    final gesture = await startDrag(tester, const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -80));
    await gesture.moveBy(const Offset(0, 40));
    expect(level.state.proposal, 100);
    await gesture.moveBy(const Offset(0, 40));
    expect(level.state.proposal, 90);
    await gesture.up();
  });

  testWidgets('should restore the value when the drag cannot finish', (
    tester,
  ) async {
    final level = lightAt(40);
    await mountControl(tester, level);

    var gesture = await startDrag(tester, const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -60));
    await gesture.cancel();
    expect(level.state.grabbed, isNull);
    expect(level.state['light']!.value, 40);

    gesture = await startDrag(tester, const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -60));
    expect(level.state.grabbed, 'light');
    await tester.pumpWidget(const SizedBox());
    expect(level.state.grabbed, isNull);
    expect(level.state['light']!.value, 40);
    await gesture.up();
  });

  testWidgets('should follow the reading direction in RTL', (tester) async {
    final level = lightAt(40);
    await mountControl(
      tester,
      level,
      axis: Axis.horizontal,
      direction: TextDirection.rtl,
    );
    await tester.pump();

    final gesture = await startDrag(tester, const Offset(-20, 0));
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.up();
    expect(level.state['light']!.value, 60);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(level.state['light']!.value, 70);
  });

  testWidgets('should announce a key step only when an end refuses it', (
    tester,
  ) async {
    final level = lightAt(40);
    await mountControl(tester, level);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    expect(level.state['light']!.value, 90);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(level.state['light']!.value, 90);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    expect(spoken(tester), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(spoken(tester), ['Light is at its maximum, 100%.']);
  });

  testWidgets('should be a slider that leaves its new value to be read', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final level = lightAt(40);
    await mountControl(tester, level);

    final node = tester.getSemantics(find.byType(KataLevelControl));
    expect(
      node,
      isSemantics(
        isSlider: true,
        isEnabled: true,
        label: 'Light',
        value: '40%',
        increasedValue: '50%',
        decreasedValue: '30%',
      ),
    );
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(level.state['light']!.value, 50);
    expect(spoken(tester), isEmpty);

    // The person may be reading something else when an agent acts.
    final grant = level.grant(visible: ['light'], writable: ['light']);
    grant.apply(const SetLevel('light', 80), revision: level.revision);
    expect(spoken(tester), ['Light set to 80%.']);
    handle.dispose();
  });
}
