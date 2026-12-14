part of '../kata.dart';

/// A named group of choices.
///
/// Group IDs are unique across the collection. Choice IDs are local to a group.
/// Reuse unchanged groups across updates to retain their lookup tables.
final class ChoiceGroup {
  ChoiceGroup({
    required this.id,
    required this.label,
    required Iterable<Choice> items,
  }) : items = List.unmodifiable(_indexChoices(items).values) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Expected a nonempty group ID');
    }
  }

  final String id;
  final String label;
  final List<Choice> items;

  // Navigation tables are only needed for groups the user enters.
  late final bool _available = items.any((item) => item.enabled);
  late final _order = KataFocusOrder([
    for (final item in items)
      if (item.enabled) item.id,
  ]);
  late final _positions = {
    for (final (index, item) in items.indexed) item.id: index,
  };

  /// List index, including disabled choices.
  int? indexOf(String itemId) => _positions[itemId];
}

/// A destination independent of scroll offsets and mounted widgets.
typedef GroupedLocation = ({String groupId, String itemId});

/// One logical cursor with a remembered choice per visited group.
///
/// Movement is synchronous. A renderer can read [active] after a burst of
/// inputs even when no frame was drawn between them. The owner calls [dispose].
final class GroupedCursor {
  GroupedCursor(Iterable<ChoiceGroup> groups) {
    _replace(groups);
  }

  List<ChoiceGroup> _groups = const [];
  Map<String, int> _positions = const {};
  KataFocusOrder<String> _order = KataFocusOrder(const []);
  final _remembered = <String, String>{};
  GroupedLocation? _active;
  final _changes = StreamController<void>.broadcast(sync: true);

  List<ChoiceGroup> get groups => _groups;
  GroupedLocation? get active => _active;

  int _revision = 0;

  /// Number of cursor moves and successful group replacements since creation.
  int get revision => _revision;

  /// Read-only observers receive one notification per move or collection update.
  Stream<void> get changes => _changes.stream;

  /// List index, including empty and disabled groups.
  int? indexOf(String groupId) => _positions[groupId];

  ChoiceGroup _group(String id) => _groups[_positions[id]!];

  void _checkWritable() {
    if (_changes.isClosed || _notifying) {
      throw StateError('Group cursor is disposed or notifying observers');
    }
  }

  bool _notifying = false;

  void _notify() {
    _revision++;
    _notifying = true;
    try {
      _changes.add(null);
    } finally {
      _notifying = false;
    }
  }

  /// Keep stable IDs, then prefer the next survivor in the previous order.
  /// Removing a group clears its remembered choice.
  void replaceGroups(Iterable<ChoiceGroup> groups) {
    _checkWritable();
    _replace(groups);
    _notify();
  }

  void _replace(Iterable<ChoiceGroup> groups) {
    final next = List<ChoiceGroup>.unmodifiable(groups);
    final positions = <String, int>{};
    for (final (index, group) in next.indexed) {
      if (positions.containsKey(group.id)) {
        throw ArgumentError.value(group.id, 'groups', 'Duplicate group ID');
      }
      positions[group.id] = index;
    }

    final order = KataFocusOrder([
      for (final group in next)
        if (group._available) group.id,
    ]);
    final destination = order.restore(_active?.groupId, previous: _order);
    for (final id in _remembered.keys.toList()) {
      final index = positions[id];
      if (index == null || !next[index]._available) {
        _remembered.remove(id);
        continue;
      }
      final previous = _group(id);
      if (!identical(previous, next[index])) {
        _remembered[id] = next[index]._order.restore(
          _remembered[id],
          previous: previous._order,
        )!;
      }
    }

    _groups = next;
    _positions = positions;
    _order = order;
    _active = destination == null ? null : _entry(destination);
  }

  GroupedLocation _entry(String id) {
    final item = _remembered[id] ??= _group(id)._order.stops.first;
    return (groupId: id, itemId: item);
  }

  /// Positive steps advance in group order, skipping groups without eligible items.
  void moveGroup(int delta) {
    _checkWritable();
    _enterGroup(_order.move(_active?.groupId, delta));
  }

  /// Move by [delta] displayed groups, counting empty and disabled groups.
  ///
  /// An unavailable destination advances in the direction of travel, stopping
  /// at the first or last eligible group. Restore its remembered item.
  void moveByGroupSlots(int delta) {
    _checkWritable();
    _enterGroup(_order._moveByPosition(_active?.groupId, delta, _positions));
  }

  void _enterGroup(String? id) {
    if (id != null && id != _active?.groupId) {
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
    final group = _group(current.groupId);
    final item = group._order.move(current.itemId, delta)!;
    _commit((groupId: group.id, itemId: item));
  }

  /// Highlight a specific eligible choice. Unknown or disabled IDs are ignored.
  Outcome highlight(GroupedLocation location) {
    _checkWritable();
    if (!_positions.containsKey(location.groupId)) {
      return Outcome.unknown;
    }
    final group = _group(location.groupId);
    final index = group.indexOf(location.itemId);
    if (index == null) {
      return Outcome.unknown;
    }
    if (!group.items[index].enabled) {
      return Outcome.disabled;
    }
    return _commit(location);
  }

  Outcome _commit(GroupedLocation location) {
    if (location == _active) {
      return Outcome.unchanged;
    }
    _remembered[location.groupId] = location.itemId;
    _active = location;
    _notify();
    return Outcome.changed;
  }

  void dispose() {
    _checkWritable();
    unawaited(_changes.close());
  }
}
