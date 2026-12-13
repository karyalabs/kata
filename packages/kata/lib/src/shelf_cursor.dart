part of '../kata.dart';

/// A row of choices in a two-dimensional catalog.
///
/// Shelf IDs are unique across the catalog. Choice IDs are local to a shelf.
/// Reuse unchanged shelves across updates to retain their lookup tables.
final class KataShelf {
  KataShelf({
    required this.id,
    required this.label,
    required Iterable<Choice> items,
  }) : items = List.unmodifiable(_indexChoices(items).values) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Expected a nonempty shelf ID');
    }
  }

  final String id;
  final String label;
  final List<Choice> items;

  // Navigation tables are only needed for shelves the user enters.
  late final bool _available = items.any((item) => item.enabled);
  late final _order = KataFocusOrder([
    for (final item in items)
      if (item.enabled) item.id,
  ]);
  late final _positions = {
    for (final (index, item) in items.indexed) item.id: index,
  };

  /// Physical list index, including disabled choices.
  int? indexOf(String itemId) => _positions[itemId];
}

/// A destination independent of scroll offsets and mounted widgets.
typedef ShelfLocation = ({String shelfId, String itemId});

/// One logical cursor with a remembered choice per visited shelf.
///
/// Movement is synchronous. A renderer can read [active] after a burst of
/// inputs even when no frame was drawn between them. The owner calls [dispose].
final class ShelfCursor {
  ShelfCursor(Iterable<KataShelf> shelves) {
    _replace(shelves);
  }

  List<KataShelf> _shelves = const [];
  Map<String, int> _positions = const {};
  KataFocusOrder<String> _order = KataFocusOrder(const []);
  final _remembered = <String, String>{};
  ShelfLocation? _active;
  final _changes = StreamController<void>.broadcast(sync: true);

  List<KataShelf> get shelves => _shelves;
  ShelfLocation? get active => _active;

  /// Read-only observers receive one notification per move or catalog update.
  Stream<void> get changes => _changes.stream;

  /// Physical list index, including empty and disabled shelves.
  int? indexOf(String shelfId) => _positions[shelfId];

  KataShelf _shelf(String id) => _shelves[_positions[id]!];

  void _checkWritable() {
    if (_changes.isClosed || _notifying) {
      throw StateError('Shelf cursor is disposed or notifying observers');
    }
  }

  bool _notifying = false;

  void _notify() {
    _notifying = true;
    try {
      _changes.add(null);
    } finally {
      _notifying = false;
    }
  }

  /// Keep stable IDs, then prefer the next survivor in the previous order.
  /// Removing a shelf also forgets its horizontal position.
  void replaceShelves(Iterable<KataShelf> shelves) {
    _checkWritable();
    _replace(shelves);
    _notify();
  }

  void _replace(Iterable<KataShelf> shelves) {
    final next = List<KataShelf>.unmodifiable(shelves);
    final positions = <String, int>{};
    for (final (index, shelf) in next.indexed) {
      if (positions.containsKey(shelf.id)) {
        throw ArgumentError.value(shelf.id, 'shelves', 'Duplicate shelf ID');
      }
      positions[shelf.id] = index;
    }

    final order = KataFocusOrder([
      for (final shelf in next)
        if (shelf._available) shelf.id,
    ]);
    final destination = order.restore(_active?.shelfId, previous: _order);
    for (final id in _remembered.keys.toList()) {
      final index = positions[id];
      if (index == null || !next[index]._available) {
        _remembered.remove(id);
        continue;
      }
      final previous = _shelf(id);
      if (!identical(previous, next[index])) {
        _remembered[id] = next[index]._order.restore(
          _remembered[id],
          previous: previous._order,
        )!;
      }
    }

    _shelves = next;
    _positions = positions;
    _order = order;
    _active = destination == null ? null : _entry(destination);
  }

  ShelfLocation _entry(String id) {
    final item = _remembered[id] ??= _shelf(id)._order.stops.first;
    return (shelfId: id, itemId: item);
  }

  /// Positive steps move down, skipping shelves without eligible items.
  void moveShelf(int delta) {
    _checkWritable();
    final id = _order.move(_active?.shelfId, delta);
    if (id != null && id != _active?.shelfId) {
      _active = _entry(id);
      _notify();
    }
  }

  /// Positive steps move forward in reading order. Edges hold focus.
  void moveItem(int delta) {
    _checkWritable();
    final current = _active;
    if (current == null) {
      return;
    }
    final shelf = _shelf(current.shelfId);
    final item = shelf._order.move(current.itemId, delta)!;
    _commit((shelfId: shelf.id, itemId: item));
  }

  /// Highlight a specific eligible choice. Unknown or disabled IDs are ignored.
  Outcome highlight(ShelfLocation location) {
    _checkWritable();
    if (!_positions.containsKey(location.shelfId)) {
      return Outcome.unknown;
    }
    final shelf = _shelf(location.shelfId);
    final index = shelf.indexOf(location.itemId);
    if (index == null) {
      return Outcome.unknown;
    }
    if (!shelf.items[index].enabled) {
      return Outcome.disabled;
    }
    return _commit(location);
  }

  Outcome _commit(ShelfLocation location) {
    if (location == _active) {
      return Outcome.unchanged;
    }
    _remembered[location.shelfId] = location.itemId;
    _active = location;
    _notify();
    return Outcome.changed;
  }

  void dispose() {
    _checkWritable();
    unawaited(_changes.close());
  }
}
