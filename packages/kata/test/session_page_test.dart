import 'dart:convert';

import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  late SelectionController list;
  late SelectionSession session;

  setUp(() {
    list = SelectionController(
      const [
        Choice('a', 'First'),
        Choice('secret', 'Confidential'),
        Choice('b', 'Locked', enabled: false),
        Choice('c', 'Read only'),
        Choice('d', 'Last'),
      ],
      initialSelection: ['secret', 'd'],
    );
    addTearDown(list.dispose);
    session = SelectionSession(
      list,
      visible: ['d', 'a', 'b', 'c'],
      writable: ['a', 'b', 'd'],
    );
    addTearDown(session.revoke);
  });

  test('offers from different pages compose into one atomic request', () {
    final first = session.snapshotPage(limit: 1)!;
    final next = session.snapshotPage(limit: 3, after: first)!;
    expect(first.hasMore, isTrue);
    expect(first.offset, 0);
    expect(next.offset, 1);
    expect(next.hasMore, isFalse);
    expect(next.total, 4);
    expect(next.snapshot.items.map((item) => item.id), ['b', 'c', 'd']);
    expect(
      next.snapshot.items.take(2).every((row) => row.request == null),
      isTrue,
    );
    expect(jsonEncode(next), isNot(contains('secret')));
    expect(jsonEncode(next), isNot(contains('Confidential')));
    expect(
      session.snapshotPage(limit: 1, after: next)!.snapshot.items,
      isEmpty,
    );
    expect(session.snapshot().toJson().keys, [
      'version',
      'session',
      'revision',
      'items',
    ]);
    final requests = jsonDecode(
      jsonEncode([
        first.snapshot.items.single.request,
        next.snapshot.items.last.request,
      ]),
    );
    expect(session.applyBatch(requests), SelectionResult.changed);
    expect(list.state.selected, {'a', 'secret'});
    expect(session.snapshotPage(limit: 1, after: first), isNull);
    expect(
      session.snapshotPage(limit: 1)!.snapshot.items.single.selected,
      isTrue,
    );
  });

  test('a page cannot cross grants or survive a changed collection', () {
    final first = session.snapshotPage(limit: 1)!;
    final other = SelectionSession(list, visible: ['secret']);
    addTearDown(other.revoke);
    expect(
      () => other.snapshotPage(limit: 2, after: first),
      throwsArgumentError,
    );
    list.replaceItems(list.state.items.reversed);
    expect(
      () => session.snapshotPage(limit: 2, after: first),
      throwsStateError,
    );
  });

  test('empty grants stop immediately and expiry prevents reading', () {
    final empty = SelectionSession(list, visible: []);
    addTearDown(empty.revoke);
    final page = empty.snapshotPage(limit: 2)!;
    expect(page.hasMore, isFalse);
    expect(page.total, 0);
    expect(() => empty.snapshotPage(limit: 0), throwsRangeError);
    final expired = SelectionSession(
      list,
      visible: ['a'],
      lifetime: Duration.zero,
    );
    addTearDown(expired.revoke);
    expect(() => expired.snapshotPage(limit: 1), throwsStateError);
    session.revoke();
    expect(() => session.snapshotPage(limit: 1), throwsStateError);
  });
}
