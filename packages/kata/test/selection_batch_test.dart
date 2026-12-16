import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  late SelectionController list;
  late SelectionPort port;
  late List<Transition> events;

  setUp(() {
    list = SelectionController(const [
      Choice('a', 'First'),
      Choice('hidden', 'Private'),
      Choice('read', 'Read only'),
      Choice('off', 'Unavailable', enabled: false),
      Choice('b', 'Last'),
    ]);
    addTearDown(list.dispose);
    list.dispatch(SelectionAction.toggle, target: 'hidden');
    list.move(2, extend: true);
    port = SelectionPort(
      list,
      visible: ['a', 'b', 'read', 'off'],
      writable: ['a', 'b', 'off'],
    );
    events = [];
    list.events.listen(events.add);
  });

  test('a mixed write preserves hidden and read-only rows and range state', () {
    final before = list.state;
    final edits = {'a': true, 'b': false};
    expect(
      port.setSelectedBatch(edits, revision: before.revision),
      ResultCode.changed,
    );
    edits.clear();
    final change = events.single;
    expect(change.origin, Origin.agent);
    expect(change.action, SelectionAction.setSelection);
    expect(change.target, isNull);
    expect(change.after.revision, before.revision + 1);
    expect(list.state.active, 'b');
    expect(list.state.anchor, 'hidden');
    expect(list.state.selected, orderedEquals(['a', 'hidden', 'read']));
    expect(before.selected, orderedEquals(['hidden', 'read', 'b']));
    list.move(-1, extend: true);
    expect(list.state.selected, orderedEquals(['hidden', 'read']));
  });

  test('one invalid edit rejects the batch before applying any row', () {
    final before = list.state;
    for (final id in ['hidden', 'read', 'unknown']) {
      expect(
        port.setSelectedBatch({
          'a': true,
          id: false,
        }, revision: before.revision),
        ResultCode.denied,
      );
    }
    expect(
      port.setSelectedBatch({
        'a': true,
        'off': false,
      }, revision: before.revision),
      ResultCode.disabled,
    );
    expect(
      port.setSelectedBatch({'a': true}, revision: before.revision - 1),
      ResultCode.stale,
    );
    expect(
      port.setSelectedBatch({'a': false, 'b': true}, revision: before.revision),
      ResultCode.unchanged,
    );
    expect(
      port.setSelectedBatch({}, revision: before.revision),
      ResultCode.unchanged,
    );
    expect(events, hasLength(7));
    expect(events.every((event) => identical(event.after, before)), isTrue);
    port.revoke();
    expect(
      port.setSelectedBatch({'a': true}, revision: before.revision),
      ResultCode.revoked,
    );
    expect(events, hasLength(7));
  });

  test('bulk edits isolate partial words and full chunks across snapshots', () {
    final large = SelectionController([
      for (var i = 0; i < 6200; i++) Choice('$i', 'Row $i'),
    ]);
    addTearDown(large.dispose);
    const ids = ['0', '31', '32', '2047', '2048', '2080', '4095', '6199'];
    final grant = SelectionPort(large, visible: ids, writable: ids);
    final empty = large.state;
    grant.setSelectedBatch({
      for (final id in ids) id: true,
    }, revision: empty.revision);
    expect(large.state.selected, orderedEquals(ids));
    expect(empty.selected, isEmpty);
    large.dispatch(SelectionAction.selectAll);
    final full = large.state;
    grant.setSelectedBatch({
      for (final id in ids) id: false,
    }, revision: full.revision);
    final partial = large.state;
    expect(partial.selected, hasLength(6200 - ids.length));
    expect(partial.selected.intersection(ids.toSet()), isEmpty);
    grant.setSelectedBatch({
      for (final id in ids) id: true,
    }, revision: partial.revision);
    expect(large.state.selected, orderedEquals(full.selected));
    expect(partial.selected.contains('31'), isFalse);
    expect(full.selected.contains('31'), isTrue);
  });
}
