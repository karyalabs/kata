import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  final order = KataFocusOrder(['a', 'b', 'c', 'd']);

  test('moving clamps at edges and wraps only on request', () {
    expect(order.move('b', 1), 'c');
    expect(order.move('a', -1), 'a');
    expect(order.move('c', 8), 'd');
    expect(order.move('a', -1, wrap: true), 'd');
    expect(order.move('c', 3, wrap: true), 'b');
  });

  test('unknown and empty sources do not invent a destination', () {
    final empty = KataFocusOrder<String>([]);
    expect(order.move('missing', 1), isNull);
    expect(empty.move(null, -1, wrap: true), isNull);
    expect(empty.restore('b', previous: order), isNull);
  });

  test('restore follows identity and old neighbors even after reordering', () {
    final next = KataFocusOrder(['x', 'd', 'a', 'c']);
    expect(next.restore('a', previous: order), 'a');
    expect(next.restore('b', previous: order), 'c');
    final shorter = KataFocusOrder(['x', 'a']);
    expect(shorter.restore('d', previous: order), 'a');
    expect(shorter.restore(null, previous: order), 'x');
    expect(KataFocusOrder(['x']).restore('d', previous: order), 'x');
  });

  test('restore returns the current instance of a surviving stop', () {
    final first = Uri.parse('/first');
    final last = Uri.parse('/last');
    final previous = KataFocusOrder([first, Uri.parse('/middle'), last]);
    final next = KataFocusOrder([Uri.parse('/last'), Uri.parse('/first')]);

    expect(next.restore(first, previous: previous), same(next.stops.last));
    expect(
      next.restore(previous.stops[1], previous: previous),
      same(next.stops.first),
    );
    final shorter = KataFocusOrder([Uri.parse('/first')]);
    expect(
      shorter.restore(last, previous: previous),
      same(shorter.stops.single),
    );
  });

  test('duplicate IDs fail and caller mutation cannot change a snapshot', () {
    expect(() => KataFocusOrder([1, 1]), throwsArgumentError);
    final source = [1, 2];
    final snapshot = KataFocusOrder(source);
    source.clear();
    expect(snapshot.move(1, 1), 2);
    expect(snapshot.stops.clear, throwsUnsupportedError);
  });
}
