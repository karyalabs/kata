import 'package:kata/kata.dart';
import 'package:test/test.dart';

const choices = [
  Choice('a', 'Atlas'),
  Choice('b', 'Archived', enabled: false),
  Choice('o', 'Orbit'),
  Choice('x', 'Atlas'),
];

void main() {
  for (final mode in PickerMode.values) {
    group(mode.name, () {
      late PickerController picker;
      setUp(() => picker = PickerController(choices, mode: mode));
      tearDown(() => picker.dispose());

      test('filter keeps visible IDs, skips disabled rows and clamps', () {
        picker.open();
        expect(picker.state.active, 'a');
        picker.move(1);
        expect(picker.state.active, 'o');
        picker.move(10);
        expect(picker.move(1), Outcome.unchanged);
        picker.search(' atLAS ');
        expect(picker.state.active, 'x');
        picker.search('or');
        expect(picker.state.active, 'o');
        final state = picker.state;
        expect(picker.commit(target: 'a'), Outcome.unknown);
        expect(picker.commit(target: 'missing'), Outcome.unknown);
        expect(picker.state, same(state));
        picker.search('arch');
        expect(picker.state.visible.single.id, 'b');
        expect(picker.commit(target: 'b'), Outcome.disabled);
        expect(picker.state.active, isNull);
        picker.search('absent');
        expect(picker.state.visible, isEmpty);
        expect(picker.move(-1), Outcome.unchanged);
        expect(picker.commit(), Outcome.unchanged);
      });

      test('dismiss clears temporary edits and closed input is inert', () {
        picker.open();
        picker.search('orbit');
        expect(picker.open(), Outcome.unchanged);
        expect(picker.state.query.text, 'orbit');
        picker.dismiss();
        expect(picker.state.query.text, isEmpty);
        expect(picker.state.active, isNull);
        expect(picker.commit(target: 'o'), Outcome.unchanged);
        expect(picker.search('orbit'), Outcome.unchanged);
        picker.open();
        expect(picker.state.active, 'a');
      });
    });
  }

  test('single commits one atomic change and reopens at selection', () {
    final picker = PickerController(choices);
    addTearDown(picker.dispose);
    picker.open();
    final events = <PickerTransition>[];
    picker.events.listen(events.add);
    picker.commit(target: 'x', origin: Origin.accessibility);
    expect(events.single.origin, Origin.accessibility);
    expect(events.single.before.selected, isEmpty);
    expect(events.single.after.selected, {'x'});
    expect(events.single.after.isOpen, isFalse);
    picker.open();
    expect(picker.state.active, 'x');
    picker.search('orbit');
    picker.dismiss();
    picker.open();
    expect(picker.state.active, 'x');
    picker.commit(target: 'a');
    expect(picker.state.selected, {'a'});
    expect(picker.remove('a'), Outcome.denied);
  });

  test('tags retain hidden choices and allow independent removal', () {
    final picker = PickerController(choices, mode: PickerMode.multiple);
    addTearDown(picker.dispose);
    picker.open();
    picker.commit();
    picker.search('orb');
    picker.commit();
    final both = picker.state;
    expect(both.selected, {'a', 'o'});
    expect(both.isOpen, isTrue);
    picker.remove('a');
    expect(picker.state.selected, {'o'});
    expect(both.selected, {'a', 'o'});
    expect(() => both.selected.clear(), throwsUnsupportedError);
    expect(() => both.visible.clear(), throwsUnsupportedError);
    picker.commit();
    expect(picker.state.selected, isEmpty);
    picker.commit();
    picker.dismiss();
    expect(picker.remove('o'), Outcome.changed);
    expect(picker.state.isOpen, isFalse);
  });

  test('only a successful command emits an invocation', () {
    final picker = PickerController(choices, mode: PickerMode.command);
    addTearDown(picker.dispose);
    final calls = <String>[];
    picker.events.listen((e) {
      if (e.command case final id?) calls.add(id);
    });
    picker.open();
    picker.commit(target: 'b');
    picker.commit(target: 'o');
    picker.commit(target: 'o');
    expect(calls, ['o']);
    expect(picker.state.selected, isEmpty);
    expect(picker.state.isOpen, isFalse);
  });

  test(
    'invalid items, reentrant writes and agent origins fail closed',
    () async {
      expect(
        () => PickerController([choices.first, choices.first]),
        throwsArgumentError,
      );
      expect(
        () => PickerController(const [Choice(' ', 'Blank')]),
        throwsArgumentError,
      );
      final picker = PickerController(const []);
      final done = expectLater(
        picker.events,
        emitsInOrder([isA<PickerTransition>(), emitsDone]),
      );
      picker.events.listen((_) {
        expect(picker.dismiss, throwsStateError);
        expect(picker.dispose, throwsStateError);
      });
      expect(() => picker.open(origin: Origin.agent), throwsArgumentError);
      picker.open();
      expect(picker.state.active, isNull);
      picker.dispose();
      expect(picker.open, throwsStateError);
      await done;
    },
  );
}
