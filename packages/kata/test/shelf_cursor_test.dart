import 'package:kata/kata.dart';
import 'package:test/test.dart';

KataShelf shelf(String id, [String ids = '123']) => KataShelf(
  id: id,
  label: id,
  items: [
    for (final key in ids.split('')) Choice(key, key, enabled: key != '-'),
  ],
);

void main() {
  late ShelfCursor cursor;
  setUp(() {
    cursor = ShelfCursor([
      shelf('a', '1-3'),
      shelf('empty', ''),
      shelf('locked', '-'),
      shelf('b'),
    ]);
    addTearDown(cursor.dispose);
  });

  test(
    'synchronous movement skips unavailable rows and remembers each column',
    () {
      final visits = <ShelfLocation?>[];
      cursor.changes.listen((_) => visits.add(cursor.active));
      cursor
        ..moveItem(1)
        ..moveShelf(1)
        ..moveItem(1)
        ..moveShelf(1)
        ..moveShelf(-1)
        ..moveShelf(1);
      expect(visits, [
        (shelfId: 'a', itemId: '3'),
        (shelfId: 'b', itemId: '1'),
        (shelfId: 'b', itemId: '2'),
        (shelfId: 'a', itemId: '3'),
        (shelfId: 'b', itemId: '2'),
      ]);
      expect(cursor.indexOf('b'), 3);
      expect(cursor.shelves.first.indexOf('3'), 2);
    },
  );

  test('moving rows and replacing items repairs inactive memory by ID', () {
    cursor
      ..moveShelf(1)
      ..moveItem(1)
      ..moveShelf(-1)
      ..replaceShelves([shelf('b', '413'), shelf('a', '31')]);
    expect(cursor.active, (shelfId: 'a', itemId: '1'));
    cursor.moveShelf(-1);
    expect(cursor.active, (shelfId: 'b', itemId: '3'));
  });

  test(
    'losing the active shelf prefers an old neighbor before a new arrival',
    () {
      cursor.replaceShelves([shelf('new'), shelf('b')]);
      expect(cursor.active, (shelfId: 'b', itemId: '1'));
      cursor.replaceShelves([shelf('b', '-')]);
      cursor.moveItem(1);
      cursor.moveShelf(-1);
      expect(cursor.active, isNull);
      cursor.replaceShelves([shelf('a', '-3')]);
      expect(cursor.active, (shelfId: 'a', itemId: '3'));
    },
  );

  test('explicit entry checks both IDs and eligibility', () {
    expect(cursor.highlight((shelfId: 'b', itemId: '3')), Outcome.changed);
    expect(cursor.highlight((shelfId: 'b', itemId: '3')), Outcome.unchanged);
    expect(cursor.highlight((shelfId: 'a', itemId: '-')), Outcome.disabled);
    expect(cursor.highlight((shelfId: 'a', itemId: '4')), Outcome.unknown);
    expect(cursor.highlight((shelfId: 'gone', itemId: '3')), Outcome.unknown);
    expect(cursor.active, (shelfId: 'b', itemId: '3'));
  });

  test('invalid replacements leave the old catalog usable', () {
    expect(() => shelf('a', '11'), throwsArgumentError);
    expect(() => shelf(' '), throwsArgumentError);
    expect(
      () => cursor.replaceShelves([shelf('x'), shelf('x')]),
      throwsArgumentError,
    );
    cursor.moveShelf(1);
    expect(cursor.active, (shelfId: 'b', itemId: '1'));
  });

  test('observers cannot move or dispose the cursor while notified', () {
    cursor.changes.listen((_) {
      expect(() => cursor.moveShelf(1), throwsStateError);
      expect(cursor.dispose, throwsStateError);
    });
    cursor.moveItem(1);
    expect(cursor.active, (shelfId: 'a', itemId: '3'));
  });
}
