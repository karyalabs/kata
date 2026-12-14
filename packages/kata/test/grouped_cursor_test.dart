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
    cursor.changes.listen((_) => visits.add(cursor.active));
    cursor
      ..moveItem(1)
      ..moveByGroupSlots(2)
      ..moveByGroupSlots(20)
      ..moveByGroupSlots(2)
      ..moveByGroupSlots(-2);
    expect(visits, [
      (groupId: 'a', itemId: '3'),
      (groupId: 'b', itemId: '1'),
      (groupId: 'c', itemId: '1'),
      (groupId: 'a', itemId: '3'),
    ]);
    cursor.replaceGroups([group('empty', '')]);
    cursor.moveByGroupSlots(-1);
    expect(cursor.active, isNull);
  });

  test(
    'synchronous movement skips unavailable rows and remembers the last item in each group',
    () {
      final visits = <GroupedLocation?>[];
      cursor.changes.listen((_) => visits.add(cursor.active));
      cursor
        ..moveItem(1)
        ..moveGroup(1)
        ..moveItem(1)
        ..moveGroup(1)
        ..moveGroup(-1)
        ..moveGroup(1);
      expect(visits, [
        (groupId: 'a', itemId: '3'),
        (groupId: 'b', itemId: '1'),
        (groupId: 'b', itemId: '2'),
        (groupId: 'a', itemId: '3'),
        (groupId: 'b', itemId: '2'),
      ]);
      expect(cursor.indexOf('b'), 3);
      expect(cursor.groups.first.indexOf('3'), 2);
    },
  );

  test('moving groups and replacing items repairs inactive memory by ID', () {
    cursor
      ..moveGroup(1)
      ..moveItem(1)
      ..moveGroup(-1)
      ..replaceGroups([group('b', '413'), group('a', '31')]);
    expect(cursor.active, (groupId: 'a', itemId: '1'));
    cursor.moveGroup(-1);
    expect(cursor.active, (groupId: 'b', itemId: '3'));
  });

  test(
    'losing the active group prefers an old neighbor before a new arrival',
    () {
      cursor.replaceGroups([group('new'), group('b')]);
      expect(cursor.active, (groupId: 'b', itemId: '1'));
      cursor.replaceGroups([group('b', '-')]);
      cursor.moveItem(1);
      cursor.moveGroup(-1);
      expect(cursor.active, isNull);
      cursor.replaceGroups([group('a', '-3')]);
      expect(cursor.active, (groupId: 'a', itemId: '3'));
    },
  );

  test('explicit entry checks both IDs and eligibility', () {
    expect(cursor.highlight((groupId: 'b', itemId: '3')), Outcome.changed);
    expect(cursor.highlight((groupId: 'b', itemId: '3')), Outcome.unchanged);
    expect(cursor.highlight((groupId: 'a', itemId: '-')), Outcome.disabled);
    expect(cursor.highlight((groupId: 'a', itemId: '4')), Outcome.unknown);
    expect(cursor.highlight((groupId: 'gone', itemId: '3')), Outcome.unknown);
    expect(cursor.active, (groupId: 'b', itemId: '3'));
  });

  test('invalid replacements leave the old collection usable', () {
    expect(() => group('a', '11'), throwsArgumentError);
    expect(() => group(' '), throwsArgumentError);
    expect(
      () => cursor.replaceGroups([group('x'), group('x')]),
      throwsArgumentError,
    );
    cursor.moveGroup(1);
    expect(cursor.active, (groupId: 'b', itemId: '1'));
  });

  test('observers cannot move or dispose the cursor while notified', () {
    cursor.changes.listen((_) {
      expect(() => cursor.moveGroup(1), throwsStateError);
      expect(cursor.dispose, throwsStateError);
    });
    cursor.moveItem(1);
    expect(cursor.active, (groupId: 'a', itemId: '3'));
  });
}
