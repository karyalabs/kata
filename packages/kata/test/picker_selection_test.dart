import 'dart:collection';

import 'package:kata/kata.dart';
import 'package:test/test.dart';

const choices = [
  Choice('first', 'Project'),
  Choice('archived', 'Archived', enabled: false),
  Choice('second', 'Project'),
  Choice('other', 'Other'),
];

void main() {
  PickerController create({
    PickerMode mode = PickerMode.multiple,
    Iterable<String> initialSelection = const [],
  }) {
    final picker = PickerController(
      choices,
      mode: mode,
      initialSelection: initialSelection,
    );
    addTearDown(picker.dispose);
    return picker;
  }

  test(
    'a saved value is copied at revision zero in first occurrence order',
    () {
      final saved = ['second', 'first', 'second'];
      final picker = create(initialSelection: saved);
      saved.clear();

      expect(picker.state.revision, 0);
      expect(picker.state.isOpen, isFalse);
      expect(picker.selectedItems, [choices[2], choices[0]]);
      expect(() => picker.state.selected.clear(), throwsUnsupportedError);
      picker.open();
      expect(
        picker.state.active,
        'first',
        reason: 'Reopen uses display order.',
      );
    },
  );

  group('case-sensitive choice IDs', () {
    const items = [
      Choice('A', 'Uppercase'),
      Choice('a', 'Lowercase'),
      Choice('b', 'Other'),
    ];

    SplayTreeSet<String> savedIds(List<String> ids) => SplayTreeSet<String>(
      (left, right) => left.toLowerCase().compareTo(right.toLowerCase()),
    )..addAll(ids);

    test('initial selection opens on the exact saved ID', () {
      final saved = savedIds(['a']);
      final picker = PickerController(
        items,
        mode: PickerMode.multiple,
        initialSelection: saved,
      );
      addTearDown(picker.dispose);
      final initial = picker.state.selected;
      saved.clear();

      expect(initial.toList(), ['a']);
      expect(initial.contains('A'), isFalse);
      expect(initial.clear, throwsUnsupportedError);
      picker.open();
      expect(picker.state.active, 'a');
      picker.commit(target: 'A');
      expect(picker.state.selected.toList(), ['a', 'A']);
      expect(initial.toList(), ['a']);
    });

    test('setSelection preserves iteration order and exact membership', () {
      final picker = PickerController(items, mode: PickerMode.multiple);
      addTearDown(picker.dispose);
      final saved = savedIds(['b', 'a']);
      expect(picker.setSelection(saved), ResultCode.changed);
      final restored = picker.state.selected;
      saved.clear();

      expect(restored.toList(), ['a', 'b']);
      expect(restored.contains('A'), isFalse);
      expect(() => restored.add('A'), throwsUnsupportedError);
      picker.open();
      picker.commit(target: 'A');
      picker.commit(target: 'a');
      expect(picker.state.selected.toList(), ['b', 'A']);
      expect(restored.toList(), ['a', 'b']);
    });
  });

  test('invalid constructor values fail before exposing a picker', () {
    expect(() => create(initialSelection: ['missing']), throwsArgumentError);
    expect(() => create(initialSelection: ['archived']), throwsArgumentError);
    expect(
      () => create(
        mode: PickerMode.single,
        initialSelection: ['first', 'second'],
      ),
      throwsArgumentError,
    );
    expect(
      () => create(mode: PickerMode.command, initialSelection: ['first']),
      throwsArgumentError,
    );
  });

  test('a single picker accepts a saved ID and clears without opening', () {
    final picker = create(mode: PickerMode.single);
    expect(picker.setSelection(['second', 'second']), ResultCode.changed);
    expect(picker.state.isOpen, isFalse);
    expect(picker.setSelection(['first', 'second']), ResultCode.denied);
    picker.open();
    expect(picker.state.active, 'second');
    picker.dismiss();
    expect(picker.setSelection([]), ResultCode.changed);
    expect(picker.state.isOpen, isFalse);
    expect(picker.state.selected, isEmpty);
  });

  test(
    'app writes preserve the current search and emit one transition each',
    () {
      final picker = create();
      picker.open();
      picker.search('Other');
      final before = picker.state;
      final events = <PickerTransition>[];
      picker.events.listen(events.add);

      expect(picker.setSelection(['first', 'second']), ResultCode.changed);
      final after = picker.state;
      expect(after.query, same(before.query));
      expect(after.visible, same(before.visible));
      expect(after.active, 'other');
      expect(events.single.action, PickerAction.setSelection);
      expect(events.single.origin, Origin.app);
      expect(events.single.command, isNull);

      expect(picker.setSelection(['first', 'second']), ResultCode.unchanged);
      expect(picker.setSelection(['other', 'missing']), ResultCode.unknown);
      expect(picker.setSelection(['other', 'archived']), ResultCode.disabled);
      expect(picker.state, same(after));
      expect(picker.setSelection(['second', 'first']), ResultCode.changed);
      expect(picker.selectedItems, [choices[2], choices[0]]);
      expect(picker.state.revision, before.revision + 2);
      expect(events, hasLength(5));
    },
  );

  test('command pickers reject form writes without invoking anything', () {
    final picker = create(mode: PickerMode.command);
    picker.open();
    final events = <PickerTransition>[];
    picker.events.listen(events.add);
    expect(picker.setSelection(['first']), ResultCode.denied);
    expect(picker.setSelection([]), ResultCode.denied);
    expect(events.map((event) => event.command), [null, null]);
    expect(picker.state.isOpen, isTrue);
    expect(picker.state.selected, isEmpty);
  });

  test(
    'loading choices while closed reconciles the latest form value',
    () async {
      final picker = create();
      final loading = picker.refreshItems(Future.value([choices[2]]));
      picker.setSelection(['second', 'first']);
      expect(await loading, ResultCode.changed);
      expect(picker.state.selected, {'second'});
      expect(picker.state.isOpen, isFalse);
    },
  );

  test(
    'delta selection preserves insertion order across compaction and snapshots',
    () {
      final items = [for (var i = 0; i < 120; i++) Choice('id-$i', 'Row $i')];
      final picker = PickerController(items, mode: PickerMode.multiple);
      addTearDown(picker.dispose);
      picker.open();

      final expected = <String>[];
      final snapshots = <(PickerState, List<String>)>[];
      for (var i = 0; i < 90; i++) {
        final id = 'id-$i';
        picker.commit(target: id);
        expected.add(id);
        if (i == 10 || i == 65) {
          snapshots.add((picker.state, List.of(expected)));
        }
      }

      // Remove and re-add items across the 64-edit compaction boundary.
      for (final i in [0, 5, 30, 64, 89]) {
        final id = 'id-$i';
        picker.remove(id);
        expected.remove(id);
      }
      for (final i in [30, 0, 95, 96]) {
        final id = 'id-$i';
        picker.commit(target: id);
        expected.add(id);
      }

      expect(picker.state.selected, orderedEquals(expected));
      expect(picker.selectedItems.map((e) => e.id), orderedEquals(expected));
      expect(() => picker.state.selected.clear(), throwsUnsupportedError);
      for (final (snapshot, order) in snapshots) {
        expect(snapshot.selected, orderedEquals(order));
      }
    },
  );
}
