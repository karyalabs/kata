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

    // Limit the step before adding, so a large one cannot overflow.
    return stops[wrap
        ? (index + delta.remainder(stops.length)) % stops.length
        : index + delta.clamp(-index, stops.length - 1 - index)];
  }

  // Layout positions include unavailable slots. Search eligible stops by
  // their layout position so even a long disabled run takes logarithmic time.
  T? _moveByPosition(T? from, int delta, Map<T, int> positions) {
    final start = positions[from];
    if (start == null) {
      return null;
    }
    // Clamp before adding to avoid overflowing a large signed delta.
    if (delta >= positions[stops.last]! - start) {
      return stops.last;
    }
    if (delta <= positions[stops.first]! - start) {
      return stops.first;
    }

    final target = start + delta;
    var low = 0;
    var high = stops.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (positions[stops[mid]]! < target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    // The lower bound is the next stop. Backward moves need its predecessor
    // only when the exact destination is unavailable.
    if (delta < 0 && positions[stops[low]]! != target) {
      return stops[low - 1];
    }
    return stops[low];
  }

  // Both endpoints are eligible. A reverse gesture still yields reading order.
  (int start, int end) _rangeBounds(T anchor, T target) {
    final from = _indices[anchor]!;
    final to = _indices[target]!;
    return from <= to ? (from, to) : (to, from);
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
