part of '../kata.dart';

/// Physical screen directions, independent of reading order.
enum SpatialDirection {
  left,
  right,
  up,
  down;

  SpatialDirection get opposite => switch (this) {
    left => right,
    right => left,
    up => down,
    down => up,
  };
}

/// Edges in one coordinate space, with positive Y pointing down.
typedef SpatialBounds = ({
  double left,
  double top,
  double right,
  double bottom,
});

/// A lane overlaps the source on the axis perpendicular to travel.
/// A diagonal is considered only if there are no targets in that lane.
enum SpatialRelation { unavailable, outsideDirection, lane, diagonal }

/// Distances from the source. Only forward candidates have a score.
typedef SpatialCandidate = ({
  SpatialRelation relation,
  double? distanceSquared,
  double? crossAxisDrift,
});

/// An immutable account of one directional key press.
///
/// [destination] stays at [source] at an edge. It is null when the source
/// itself is unavailable. Only keep the previous decision for reversal.
final class SpatialDecision<T extends Object> {
  SpatialDecision._(
    this.source,
    this.direction,
    this.destination,
    this.retraced,
    Map<T, SpatialCandidate> candidates,
    Map<T, SpatialBounds?> bounds,
  ) : candidates = Map.unmodifiable(candidates),
      _bounds = Map.unmodifiable(bounds);

  final T source;
  final SpatialDirection direction;
  final T? destination;

  /// True when an immediate reversal returned to the previous source.
  final bool retraced;

  /// Every other target and its relation to the source, in tie-break order.
  final Map<T, SpatialCandidate> candidates;
  final Map<T, SpatialBounds?> _bounds;

  bool _matches(Map<T, SpatialBounds?> next) {
    if (next.length != _bounds.length) {
      return false;
    }
    final keys = _bounds.keys.iterator;
    for (final entry in next.entries) {
      if (!keys.moveNext() ||
          keys.current != entry.key ||
          _bounds[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}

/// Resolve one physical move from measured rectangles. Use null for disabled
/// targets. Empty and non-finite bounds are also unavailable.
///
/// Prefer lane overlap, then the shortest edge-to-edge distance, then the
/// smallest perpendicular center drift. Ties within floating-point precision
/// use map iteration order.
/// Supply [previous] only for consecutive navigation in the same region.
SpatialDecision<T> resolveSpatialFocus<T extends Object>({
  required T source,
  required SpatialDirection direction,
  required Map<T, SpatialBounds?> bounds,
  SpatialDecision<T>? previous,
}) {
  final origin = bounds[source];
  final candidates = <T, SpatialCandidate>{};
  T? destination;
  var retraced = false;

  if (origin != null && _usable(origin)) {
    final start = _project(origin, direction);
    destination = source;
    SpatialCandidate? best;
    for (final entry in bounds.entries) {
      if (entry.key == source) {
        continue;
      }
      final score = _measure(start, entry.value, direction);
      candidates[entry.key] = score;
      if (score.distanceSquared != null &&
          (best == null || _better(score, best))) {
        best = score;
        destination = entry.key;
      }
    }

    // A wide tile can have several equally good neighbors on the way back.
    // Never jump through a newly inserted tile or restore a removed target.
    if (previous != null &&
        previous.destination == source &&
        previous.direction == direction.opposite &&
        candidates[previous.source]?.distanceSquared != null &&
        previous._matches(bounds)) {
      destination = previous.source;
      retraced = true;
    }
  }

  return SpatialDecision._(
    source,
    direction,
    destination,
    retraced,
    candidates,
    bounds,
  );
}

bool _usable(SpatialBounds box) =>
    box.left.isFinite &&
    box.top.isFinite &&
    box.right.isFinite &&
    box.bottom.isFinite &&
    box.left < box.right &&
    box.top < box.bottom;

// Rotate or reflect into a coordinate system where travel is always positive.
typedef _Projection = ({double near, double far, double start, double end});

_Projection _project(SpatialBounds box, SpatialDirection direction) {
  return switch (direction) {
    SpatialDirection.right => (
      near: box.left,
      far: box.right,
      start: box.top,
      end: box.bottom,
    ),
    SpatialDirection.left => (
      near: -box.right,
      far: -box.left,
      start: box.top,
      end: box.bottom,
    ),
    SpatialDirection.down => (
      near: box.top,
      far: box.bottom,
      start: box.left,
      end: box.right,
    ),
    SpatialDirection.up => (
      near: -box.bottom,
      far: -box.top,
      start: box.left,
      end: box.right,
    ),
  };
}

SpatialCandidate _measure(
  _Projection from,
  SpatialBounds? box,
  SpatialDirection direction,
) {
  if (box == null || !_usable(box)) {
    return (
      relation: SpatialRelation.unavailable,
      distanceSquared: null,
      crossAxisDrift: null,
    );
  }
  final to = _project(box, direction);
  // Both edges must advance. A containing panel is not a neighbor.
  if (to.near <= from.near || to.far <= from.far) {
    return (
      relation: SpatialRelation.outsideDirection,
      distanceSquared: null,
      crossAxisDrift: null,
    );
  }

  final overlap = from.start < to.end && to.start < from.end;
  final forward = to.near > from.far ? to.near - from.far : 0.0;
  final cross = overlap
      ? 0.0
      : (from.start >= to.end ? from.start - to.end : to.start - from.end);
  return (
    relation: overlap ? SpatialRelation.lane : SpatialRelation.diagonal,
    distanceSquared: forward * forward + cross * cross,
    crossAxisDrift: ((to.start - from.start) + (to.end - from.end)).abs() / 2,
  );
}

bool _better(SpatialCandidate candidate, SpatialCandidate best) {
  if (candidate.relation != best.relation) {
    return candidate.relation == SpatialRelation.lane;
  }
  final distance = _compareMeasurement(
    candidate.distanceSquared!,
    best.distanceSquared!,
  );
  if (distance != 0) {
    return distance < 0;
  }
  return _compareMeasurement(candidate.crossAxisDrift!, best.crossAxisDrift!) <
      0;
}

// Splitting a row into thirds introduces rounding noise even on symmetric
// screens. Preserve declaration order for effectively equal distances.
int _compareMeasurement(double a, double b) {
  final scale = a > b ? a : b;
  if ((a - b).abs() <= 1e-12 * (scale < 1 ? 1 : scale)) {
    return 0;
  }
  return a.compareTo(b);
}
