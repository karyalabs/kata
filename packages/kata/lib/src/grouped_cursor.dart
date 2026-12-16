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

  ResultCode? _rejectionFor(String itemId) {
    final index = indexOf(itemId);
    if (index == null) {
      return ResultCode.unknown;
    }
    return items[index].enabled ? null : ResultCode.disabled;
  }
}

/// A destination independent of scroll offsets and mounted widgets.
typedef GroupedLocation = ({String groupId, String itemId});

/// One revision of a [GroupedCursor].
final class GroupedState {
  const GroupedState._({
    required this.groups,
    required this.active,
    required this.revision,
  });

  final List<ChoiceGroup> groups;
  final GroupedLocation? active;
  final int revision;
}

/// A request to move a [GroupedCursor]. [MoveActive] moves within the
/// active group and is shared with the other collection controllers.
sealed class GroupedIntent extends KataIntent {
  const GroupedIntent();
}

/// Move across groups. Positive steps advance in group order, skipping
/// groups without eligible items, and enter the remembered item.
///
/// With [countEmpty], empty and disabled groups count toward the distance,
/// and an unavailable destination continues in the direction of travel up
/// to the first or last eligible group.
final class MoveGroup extends GroupedIntent {
  const MoveGroup({required this.by, this.countEmpty = false});

  final int by;
  final bool countEmpty;

  @override
  String get type => 'grouped.move_group';

  @override
  JsonMap get _fields => {'by': by, if (countEmpty) 'countEmpty': true};
}

/// Highlight a specific enabled choice in a group.
final class HighlightChoice extends GroupedIntent {
  const HighlightChoice({required this.groupId, required this.itemId});

  final String groupId;
  final String itemId;

  @override
  String get type => 'grouped.highlight';

  @override
  JsonMap get _fields => {'groupId': groupId, 'itemId': itemId};
}

final _groupedIntentDecoders = <String, _IntentDecoder>{
  'grouped.move_group': (body) => body.done(
    MoveGroup(by: body.integer('by'), countEmpty: body.flag('countEmpty')),
  ),
  'grouped.highlight': (body) => body.done(
    HighlightChoice(groupId: body.id('groupId'), itemId: body.id('itemId')),
  ),
};

/// One logical cursor with a remembered choice per visited group.
///
/// Movement is synchronous. A renderer can read [active] after a burst of
/// inputs even when no frame was drawn between them. The owner calls [dispose].
final class GroupedCursor
    with _Transitions<GroupedState, GroupedIntent>
    implements Interaction<GroupedState, GroupedIntent> {
  GroupedCursor(Iterable<ChoiceGroup> groups) {
    _replace(groups);
  }

  List<ChoiceGroup> _groups = const [];
  Map<String, int> _positions = const {};
  KataFocusOrder<String> _order = KataFocusOrder(const []);
  final _remembered = <String, String>{};
  GroupedLocation? _active;
  GroupedState? _snapshot;

  @override
  GroupedState get state => _snapshot ??= GroupedState._(
    groups: _groups,
    active: _active,
    revision: _revision,
  );

  List<ChoiceGroup> get groups => _groups;
  GroupedLocation? get active => _active;

  int _revision = 0;

  /// Number of cursor moves and successful group replacements since creation.
  @override
  int get revision => _revision;

  /// List index, including empty and disabled groups.
  int? indexOf(String groupId) => _positions[groupId];

  ChoiceGroup _group(String id) => _groups[_positions[id]!];

  void _advance() {
    _revision++;
    _snapshot = null;
  }

  /// Replace the collection and its active location in one revision.
  ///
  /// Pass [active] to follow a choice into another group. It must identify
  /// an enabled choice in the new collection, or this throws [ArgumentError]
  /// without changing the cursor.
  ///
  /// By default, keep stable IDs, then prefer the next survivor in the
  /// previous order. Removing a group clears its remembered choice.
  /// The transition carries no intent: new groups are host data.
  ResultCode replaceGroups(
    Iterable<ChoiceGroup> groups, {
    GroupedLocation? active,
  }) {
    _checkWritable();
    final before = state;
    _replace(groups, active: active);
    _advance();
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

  void _replace(Iterable<ChoiceGroup> groups, {GroupedLocation? active}) {
    final next = List<ChoiceGroup>.unmodifiable(groups);
    final positions = <String, int>{};
    for (final (index, group) in next.indexed) {
      if (positions.containsKey(group.id)) {
        throw ArgumentError.value(group.id, 'groups', 'Duplicate group ID');
      }
      positions[group.id] = index;
    }

    // Validate against the incoming groups before changing any remembered IDs.
    if (active != null) {
      final index = positions[active.groupId];
      if (index == null || next[index]._rejectionFor(active.itemId) != null) {
        throw ArgumentError.value(
          active,
          'active',
          'Expected an enabled choice',
        );
      }
    }

    final order = KataFocusOrder([
      for (final group in next)
        if (group._available) group.id,
    ]);
    final destination =
        active?.groupId ?? order.restore(_active?.groupId, previous: _order);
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

    if (active != null) {
      _remembered[active.groupId] = active.itemId;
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

  @override
  ResultCode apply(GroupedIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    final before = state;
    final result = switch (intent) {
      MoveGroup(:final by, countEmpty: false) => _enterGroup(
        _order.move(_active?.groupId, by),
      ),
      MoveGroup(:final by, countEmpty: true) => _enterGroup(
        _order._moveByPosition(_active?.groupId, by, _positions),
      ),
      MoveActive(extend: true) => ResultCode.invalid,
      MoveActive(:final by, :final countDisabled) => _moveItem(
        by,
        countDisabled: countDisabled,
      ),
      HighlightChoice(:final groupId, :final itemId) => _highlight(
        groupId,
        itemId,
      ),
    };
    return _emit(before, intent, origin, result);
  }

  ResultCode _enterGroup(String? id) {
    if (id == null || id == _active?.groupId) {
      return ResultCode.unchanged;
    }
    _active = _entry(id);
    _advance();
    return ResultCode.changed;
  }

  // Items never cross into a new group. Edges hold focus.
  ResultCode _moveItem(int delta, {required bool countDisabled}) {
    final current = _active;
    if (current == null) {
      return ResultCode.unknown;
    }
    final group = _group(current.groupId);
    final item = countDisabled
        ? group._order._moveByPosition(current.itemId, delta, group._positions)!
        : group._order.move(current.itemId, delta)!;
    return _commit((groupId: group.id, itemId: item));
  }

  ResultCode _highlight(String groupId, String itemId) {
    if (!_positions.containsKey(groupId)) {
      return ResultCode.unknown;
    }
    final rejection = _group(groupId)._rejectionFor(itemId);
    if (rejection != null) {
      return rejection;
    }
    return _commit((groupId: groupId, itemId: itemId));
  }

  ResultCode _commit(GroupedLocation location) {
    if (location == _active) {
      return ResultCode.unchanged;
    }
    _remembered[location.groupId] = location.itemId;
    _active = location;
    _advance();
    return ResultCode.changed;
  }
}
