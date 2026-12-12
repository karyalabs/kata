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
      expect(empty.move(1), Outcome.unknown);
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
  test('a retained state stays immutable, including when requests fail', () {
    final old = c.state;
    expect(c.dispatch(SelectionAction.toggle, target: 'b'), Outcome.disabled);
    expect(c.dispatch(SelectionAction.select, target: 'x'), Outcome.unknown);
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
    expect(port.setSelected('c', selected: true, revision: rev), Outcome.stale);
    expect(c.state.selected, {'d'});
    expect(
      port.setSelected('c', selected: true, revision: c.state.revision),
      Outcome.changed,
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
          Outcome.denied,
        );
      }
      expect(
        SelectionPort(
          c,
          visible: ['a'],
        ).setSelected('a', selected: true, revision: 0),
        Outcome.denied,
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
        Outcome.revoked,
      );
    },
  );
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
      expect(log.map((e) => e.outcome), [Outcome.changed, Outcome.disabled]);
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
        final outcome = c.dispatch(
          action,
          target: action == SelectionAction.clear
              ? null
              : items[random.nextInt(items.length)].id,
        );
        expect(c.state.selected, isNot(contains('b')));
        expect(c.state.active, isNot('b'));
        expect(
          c.state.revision,
          old.revision + (outcome == Outcome.changed ? 1 : 0),
        );
        if (outcome != Outcome.changed) expect(c.state, same(old));
      }
    },
  );
}
