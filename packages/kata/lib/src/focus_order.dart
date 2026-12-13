part of '../kata.dart';

/// The eligible stops of an ordered group, in logical reading order.
///
/// A binding maps physical keys to signed steps and applies the returned
/// destination. Neither this snapshot nor its IDs hold platform focus.
final class KataFocusOrder<T extends Object> {
  KataFocusOrder(Iterable<T> ids) : stops = List.unmodifiable(ids) {
    for (final (index, id) in stops.indexed) {
      if (_indices.containsKey(id)) {
        throw ArgumentError.value(id, 'ids', 'Duplicate focus stop');
      }
      _indices[id] = index;
    }
  }

  /// Stable, unique IDs. Omit disabled or unavailable stops.
  final List<T> stops;
  final _indices = <T, int>{};

  /// Move in logical order. Stay at an edge unless wrapping is requested.
  /// An unknown source has no destination.
  T? move(T? from, int delta, {bool wrap = false}) {
    final index = _indices[from];
    if (index == null) {
      return null;
    }

    final next = index + delta;
    return stops[wrap ? next % stops.length : next.clamp(0, stops.length - 1)];
  }

  // Both endpoints are eligible. A reverse gesture still yields reading order.
  Iterable<T> _rangeBetween(T anchor, T target) {
    final from = _indices[anchor]!;
    final to = _indices[target]!;
    final (start, end) = from <= to ? (from, to) : (to, from);
    return stops.getRange(start, end + 1);
  }

  /// Restore a stop after the order changes. Prefer the same ID, then the
  /// next survivor in the previous order, then the previous survivor.
  /// A fresh or disjoint group starts at its first eligible stop.
  /// Equal IDs resolve to the instance in the current [stops].
  T? restore(T? from, {required KataFocusOrder<T> previous}) {
    if (_indices[from] case final current?) {
      return stops[current];
    }

    final index = previous._indices[from];
    if (index != null) {
      for (final id in previous.stops.skip(index + 1)) {
        if (_indices[id] case final current?) {
          return stops[current];
        }
      }
      for (var i = index - 1; i >= 0; i--) {
        final id = previous.stops[i];
        if (_indices[id] case final current?) {
          return stops[current];
        }
      }
    }
    return stops.firstOrNull;
  }
}
