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

  testWidgets('should move two faders at once and say where each ended', (
    tester,
  ) async {
    final level = Level([
      for (final id in ['Bass', 'Treble'])
        LevelItem(id: id, label: id, value: 40, max: 100, step: 10, unit: '%'),
    ]);
    addTearDown(level.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final id in ['Bass', 'Treble'])
              SizedBox(
                width: 100,
                height: 200,
                child: KataLevelControl(
                  controller: level,
                  id: id,
                  builder: (_, _, _, {required focused, required grabbed}) =>
                      Text('$id${grabbed ? ' grabbed' : ''}'),
                ),
              ),
          ],
        ),
      ),
    );

    final bass = await tester.startGesture(const Offset(50, 150));
    await bass.moveBy(const Offset(0, -20));
    final treble = await tester.startGesture(const Offset(150, 150));
    await treble.moveBy(const Offset(0, -20));
    await bass.moveBy(const Offset(0, -20));
    await treble.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.text('Bass grabbed'), findsOneWidget);
    expect(find.text('Treble grabbed'), findsOneWidget);

    await treble.up();
    await tester.pump();
    expect(find.text('Treble'), findsOneWidget);
    expect(spoken(tester), ['Treble set to 60%.']);
    await bass.up();
    expect(spoken(tester), ['Bass set to 50%.']);

    // The second finger has no grab of its own, but its drag still ends
    // when the host takes the item away.
    final first = await tester.startGesture(const Offset(50, 150));
    await first.moveBy(const Offset(0, -20));
    final second = await tester.startGesture(const Offset(150, 150));
    await second.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(find.text('Treble grabbed'), findsOneWidget);
    level.replaceItems([
      level.state['Bass']!,
      LevelItem(id: 'Treble', label: 'Treble', value: 0, enabled: false),
    ]);
    await tester.pump();
    expect(find.text('Treble'), findsOneWidget);
    await first.up();
    await second.up();
  });

  testWidgets('should keep a drag that ends the grab of an agent', (
    tester,
  ) async {
    final level = Level([
      LevelItem(id: 'light', label: 'Light', value: 40, max: 100, step: 10),
      LevelItem(id: 'fan', label: 'Fan', value: 0),
    ])..apply(const Grab('fan'));
    addTearDown(level.dispose);
    await mountControl(tester, level);
    final gesture = await startDrag(tester, const Offset(0, -20));
    level.apply(const Drop());
    level
        .grant(visible: ['light'], writable: ['light'], intents: {Grab})
        .apply(const Grab('light'), revision: level.revision);
    expect(level.state.grabbed, 'light');

    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -20));
    await gesture.up();
    expect(level.state['light']!.value, 60);
  });

  testWidgets('should be read but not changed when it is not editable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final level = lightAt(40);
    var resets = 0;
    Future<void> mount({required bool editable}) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: KataLevelControl(
          controller: level,
          id: 'light',
          autofocus: true,
          editable: editable,
          itemSemanticLabel: (_, item) => '${item.label} in the hall',
          itemSemanticActions: (_, _) => {
            const CustomSemanticsAction(label: 'Reset'): () => resets++,
          },
          builder: (_, _, _, {required focused, required grabbed}) =>
              const SizedBox.expand(),
        ),
      ),
    );
    await mount(editable: true);
    final gesture = await startDrag(tester, const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -200));
    expect(level.state.grabbed, 'light');

    await mount(editable: false);
    expect(level.state.grabbed, isNull);
    await gesture.up();
    await tester.drag(find.byType(KataLevelControl), const Offset(0, -200));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(level.state['light']!.value, 40);
    await tester.pump();

    final node = tester.getSemantics(find.byType(KataLevelControl));
    expect(
      node,
      isSemantics(
        isSlider: true,
        label: 'Light in the hall',
        value: '40%',
        hasIncreaseAction: false,
        customActions: const [CustomSemanticsAction(label: 'Reset')],
      ),
    );
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Reset'),
      ),
    );
    expect(resets, 1);

    level.replaceItems([
      LevelItem(id: 'light', label: 'Light', value: 0, enabled: false),
    ]);
    await tester.pump();
    expect(
      tester.getSemantics(find.byType(KataLevelControl)),
      isSemantics(hasEnabledState: true, isEnabled: false, isFocusable: false),
    );
    handle.dispose();
  });
}
