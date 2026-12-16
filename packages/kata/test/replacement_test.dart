import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  const a = Choice('a', 'First');
  const b = Choice('b', 'Middle');
  const c = Choice('c', 'Last');
  const locked = Choice('b', 'Middle', enabled: false);
  late SelectionController list;

  setUp(() {
    list = SelectionController([a, b, c]);
    addTearDown(list.dispose);
    list.dispatch(SelectionAction.toggle, target: 'b');
  });

  test(
    'row positions stay with each snapshot across edits and replacement',
    () {
      final original = list.state;
      expect(original.indexOf(original.active), 1);
      expect(original.indexOf(null), isNull);
      expect(original.indexOf('absent'), isNull);

      list.move(1);
      final moved = list.state;
      expect(moved.indexOf(moved.active), 2);
      list.replaceItems([locked, c]);
      expect(list.state.indexOf('b'), 0);
      expect(list.state.indexOf('a'), isNull);
      expect(list.state.indexOf(list.state.active), 1);
      expect(original.indexOf('a'), 0);
      expect(moved.indexOf('b'), 1);
      expect(moved.indexOf('c'), 2);
    },
  );

  test('reordering keeps the active ID, anchor and enabled selections', () {
    final before = list.state;
    final events = <Transition>[];
    list.events.listen(events.add);
    list.replaceItems([c, a, b]);
    expect(list.state.active, 'b');
    expect(list.state.anchor, 'b');
    expect(list.state.selected, {'b'});
    expect(events.single.before, same(before));
    expect(events.single.after.revision, before.revision + 1);
    expect(before.items, [a, b, c]);
    list.move(-1, extend: true);
    expect(list.state.selected, {'a', 'b'});
  });

  test('each snapshot iterates selections in its own display order', () {
    list.dispatch(SelectionAction.select, target: 'c');
    list.dispatch(SelectionAction.select, target: 'a');
    final original = list.state;

    list.replaceItems([c, a, b]);
    final reordered = list.state;
    list.replaceItems([locked, a, const Choice('d', 'New'), c]);

    expect(original.selected, orderedEquals(['a', 'b', 'c']));
    expect(reordered.selected, orderedEquals(['c', 'a', 'b']));
    expect(list.state.selected, orderedEquals(['a', 'c']));
  });

  test(
    'disabled focus moves forward, then backward when the end is removed',
    () {
      list.replaceItems([c, locked, a]);
      expect(list.state.active, 'c');
      expect(list.state.anchor, isNull);
      expect(list.state.selected, isEmpty);
      list.move(1);
      list.replaceItems([c, locked]);
      expect(list.state.active, 'c');
    },
  );

  test(
    'disjoint replacements and empty lists recover the first enabled ID',
    () {
      list.replaceItems(const [Choice('d', 'New')]);
      expect(list.state.active, 'd');
      list.replaceItems([locked]);
      expect(list.state.active, isNull);
      list.replaceItems([]);
      expect(list.state.active, isNull);
      list.replaceItems([locked, a]);
      expect(list.state.active, 'a');
    },
  );

  test('invalid and identical input preserve state and port access', () {
    final port = SelectionPort(list, visible: ['a']);
    final before = list.state;
    expect(() => list.replaceItems([a, a]), throwsArgumentError);
    expect(
      list.replaceItems([const Choice('a', 'First'), b, c]),
      ResultCode.unchanged,
    );
    expect(list.dispatch(SelectionAction.replace), ResultCode.denied);
    expect(list.state, same(before));
    expect(port.isClosed, isFalse);
  });

  test('an old grant cannot access a reused ID even at a fresh revision', () {
    final port = SelectionPort(list, visible: ['b'], writable: ['b']);
    list.replaceItems([a, c]);
    list.replaceItems([a, b, c]);
    expect(port.read, throwsStateError);
    expect(
      port.setSelected('b', selected: true, revision: list.state.revision),
      ResultCode.revoked,
    );
    expect(list.state.selected, isEmpty);
  });

  test('an earlier listener can inspect newly inserted choices', () {
    final inspector = InteractionInspector();
    addTearDown(inspector.dispose);
    late int id;
    InspectionSnapshot? during;
    list.events.listen((_) {
      during = inspector.read(id);
    });
    id = inspector.watchSelection(list);
    list.replaceItems(const [Choice('d', 'New')]);
    expect(during!.visible, [4]);
    expect(inspector.read(id)!.active, 4);
  });

  test('inspection retains survivor numbers without recycling removed IDs', () {
    final inspector = InteractionInspector();
    addTearDown(inspector.dispose);
    final id = inspector.watchSelection(list);
    list.replaceItems([c, a]);
    list.replaceItems([b, c, a]);
    final snapshot = inspector.read(id)!;
    expect(snapshot.visible, [4, 3, 1]);
    expect(snapshot.active, 3);
    expect(snapshot.history.last.action, 'replace');
    expect(
      snapshot.actions.map((action) => action.name),
      isNot(contains('replace')),
    );
  });
}
