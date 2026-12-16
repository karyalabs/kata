import 'dart:convert';
import 'dart:math';

import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  const items = [
    Choice('a', 'Same'),
    Choice('b', 'Hidden', enabled: false),
    Choice('c', 'Same'),
    Choice('d', 'Other'),
  ];
  late SelectionController c;
  setUp(() => c = SelectionController(items));
  tearDown(() => c.dispose());

  test(
    'page distance includes disabled rows and preserves the range anchor',
    () {
      final events = <Transition>[];
      c.events.listen(events.add);
      c.moveByRows(2, extend: true, origin: Origin.keyboard);
      expect(events.single.action, SelectionAction.extend);
      expect(events.single.origin, Origin.keyboard);
      expect(events.single.target, 'c');
      expect(c.state.selected, orderedEquals(['a', 'c']));
      c.moveByRows(1, extend: true);
      expect(c.state.anchor, 'a');
      expect(c.state.selected, orderedEquals(['a', 'c', 'd']));
      c.moveByRows(-2, extend: true);
      expect(c.state.active, 'a');
      expect(c.state.selected, ['a']);
      c.moveByRows(1);
      expect(c.state.active, 'c');
      expect(c.state.selected, ['a']);
    },
  );

  test('row movement uses current positions and clamps at enabled edges', () {
    c.replaceItems([
      const Choice('first', 'First', enabled: false),
      ...items.reversed,
      const Choice('last', 'Last', enabled: false),
    ]);
    expect(c.moveByRows(10), ResultCode.unchanged);
    expect(c.moveByRows(-2), ResultCode.changed);
    expect(c.state.active, 'c');
    expect(c.moveByRows(0), ResultCode.unchanged);
    c.moveByRows(-10);
    expect(c.state.active, 'd');
    c.replaceItems([items[1]]);
    expect(c.moveByRows(1), ResultCode.unknown);
    expect(c.state.active, isNull);
  });

  test('saved membership is validated and copied at revision zero', () {
    final saved = ['d', 'c', 'c'];
    final list = SelectionController(items, initialSelection: saved);
    addTearDown(list.dispose);
    saved.clear();

    expect(list.state.revision, 0);
    expect(list.state.active, 'a');
    expect(list.state.anchor, isNull);
    expect(list.state.selected, orderedEquals(['c', 'd']));
    for (final id in ['missing', 'b']) {
      expect(
        () => SelectionController(items, initialSelection: ['a', id]),
        throwsArgumentError,
      );
    }
  });

  test('restored IDs and later toggles follow the displayed rows', () {
    c.setSelection(['d', 'a', 'd']);
    expect(c.state.selected, orderedEquals(['a', 'd']));

    c.dispatch(SelectionAction.toggle, target: 'c');
    expect(c.state.selected, orderedEquals(['a', 'c', 'd']));

    final restored = c.state;
    expect(c.setSelection(['d', 'c', 'a']), ResultCode.unchanged);
    expect(c.state, same(restored));
  });

  test('a form echo preserves the range while a new value resets it', () {
    c.dispatch(SelectionAction.toggle, target: 'a');
    c.move(1, extend: true);
    final before = c.state;
    expect(c.setSelection(['c', 'a', 'c']), ResultCode.unchanged);
    expect(c.state, same(before));
    expect(c.state.anchor, 'a');

    final events = <Transition>[];
    final subscription = c.events.listen(events.add);
    addTearDown(subscription.cancel);
    expect(c.setSelection(['d']), ResultCode.changed);
    expect(events.single.action, SelectionAction.setSelection);
    expect(events.single.origin, Origin.app);
    expect(events.single.before, same(before));
    expect(c.state.revision, before.revision + 1);
    expect(c.state.active, 'c');
    expect(c.state.anchor, isNull);
    expect(c.state.selected, {'d'});

    c.move(1, extend: true);
    expect(c.state.selected, {'c', 'd'});
    expect(c.setSelection([]), ResultCode.changed);
    expect(c.state.selected, isEmpty);
    expect(c.state.active, 'd');
  });

  test('invalid replacements never apply a valid prefix', () {
    c.setSelection(['c']);
    final before = c.state;
    expect(c.setSelection(['a', 'b']), ResultCode.disabled);
    expect(c.setSelection(['d', 'missing']), ResultCode.unknown);
    expect(c.dispatch(SelectionAction.setSelection), ResultCode.denied);
    expect(c.state, same(before));
  });

  test('restoring membership stales old offers but keeps the port open', () {
    final port = SelectionPort(c, visible: ['a'], writable: ['a']);
    final revision = port.read().revision;

    c.setSelection(['d']);
    expect(
      port.setSelected('a', selected: true, revision: revision),
      ResultCode.stale,
    );
    expect(port.read().items.single.selected, isFalse);
    expect(
      port.setSelected('a', selected: true, revision: port.read().revision),
      ResultCode.changed,
    );
    expect(c.state.selected, {'a', 'd'});
  });

  test('rejects unstable identities but accepts repeated labels', () {
    expect(
      () => SelectionController([items.first, items.first]),
      throwsArgumentError,
    );
    expect(
      () => SelectionController([const Choice(' ', 'blank')]),
      throwsArgumentError,
    );
  });
  test('empty and disabled-only lists have no active row', () {
    for (final choices in [
      <Choice>[],
      [items[1]],
    ]) {
      final empty = SelectionController(choices);
      expect(empty.state.active, isNull);
      expect(empty.move(1), ResultCode.unknown);
      empty.dispose();
    }
  });
  test(
    'shift expands and contracts across disabled rows in either direction',
    () {
      c.move(2, extend: true);
      expect(c.state.selected, {'a', 'c', 'd'});
      c.move(-1, extend: true);
      expect(c.state.selected, {'a', 'c'});
      c.dispatch(SelectionAction.toggle, target: 'd');
      c.move(-2, extend: true);
      expect(c.state.selected, {'a', 'c', 'd'});
      expect(c.state.anchor, 'd');
    },
  );
  test(
    'a range follows the replacement order and drops unrelated selections',
    () {
      c.dispatch(SelectionAction.toggle, target: 'a');
      c.dispatch(SelectionAction.select, target: 'd');
      c.replaceItems([items[3], items[2], items[1], items[0]]);
      final before = c.state;

      expect(c.move(-1, extend: true), ResultCode.changed);
      expect(c.state.selected, orderedEquals(['c', 'a']));
      expect(c.state.anchor, 'a');
      expect(c.state.active, 'c');
      expect(before.selected, {'a', 'd'});

      final range = c.state;
      expect(c.move(0, extend: true), ResultCode.unchanged);
      expect(c.state, same(range));
      expect(c.move(1, extend: true), ResultCode.changed);
      expect(c.state.selected, {'a'});
      expect(range.selected, orderedEquals(['c', 'a']));
    },
  );

  test('moving the highlight reuses the immutable range selection', () {
    c.move(2, extend: true);
    final range = c.state;
    final events = <Transition>[];
    c.events.listen(events.add);

    expect(c.move(-1, origin: Origin.keyboard), ResultCode.changed);

    final moved = c.state;
    expect(moved.active, 'c');
    expect(moved.anchor, 'a');
    expect(moved.revision, range.revision + 1);
    expect(moved.selected, same(range.selected));
    expect(events.single.before, same(range));
    expect(events.single.after, same(moved));
    expect(events.single.origin, Origin.keyboard);

    c.dispatch(SelectionAction.toggle, target: 'c');
    expect(c.state.selected, {'a', 'd'});
    expect(moved.selected, {'a', 'c', 'd'});
    expect(moved.selected.clear, throwsUnsupportedError);
  });

  test('repeated and rejected highlights preserve the entire state', () {
    c.move(2, extend: true);
    final range = c.state;
    final events = <Transition>[];
    c.events.listen(events.add);

    expect(c.move(1), ResultCode.unchanged);
    expect(
      c.dispatch(SelectionAction.highlight, target: 'b'),
      ResultCode.disabled,
    );
    expect(
      c.dispatch(SelectionAction.highlight, target: 'x'),
      ResultCode.unknown,
    );

    expect(c.state, same(range));
    expect(events.map((event) => event.outcome), [
      ResultCode.unchanged,
      ResultCode.disabled,
      ResultCode.unknown,
    ]);
    for (final event in events) {
      expect(event.before, same(range));
      expect(event.after, same(range));
    }
  });

  test('a retained state stays immutable, including when requests fail', () {
    final old = c.state;
    expect(
      c.dispatch(SelectionAction.toggle, target: 'b'),
      ResultCode.disabled,
    );
    expect(c.dispatch(SelectionAction.select, target: 'x'), ResultCode.unknown);
    expect(c.state, same(old));
    c.dispatch(SelectionAction.select, target: 'a');
    expect(old.selected, isEmpty);
    expect(() => c.state.selected.clear(), throwsUnsupportedError);
    expect(() => c.state.items.clear(), throwsUnsupportedError);
  });
  test('a stale agent cannot overwrite a newer human edit', () {
    final port = SelectionPort(c, visible: ['c'], writable: ['c']);
    final rev = port.snapshot()['revision']! as int;
    c.dispatch(SelectionAction.toggle, target: 'd', origin: Origin.pointer);
    expect(
      port.setSelected('c', selected: true, revision: rev),
      ResultCode.stale,
    );
    expect(c.state.selected, {'d'});
    expect(
      port.setSelected('c', selected: true, revision: c.state.revision),
      ResultCode.changed,
    );
    expect(c.state.selected, {'c', 'd'});
    expect(c.state.active, 'd');
    expect(c.state.anchor, 'd');
  });
  test(
    'projection filters reads and writes, rejects hidden and unknown IDs alike',
    () {
      final port = SelectionPort(c, visible: ['a', 'c'], writable: ['c']);
      expect(jsonEncode(port.snapshot()), isNot(contains('Hidden')));
      for (final id in ['a', 'b', 'd', 'unknown']) {
        expect(
          port.setSelected(id, selected: true, revision: 0),
          ResultCode.denied,
        );
      }
      expect(
        SelectionPort(
          c,
          visible: ['a'],
        ).setSelected('a', selected: true, revision: 0),
        ResultCode.denied,
      );
      expect(
        () => SelectionPort(c, visible: [], writable: ['c']),
        throwsArgumentError,
      );
      expect(
        () => c.dispatch(SelectionAction.clear, origin: Origin.agent),
        throwsArgumentError,
      );
      port.revoke();
      expect(port.snapshot, throwsStateError);
      expect(
        port.setSelected('c', selected: true, revision: 0),
        ResultCode.revoked,
      );
    },
  );
  test(
    'sparse, duplicate, single-row and empty grants preserve display order',
    () {
      final large = SelectionController([
        for (var i = 0; i < 1000; i++) Choice('$i', 'Row $i'),
      ]);
      addTearDown(large.dispose);

      final sparse = SelectionPort(
        large,
        visible: const ['999', '0', '999'],
        writable: const ['999'],
      );
      final sparseView = sparse.read();
      expect(sparseView.items.map((row) => row.id), ['0', '999']);
      expect(sparseView.items.first.action, isNull);
      expect(sparseView.items.last.action, SelectionAction.select);

      final single = SelectionPort(large, visible: const ['500']);
      expect(single.read().items.map((row) => row.id), ['500']);

      final empty = SelectionPort(large, visible: const []);
      expect(empty.read().items, isEmpty);
    },
  );
  test('dense grants preserve display order across the sparse threshold', () {
    final large = SelectionController([
      for (var i = 0; i < 100; i++) Choice('$i', 'Row $i'),
    ]);
    addTearDown(large.dispose);

    // 30 of 100 rows (> 25%) exceeds the sparse threshold (visible * 8 >= total).
    final expected = [for (var i = 2; i < 100; i += 3) '$i'];
    final dense = SelectionPort(large, visible: expected.reversed);
    expect(dense.read().items.map((row) => row.id), expected);

    // Verify exact threshold boundary (2 * 8 == 16) matches display order too.
    final sixteen = SelectionController([
      for (var i = 0; i < 16; i++) Choice('$i', 'Row $i'),
    ]);
    addTearDown(sixteen.dispose);
    final boundary = SelectionPort(sixteen, visible: const ['15', '1']);
    expect(boundary.read().items.map((row) => row.id), ['1', '15']);
  });
  test(
    'renaming a row keeps range storage and revokes grants before notification',
    () {
      c.move(2, extend: true);
      final before = c.state;
      final port = SelectionPort(c, visible: ['a', 'd']);
      final events = <Transition>[];
      c.events.listen((event) {
        expect(port.isClosed, isTrue);
        events.add(event);
      });

      final rows = [...items]..first = const Choice('a', 'Updated');
      expect(c.replaceItems(rows), ResultCode.changed);
      expect(events.single.before, same(before));
      expect(c.state.revision, before.revision + 1);
      expect(c.state.selected, same(before.selected));
      expect(c.state.items.first.label, 'Updated');
      expect(before.items.first.label, 'Same');
      expect(c.state.active, 'd');
      expect(c.state.anchor, 'a');

      c.move(-1, extend: true);
      expect(c.state.selected, orderedEquals(['a', 'c']));
      expect(before.selected, orderedEquals(['a', 'c', 'd']));
    },
  );

  test('an eligibility change after a rename still rebuilds navigation', () {
    c.dispatch(SelectionAction.toggle, target: 'c');
    final before = c.state;
    c.replaceItems([
      const Choice('a', 'Renamed'),
      items[1],
      const Choice('c', 'Disabled', enabled: false),
      items.last,
    ]);
    expect(c.state.active, 'd');
    expect(c.state.anchor, isNull);
    expect(c.state.selected, isEmpty);
    expect(before.selected, {'c'});
    c.move(-1);
    expect(c.state.active, 'a');
  });

  test(
    'a nested replacement during iteration cannot reuse unrelated positions',
    () {
      Iterable<Choice> renamed() sync* {
        yield const Choice('a', 'Renamed');
        c.replaceItems(items.reversed);
        yield* items.skip(1);
      }

      c.replaceItems(renamed());
      expect(c.state.indexOf('a'), 0);
      expect(c.state.indexOf('d'), 3);
      c.move(1);
      expect(c.state.active, 'c');
    },
  );

  test('replaceItems revokes existing ports only when the list changes', () {
    final port = SelectionPort(
      c,
      visible: const ['a', 'c'],
      writable: const ['a'],
    );
    final sameRows = [
      for (final item in c.state.items)
        Choice(item.id, item.label, enabled: item.enabled),
    ];
    expect(c.replaceItems(sameRows), ResultCode.unchanged);
    expect(port.isClosed, isFalse);
    expect(port.read().items.map((row) => row.id), ['a', 'c']);

    expect(
      c.replaceItems([...c.state.items, const Choice('e', 'Added')]),
      ResultCode.changed,
    );
    expect(port.isClosed, isTrue);
    expect(port.read, throwsStateError);
    expect(
      port.setSelected('a', selected: true, revision: c.state.revision),
      ResultCode.revoked,
    );
  });
  test(
    'observers see accepted and rejected requests in order without reentry',
    () {
      final log = <Transition>[];
      c.events.listen((e) {
        log.add(e);
        expect(() => c.move(1), throwsStateError);
      });
      c.move(1);
      c.dispatch(SelectionAction.select, target: 'b');
      expect(log.map((e) => e.outcome), [
        ResultCode.changed,
        ResultCode.disabled,
      ]);
      expect(log.last.before, same(log.last.after));
    },
  );
  test(
    '5000 seeded commands preserve identity, revision and membership invariants',
    () {
      final random = Random(651);
      for (var i = 0; i < 5000; i++) {
        final old = c.state;
        final action = SelectionAction
            .values[random.nextInt(SelectionAction.values.length)];
        final needsTarget = switch (action) {
          SelectionAction.select ||
          SelectionAction.deselect ||
          SelectionAction.toggle ||
          SelectionAction.highlight ||
          SelectionAction.extend => true,
          _ => false,
        };
        final outcome = c.dispatch(
          action,
          target: needsTarget ? items[random.nextInt(items.length)].id : null,
        );
        expect(c.state.selected, isNot(contains('b')));
        expect(c.state.active, isNot('b'));
        expect(
          c.state.revision,
          old.revision + (outcome == ResultCode.changed ? 1 : 0),
        );
        if (outcome != ResultCode.changed) expect(c.state, same(old));
      }
    },
  );

  test(
    'persistent selection sets stay isolated and unmodifiable across edits',
    () {
      c.dispatch(SelectionAction.selectAll);
      final all = c.state;
      expect(all.selected, orderedEquals(['a', 'c', 'd']));
      expect(all.selected.lookup('c'), 'c');
      expect(all.selected.lookup('b'), isNull);
      expect(() => all.selected.add('x'), throwsUnsupportedError);
      expect(() => all.selected.remove('a'), throwsUnsupportedError);

      c.dispatch(SelectionAction.toggle, target: 'c');
      final toggled = c.state;
      expect(all.selected, orderedEquals(['a', 'c', 'd']));
      expect(toggled.selected, orderedEquals(['a', 'd']));

      c.dispatch(SelectionAction.select, target: 'c');
      final readded = c.state;
      expect(readded.selected, orderedEquals(['a', 'c', 'd']));
      expect(toggled.selected, orderedEquals(['a', 'd']));

      // Extending over an already identical bitset with matching endpoints is a no-op.
      c.dispatch(SelectionAction.clear);
      c.dispatch(SelectionAction.toggle, target: 'a');
      c.dispatch(SelectionAction.select, target: 'c');
      c.dispatch(SelectionAction.highlight, target: 'c');
      final beforeExtend = c.state;
      expect(
        c.dispatch(SelectionAction.extend, target: 'c'),
        ResultCode.unchanged,
      );
      expect(c.state, same(beforeExtend));
    },
  );

  test('range and bitset chunk boundaries stay exact past 16,384 items', () {
    const count = 20000;
    final large = SelectionController([
      for (var i = 0; i < count; i++) Choice('id-$i', 'Row $i'),
    ]);
    addTearDown(large.dispose);

    large.dispatch(SelectionAction.selectAll);
    final all = large.state;
    expect(all.selected.length, count);
    expect(all.selected.contains('id-16383'), isTrue);
    expect(all.selected.contains('id-16384'), isTrue);

    final boundaryIds = [
      'id-0',
      'id-31',
      'id-511',
      'id-512',
      'id-16383',
      'id-16384',
      'id-19999',
    ];
    for (final id in boundaryIds) {
      expect(
        large.dispatch(SelectionAction.deselect, target: id),
        ResultCode.changed,
      );
    }
    final afterDeselect = large.state;
    expect(afterDeselect.selected.length, count - boundaryIds.length);
    for (final id in boundaryIds) {
      expect(afterDeselect.selected.contains(id), isFalse);
      expect(afterDeselect.selected.lookup(id), isNull);
      expect(all.selected.contains(id), isTrue);
    }

    // Exercise partial-to-full-to-partial range conversion across mid chunks.
    large.dispatch(SelectionAction.highlight, target: 'id-500');
    large.dispatch(SelectionAction.extend, target: 'id-17000');
    final range = large.state;
    expect(range.selected.length, 17000 - 500 + 1);
    large.dispatch(SelectionAction.deselect, target: 'id-16384');
    expect(large.state.selected.length, 17000 - 500);
    expect(large.state.selected.contains('id-16384'), isFalse);
    expect(large.state.selected.contains('id-16383'), isTrue);
    expect(large.state.selected.contains('id-500'), isTrue);
    expect(range.selected.contains('id-16384'), isTrue);
    expect(large.state.selected.toList(), hasLength(17000 - 500));
  });

  test(
    'large randomized edits match a reference set and isolate snapshots',
    () {
      final items = [
        for (var i = 0; i < 600; i++)
          Choice('row-$i', 'Row $i', enabled: i % 7 != 0),
      ];
      final large = SelectionController(items);
      addTearDown(large.dispose);
      final expected = <String>{};
      final random = Random(918273);
      final snapshots = <(SelectionState, Set<String>)>[];

      for (var step = 0; step < 500; step++) {
        final action = switch (random.nextInt(6)) {
          0 => SelectionAction.select,
          1 => SelectionAction.deselect,
          2 => SelectionAction.toggle,
          3 => SelectionAction.extend,
          4 => SelectionAction.selectAll,
          _ => SelectionAction.clear,
        };
        final target =
            action == SelectionAction.selectAll ||
                action == SelectionAction.clear
            ? null
            : items[random.nextInt(items.length)].id;
        final before = large.state;
        final beforeExpected = Set<String>.of(expected);

        final outcome = large.dispatch(action, target: target);
        if (action == SelectionAction.selectAll) {
          expected
            ..clear()
            ..addAll(items.where((e) => e.enabled).map((e) => e.id));
        } else if (action == SelectionAction.clear) {
          expected.clear();
        } else {
          final choice = items.firstWhere((e) => e.id == target);
          if (choice.enabled) {
            switch (action) {
              case SelectionAction.select:
                expected.add(choice.id);
              case SelectionAction.deselect:
                expected.remove(choice.id);
              case SelectionAction.toggle:
                if (!expected.remove(choice.id)) expected.add(choice.id);
              case SelectionAction.extend:
                final anchorId = before.anchor ?? before.active ?? choice.id;
                final enabledIds = [
                  for (final item in items)
                    if (item.enabled) item.id,
                ];
                final a = enabledIds.indexOf(anchorId);
                final b = enabledIds.indexOf(choice.id);
                final start = a <= b ? a : b;
                final end = a <= b ? b : a;
                expected
                  ..clear()
                  ..addAll(enabledIds.getRange(start, end + 1));
              default:
                break;
            }
          }
        }

        if (outcome != ResultCode.changed) {
          expect(large.state, same(before));
        }
        final displayOrder = items
            .map((item) => item.id)
            .where(expected.contains);
        expect(large.state.selected, orderedEquals(displayOrder));
        expect(large.state.selected.length, expected.length);
        if (step % 25 == 0) {
          snapshots.add((before, beforeExpected));
        }
      }

      for (final (snapshot, expectedSet) in snapshots) {
        expect(snapshot.selected, equals(expectedSet));
        expect(snapshot.selected.clear, throwsUnsupportedError);
      }
    },
  );
}
