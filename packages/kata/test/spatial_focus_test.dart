import 'package:kata/kata.dart';
import 'package:test/test.dart';

SpatialBounds box(double x, double y, {double w = 10, double h = 10}) =>
    (left: x, top: y, right: x + w, bottom: y + h);

void main() {
  test('a farther lane beats a close diagonal and records every rejection', () {
    final move = resolveSpatialFocus(
      source: 'origin',
      direction: SpatialDirection.right,
      bounds: {
        'origin': box(0, 0),
        'behind': box(-11, 0),
        'diagonal': box(11, 10),
        'lane': box(35, 9),
        'disabled': null,
        'empty': box(12, 0, w: 0),
        'invalid': box(double.nan, 0),
        'container': box(-1, -1, w: 40, h: 40),
      },
    );
    expect(move.destination, 'lane');
    expect(move.candidates['diagonal']!.relation, SpatialRelation.diagonal);
    expect(move.candidates['lane']!.distanceSquared, 625);
    for (final id in ['empty', 'disabled', 'invalid']) {
      expect(move.candidates[id]!.relation, SpatialRelation.unavailable);
    }
    for (final id in ['container', 'behind']) {
      expect(move.candidates[id]!.relation, SpatialRelation.outsideDirection);
    }
  });

  test('compares diagonal gaps, then center drift, then declaration order', () {
    final bounds = {
      'a': box(0, 0),
      'far': box(20, 11),
      'drift': box(13, 14, h: 30),
      'first': box(13, 14),
      'second': box(13, -14),
    };
    final move = resolveSpatialFocus(
      source: 'a',
      direction: SpatialDirection.right,
      bounds: bounds,
    );
    expect(move.destination, 'first');
    expect(move.candidates['first']!.distanceSquared, 25);
  });

  test('a tall destination remembers which smaller card entered it', () {
    final bounds = {
      'top': box(0, 0),
      'bottom': box(0, 12),
      'tall': box(12, 0, h: 22),
    };
    final toTall = resolveSpatialFocus(
      source: 'bottom',
      direction: SpatialDirection.right,
      bounds: bounds,
    );
    bounds.clear();
    final back = resolveSpatialFocus(
      source: 'tall',
      direction: SpatialDirection.left,
      previous: toTall,
      bounds: {
        'top': box(0, 0),
        'bottom': box(0, 12),
        'tall': box(12, 0, h: 22),
      },
    );
    expect(back.destination, 'bottom');
    expect(back.retraced, isTrue);
    expect(back.candidates.clear, throwsUnsupportedError);
  });

  test(
    'layout changes invalidate reversal even when both endpoints survive',
    () {
      final bounds = {'a': box(0, 0), 'b': box(0, 40)};
      final down = resolveSpatialFocus(
        source: 'a',
        direction: SpatialDirection.down,
        bounds: bounds,
      );
      expect(down.destination, 'b');
      bounds['new'] = box(0, 20);
      final up = resolveSpatialFocus(
        source: 'b',
        direction: SpatialDirection.up,
        bounds: bounds,
        previous: down,
      );
      expect(up.destination, 'new');
      expect(up.retraced, isFalse);
    },
  );

  test('edges hold, missing sources yield no destination', () {
    final bounds = {1: box(0, 0), 2: box(0, -15)};
    expect(
      resolveSpatialFocus(
        source: 1,
        direction: SpatialDirection.down,
        bounds: bounds,
      ).destination,
      1,
    );
    expect(
      resolveSpatialFocus(
        source: 3,
        direction: SpatialDirection.down,
        bounds: bounds,
      ).destination,
      isNull,
    );
  });

  test(
    'fractional thirds on a TV preserve declaration order for symmetric cards',
    () {
      const unit = 382 / 6;
      final decision = resolveSpatialFocus(
        source: 'middle',
        direction: SpatialDirection.left,
        bounds: {
          'middle': box(100, 85, h: 374),
          'top': box(82, 85, h: 2 * unit - 8),
          'bottom': box(82, 85 + 4 * unit, h: 2 * unit - 8),
        },
      );
      expect(decision.destination, 'top');
    },
  );
}
