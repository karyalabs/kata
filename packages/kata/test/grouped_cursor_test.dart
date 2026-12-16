import 'package:kata/kata.dart';
import 'package:test/test.dart';

ChoiceGroup group(String id, [String ids = '123']) => ChoiceGroup(
  id: id,
  label: id,
  items: [
    for (final key in ids.split('')) Choice(key, key, enabled: key != '-'),
  ],
);

void main() {
  late GroupedCursor cursor;
  setUp(() {
    cursor = GroupedCursor([
      group('a', '1-3'),
      group('empty', ''),
      group('locked', '-'),
      group('b'),
    ]);
    addTearDown(cursor.dispose);
  });

  test('group pages count unavailable slots and restore remembered items', () {
    cursor.replaceGroups([...cursor.groups, group('c')]);
    final visits = <GroupedLocation?>[];
    cursor.transitions
        .where((event) => event.result == ResultCode.changed)
        .listen((event) => visits.add(event.after.active));
    cursor
      ..apply(const MoveActive(by: 1))
      ..apply(const MoveGroup(by: 2, countEmpty: true))
      ..apply(const MoveGroup(by: 20, countEmpty: true))
      ..apply(const MoveGroup(by: 2, countEmpty: true))
      ..apply(const MoveGroup(by: -2, countEmpty: true));
    expect(visits, [
      (groupId: 'a', itemId: '3'),
      (groupId: 'b', itemId: '1'),
      (groupId: 'c', itemId: '1'),
      (groupId: 'a', itemId: '3'),
    ]);
    cursor.replaceGroups([group('empty', '')]);
    cursor.apply(const MoveGroup(by: -1, countEmpty: true));
    expect(cursor.active, isNull);
  });

  test('item pages count disabled slots and remember the final card', () {
    cursor.replaceGroups([group('a', '1-345'), group('b')]);
    final visits = <GroupedLocation?>[];
    cursor.transitions
        .where((event) => event.result == ResultCode.changed)
        .listen((event) => visits.add(event.after.active));

    cursor
      ..apply(const MoveActive(by: 2, countDisabled: true))
      ..apply(const MoveActive(by: -1, countDisabled: true))
      ..apply(const MoveActive(by: 1, countDisabled: true))
      ..apply(const MoveGroup(by: 1))
      ..apply(const MoveActive(by: 1))
      ..apply(const MoveGroup(by: -1));

    expect(visits, [
      (groupId: 'a', itemId: '3'),
      (groupId: 'a', itemId: '1'),
      (groupId: 'a', itemId: '3'),
      (groupId: 'b', itemId: '1'),
      (groupId: 'b', itemId: '2'),
      (groupId: 'a', itemId: '3'),
    ]);
  });

  test('item pages stop at eligible edges and ignore an empty cursor', () {
    cursor.replaceGroups([group('a', '123-'), group('b')]);
    cursor.apply(const MoveActive(by: 3, countDisabled: true));
    expect(cursor.active, (groupId: 'a', itemId: '3'));
    final revision = cursor.revision;
    cursor
      ..apply(const MoveActive(by: 0, countDisabled: true))
      ..apply(const MoveActive(by: 100, countDisabled: true));
    expect(cursor.revision, revision);

    cursor.replaceGroups([group('a', '-321'), group('b')]);
    cursor.apply(const MoveActive(by: 2, countDisabled: true));
    expect(cursor.active, (groupId: 'a', itemId: '1'));
    cursor.apply(const MoveActive(by: -100, countDisabled: true));
    expect(cursor.active, (groupId: 'a', itemId: '3'));

    cursor.replaceGroups([group('locked', '-')]);
    final emptyRevision = cursor.revision;
    cursor.apply(const MoveActive(by: 1, countDisabled: true));
    expect(cursor.active, isNull);
    expect(cursor.revision, emptyRevision);
  });

  test('synchronous movement skips unavailable rows and remembers the last item in each group', () {
    final visits = <GroupedLocation?>[];
    cursor.transitions
        .where((event) => event.result == ResultCode.changed)
        .listen((event) => visits.add(event.after.active));
    cursor
      ..apply(const MoveActive(by: 1))
      ..apply(const MoveGroup(by: 1))
      ..apply(const MoveActive(by: 1))
      ..apply(const MoveGroup(by: 1))
      ..apply(const MoveGroup(by: -1))
      ..apply(const MoveGroup(by: 1));
    expect(visits, [
      (groupId: 'a', itemId: '3'),
      (groupId: 'b', itemId: '1'),
      (groupId: 'b', itemId: '2'),
      (groupId: 'a', itemId: '3'),
      (groupId: 'b', itemId: '2'),
    ]);
    expect(cursor.indexOf('b'), 3);
    expect(cursor.groups.first.indexOf('3'), 2);
  });

  test('moving groups and replacing items repairs inactive memory by ID', () {
    cursor
      ..apply(const MoveGroup(by: 1))
      ..apply(const MoveActive(by: 1))
      ..apply(const MoveGroup(by: -1))
      ..replaceGroups([group('b', '413'), group('a', '31')]);
    expect(cursor.active, (groupId: 'a', itemId: '1'));
    cursor.apply(const MoveGroup(by: -1));
    expect(cursor.active, (groupId: 'b', itemId: '3'));
  });

  test(
    'losing the active group prefers an old neighbor before a new arrival',
    () {
      cursor.replaceGroups([group('new'), group('b')]);
      expect(cursor.active, (groupId: 'b', itemId: '1'));
      cursor.replaceGroups([group('b', '-')]);
      cursor.apply(const MoveActive(by: 1));
      cursor.apply(const MoveGroup(by: -1));
      expect(cursor.active, isNull);
      cursor.replaceGroups([group('a', '-3')]);
      expect(cursor.active, (groupId: 'a', itemId: '3'));
    },
  );

  test('explicit entry checks both IDs and eligibility', () {
    expect(
      cursor.apply(const HighlightChoice(groupId: 'b', itemId: '3')),
      ResultCode.changed,
    );
    expect(
      cursor.apply(const HighlightChoice(groupId: 'b', itemId: '3')),
      ResultCode.unchanged,
    );
    expect(
      cursor.apply(const HighlightChoice(groupId: 'a', itemId: '-')),
      ResultCode.disabled,
    );
    expect(
      cursor.apply(const HighlightChoice(groupId: 'a', itemId: '4')),
      ResultCode.unknown,
    );
    expect(
      cursor.apply(const HighlightChoice(groupId: 'gone', itemId: '3')),
      ResultCode.unknown,
    );
    expect(cursor.active, (groupId: 'b', itemId: '3'));
  });

  test('moving an item publishes only its final location', () {
    cursor.replaceGroups([group('a', 'x-3'), group('b')]);
    cursor.apply(const MoveGroup(by: 1));
    cursor.apply(const MoveActive(by: 1));
    cursor.apply(const MoveGroup(by: -1));
    final before = cursor.revision;
    final visits = <GroupedLocation?>[];
    cursor.transitions
        .where((event) => event.result == ResultCode.changed)
        .listen((event) => visits.add(event.after.active));

    const target = (groupId: 'b', itemId: 'x');
    cursor.replaceGroups([
      group('a', '-3'),
      group('b', '1x23'),
    ], active: target);

    expect(cursor.revision, before + 1);
    expect(visits, [target]);
    cursor.apply(const MoveGroup(by: -1));
    expect(cursor.active, (groupId: 'a', itemId: '3'));
    cursor.apply(const MoveGroup(by: 1));
    expect(cursor.active, target);
  });

  test('replacement can enter a newly inserted group at a specific item', () {
    const target = (groupId: 'new', itemId: '3');
    cursor.replaceGroups([group('a'), group('new', '1-3')], active: target);

    expect(cursor.active, target);
    cursor.apply(const MoveActive(by: -1));
    expect(cursor.active, (groupId: 'new', itemId: '1'));
  });

  test('an invalid destination preserves the collection and group memory', () {
    cursor.apply(const MoveGroup(by: 1));
    cursor.apply(const MoveActive(by: 1));
    cursor.apply(const MoveGroup(by: -1));
    final before = cursor.groups;
    final revision = cursor.revision;
    var notifications = 0;
    cursor.transitions.listen((_) => notifications++);

    for (final invalid in [
      (groupId: 'b', itemId: '2'),
      (groupId: 'a', itemId: '1'),
      (groupId: 'a', itemId: '-'),
    ]) {
      expect(
        () => cursor.replaceGroups([group('a', '-3')], active: invalid),
        throwsArgumentError,
      );
      expect(cursor.groups, same(before));
      expect(cursor.active, (groupId: 'a', itemId: '1'));
      expect(cursor.revision, revision);
    }
    expect(notifications, 0);
    cursor.apply(const MoveGroup(by: 1));
    expect(cursor.active, (groupId: 'b', itemId: '2'));
  });

  test('invalid replacements leave the old collection usable', () {
    expect(() => group('a', '11'), throwsArgumentError);
    expect(() => group(' '), throwsArgumentError);
    expect(
      () => cursor.replaceGroups([group('x'), group('x')]),
      throwsArgumentError,
    );
    cursor.apply(const MoveGroup(by: 1));
    expect(cursor.active, (groupId: 'b', itemId: '1'));
  });

  test('observers cannot move or dispose the cursor while notified', () {
    cursor.transitions.listen((_) {
      expect(() => cursor.apply(const MoveGroup(by: 1)), throwsStateError);
      expect(
        () => cursor.apply(const MoveActive(by: 1, countDisabled: true)),
        throwsStateError,
      );
      expect(cursor.dispose, throwsStateError);
    });
    cursor.apply(const MoveActive(by: 1));
    expect(cursor.active, (groupId: 'a', itemId: '3'));
  });
}
