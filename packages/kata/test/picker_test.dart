import 'package:kata/kata.dart';
import 'package:test/test.dart';

const choices = [
  Choice('atlas', 'Atlas'),
  Choice('archived', 'Archived', enabled: false),
  Choice('orbit', 'Orbit'),
  Choice('other-atlas', 'Atlas'),
];

PickerController createPicker(PickerMode mode) {
  final picker = PickerController(choices, mode: mode);
  addTearDown(picker.dispose);
  return picker;
}

void main() {
  test('selected items preserve commit order and identity across filters', () {
    final picker = createPicker(PickerMode.multiple);
    picker.open();
    picker.commit(target: 'other-atlas');
    picker.commit(target: 'atlas');
    picker.search('orbit');

    final snapshot = picker.selectedItems;
    expect(snapshot.map((item) => item.id), ['other-atlas', 'atlas']);
    expect(snapshot.clear, throwsUnsupportedError);

    picker.remove('atlas');
    picker.dismiss();
    expect(picker.selectedItems.single.id, 'other-atlas');
    expect(snapshot, hasLength(2));
  });

  for (final mode in PickerMode.values) {
    group('Navigation and filtering in ${mode.name} mode', () {
      late PickerController picker;

      setUp(() {
        picker = createPicker(mode);
        picker.open();
      });

      test('movement skips disabled rows and stops at either end', () {
        expect(picker.state.active, 'atlas');
        expect(picker.move(-1), Outcome.unchanged);

        picker.move(1);
        expect(picker.state.active, 'orbit');

        picker.move(10);
        expect(picker.state.active, 'other-atlas');
        expect(picker.move(1), Outcome.unchanged);
      });

      test('filtering preserves the active ID across duplicate labels', () {
        picker.move(2);
        picker.search(' atLAS ');

        expect(picker.state.active, 'other-atlas');
        expect(picker.state.query.text, ' atLAS ');

        picker.search('or');
        expect(picker.state.active, 'orbit');
      });

      test('hidden and missing targets leave the snapshot intact', () {
        picker.search('orbit');
        final before = picker.state;

        expect(picker.commit(target: 'atlas'), Outcome.unknown);
        expect(picker.commit(target: 'missing'), Outcome.unknown);
        expect(picker.state, same(before));
      });

      test('disabled matches remain visible but cannot be committed', () {
        picker.search('arch');

        expect(picker.state.visible.single.id, 'archived');
        expect(picker.state.active, isNull);
        expect(picker.commit(target: 'archived'), Outcome.disabled);
      });

      test('empty results have no cursor or default action', () {
        picker.search('absent');

        expect(picker.state.visible, isEmpty);
        expect(picker.state.active, isNull);
        expect(picker.move(-1), Outcome.unchanged);
        expect(picker.commit(), Outcome.unchanged);
      });

      test('opening an open picker preserves the query', () {
        picker.search('orbit');

        expect(picker.open(), Outcome.unchanged);
        expect(picker.state.query.text, 'orbit');
      });

      test('dismissal clears temporary edits and ignores closed input', () {
        picker.search('orbit');
        picker.dismiss();

        expect(picker.state.query.text, isEmpty);
        expect(picker.state.active, isNull);
        expect(picker.commit(target: 'orbit'), Outcome.unchanged);
        expect(picker.search('orbit'), Outcome.unchanged);

        picker.open();
        expect(picker.state.active, 'atlas');
      });
    });
  }

  group('Single selection', () {
    test('one event captures selection and dismissal together', () {
      final picker = createPicker(PickerMode.single);
      picker.open();
      final events = <PickerTransition>[];
      picker.events.listen(events.add);

      picker.commit(target: 'other-atlas', origin: Origin.accessibility);

      final event = events.single;
      expect(event.origin, Origin.accessibility);
      expect(event.before.selected, isEmpty);
      expect(event.after.selected, {'other-atlas'});
      expect(event.after.isOpen, isFalse);
      expect(event.after.revision, event.before.revision + 1);
    });

    test('cancelling a search restores the committed choice on reopen', () {
      final picker = createPicker(PickerMode.single);
      picker.open();
      picker.commit(target: 'other-atlas');

      picker.open();
      picker.search('orbit');
      picker.dismiss();
      picker.open();

      expect(picker.state.active, 'other-atlas');
      picker.commit(target: 'atlas');
      expect(picker.state.selected, {'atlas'});
      expect(picker.remove('atlas'), Outcome.denied);
    });
  });

  group('Multiple selection', () {
    test('removing a hidden tag preserves the filtered cursor', () {
      final picker = createPicker(PickerMode.multiple);
      picker.open();
      picker.commit();
      picker.search('orb');
      picker.commit();
      final before = picker.state;

      picker.remove('atlas');

      expect(picker.state.isOpen, isTrue);
      expect(picker.state.active, 'orbit');
      expect(picker.state.selected, {'orbit'});
      expect(before.selected, {'atlas', 'orbit'});
      expect(before.selected.clear, throwsUnsupportedError);
      expect(before.visible.clear, throwsUnsupportedError);
    });

    test('a second commit toggles the tag off', () {
      final picker = createPicker(PickerMode.multiple);
      picker.open();
      picker.commit();
      picker.commit();

      expect(picker.state.selected, isEmpty);
      expect(picker.state.isOpen, isTrue);
    });

    test('removing a tag while closed keeps the picker closed', () {
      final picker = createPicker(PickerMode.multiple);
      picker.open();
      picker.commit();
      picker.dismiss();

      expect(picker.remove('atlas'), Outcome.changed);
      expect(picker.remove('atlas'), Outcome.unchanged);
      expect(picker.remove('missing'), Outcome.unknown);
      expect(picker.state.isOpen, isFalse);
      expect(picker.state.selected, isEmpty);
    });
  });

  test('only a successful command emits an invocation', () {
    final picker = createPicker(PickerMode.command);
    final calls = <String>[];
    picker.events.listen((event) {
      if (event.command case final id?) {
        calls.add(id);
      }
    });

    picker.open();
    picker.commit(target: 'archived');
    picker.commit(target: 'orbit');
    picker.commit(target: 'orbit');

    expect(calls, ['orbit']);
    expect(picker.state.selected, isEmpty);
    expect(picker.state.isOpen, isFalse);
  });

  group('Controller boundaries', () {
    test('choice IDs must be unique and nonempty', () {
      expect(
        () => PickerController([choices.first, choices.first]),
        throwsArgumentError,
      );
      expect(
        () => PickerController(const [Choice(' ', 'Blank')]),
        throwsArgumentError,
      );
    });

    test('agent input is rejected before state changes', () {
      final picker = createPicker(PickerMode.single);

      expect(() => picker.open(origin: Origin.agent), throwsArgumentError);
      expect(picker.state.revision, 0);
    });

    test('observers cannot mutate or dispose the picker', () {
      final picker = createPicker(PickerMode.single);
      picker.events.listen((_) {
        expect(picker.dismiss, throwsStateError);
        expect(picker.dispose, throwsStateError);
      });

      picker.open();
      expect(picker.state.isOpen, isTrue);
    });

    test('disposal closes the event stream and rejects writes', () async {
      final picker = PickerController(const []);
      final done = expectLater(
        picker.events,
        emitsInOrder([isA<PickerTransition>(), emitsDone]),
      );

      picker.open();
      expect(picker.state.active, isNull);
      picker.dispose();

      expect(picker.open, throwsStateError);
      await done;
    });
  });
}
