import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  late SelectionController list;
  late SelectionPort port;

  setUp(() {
    list = SelectionController(
      const [
        Choice('hidden', 'Private'),
        Choice('a', 'Duplicate'),
        Choice('off', 'Unavailable', enabled: false),
        Choice('hidden2', 'Private'),
        Choice('b', 'Duplicate'),
        Choice('c', 'Last'),
      ],
      initialSelection: ['hidden', 'b'],
    );
    addTearDown(list.dispose);
    port = SelectionPort(
      list,
      visible: ['c', 'b', 'off', 'a', 'c'],
      writable: ['b', 'off', 'a'],
    );
  });

  test('pages use granted display order and preserve absolute offers', () {
    final first = port.readPage(limit: 2)!;
    expect(first.total, 4);
    expect(first.items.map((row) => row.id), ['a', 'off']);
    expect(first.items.first.action, SelectionAction.select);
    expect(first.items.last.action, isNull);
    expect(first.items.clear, throwsUnsupportedError);
    final second = port.readPage(
      limit: 3,
      offset: 2,
      revision: first.revision,
    )!;
    expect(second.items.map((row) => row.id), ['b', 'c']);
    expect(second.items.first.action, SelectionAction.deselect);
    expect(second.items.last.action, isNull);
    expect([...first.items, ...second.items], port.read().items);
    expect(list.state.revision, 0);
  });

  test('stale continuations never mix revisions or expose changed grants', () {
    final first = port.readPage(limit: 1)!;
    list.dispatch(SelectionAction.toggle, target: 'hidden');
    expect(
      port.readPage(limit: 1, offset: 1, revision: first.revision),
      isNull,
    );
    expect(port.readPage(limit: 1)!.revision, list.state.revision);
    list.replaceItems(list.state.items.reversed);
    expect(
      () => port.readPage(limit: 1, revision: first.revision),
      throwsStateError,
    );
    expect(first.items.single.id, 'a');
  });

  test('empty and sparse grants never use absolute source offsets', () {
    final large = SelectionController([
      for (var i = 0; i < 1000; i++) Choice('$i', 'Row $i'),
    ]);
    addTearDown(large.dispose);
    final sparse = SelectionPort(large, visible: ['999', '40']);
    final last = sparse.readPage(limit: 1, offset: 1)!;
    expect(last.total, 2);
    expect(last.items.single.id, '999');
    expect(sparse.readPage(limit: 1, offset: 2)!.items, isEmpty);
    expect(sparse.readPage(limit: 1, offset: 999)!.items, isEmpty);
    final empty = SelectionPort(large, visible: []).readPage(limit: 5)!;
    expect(empty.total, 0);
    expect(empty.items, isEmpty);
  });

  test('invalid bounds and revoked ports reject reads', () {
    expect(() => port.readPage(limit: 0), throwsRangeError);
    expect(() => port.readPage(limit: -1), throwsRangeError);
    expect(() => port.readPage(limit: 1, offset: -1), throwsRangeError);
    port.revoke();
    expect(() => port.readPage(limit: 1), throwsStateError);
  });
}
