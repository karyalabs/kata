import 'dart:async';
import 'dart:collection';

import 'package:kiso/kiso.dart';

export 'package:kiso/kiso.dart' show ResultCode;

part 'src/focus_graph.dart';
part 'src/focus_order.dart';
part 'src/grouped_cursor.dart';
part 'src/picker.dart';
part 'src/selection_set.dart';
part 'src/spatial_focus.dart';

/// A stable identity and its display label. Labels may repeat.
final class Choice {
  const Choice(this.id, this.label, {this.enabled = true});

  final String id;
  final String label;
  final bool enabled;
}

Map<String, Choice> _indexChoices(Iterable<Choice> items) {
  final byId = <String, Choice>{};
  for (final item in items) {
    if (item.id.trim().isEmpty || byId.containsKey(item.id)) {
      throw ArgumentError.value(item.id, 'id', 'Expected a unique nonempty ID');
    }
    byId[item.id] = item;
  }
  return byId;
}

typedef _IndexedChoices = ({List<Choice> rows, Map<String, int> positions});

_IndexedChoices _indexChoicePositions(
  Iterable<Choice> items, {
  _IndexedChoices? previous,
}) {
  var reusable = previous;
  final rows = <Choice>[];
  final positions = <String, int>{};
  for (final item in items) {
    final index = rows.length;
    if (reusable != null) {
      // Matching IDs have already been validated. On the first difference
      // seed the new index with the matching prefix, then validate as usual.
      if (index < reusable.rows.length && reusable.rows[index].id == item.id) {
        rows.add(item);
        continue;
      }
      _indexPrefix(rows, positions);
      reusable = null;
    }
    if (item.id.trim().isEmpty || positions.containsKey(item.id)) {
      throw ArgumentError.value(item.id, 'id', 'Expected a unique nonempty ID');
    }
    positions[item.id] = index;
    rows.add(item);
  }

  final snapshot = List<Choice>.unmodifiable(rows);
  if (reusable != null) {
    if (rows.length == reusable.rows.length) {
      return (rows: snapshot, positions: reusable.positions);
    }
    // A shorter prefix must drop the positions of removed choices.
    _indexPrefix(rows, positions);
  }
  return (rows: snapshot, positions: positions);
}

void _indexPrefix(List<Choice> rows, Map<String, int> positions) {
  for (var i = 0; i < rows.length; i++) {
    positions[rows[i].id] = i;
  }
}

bool _sameRows(List<Choice> before, List<Choice> after) {
  if (before.length != after.length) {
    return false;
  }
  for (final (index, row) in before.indexed) {
    final other = after[index];
    if (row.id != other.id ||
        row.label != other.label ||
        row.enabled != other.enabled) {
      return false;
    }
  }
  return true;
}

/// The origin is diagnostic metadata, never an authorization credential.
enum Origin { app, pointer, keyboard, accessibility, agent }

/// Absolute writes are safe to retry. Toggle is reserved for local callers.
enum SelectionAction {
  select,
  deselect,
  toggle,
  extend,
  highlight,
  clear,
  replace,
  setSelection,

  /// Select every currently enabled choice in one local transition.
  /// Preserve the cursor and clear the range anchor. Takes no target.
  selectAll,
}

/// A read-only view of one revision of an ordered collection.
final class SelectionState {
  SelectionState._(
    this._collection,
    this.revision,
    this.active,
    this.anchor,
    this.selected,
  );

  SelectionState._highlight(SelectionState previous, String id)
    : _collection = previous._collection,
      revision = previous.revision + 1,
      active = id,
      anchor = previous.anchor,
      selected = previous.selected;

  final _IndexedChoices _collection;

  /// Choices in display order, including disabled rows.
  List<Choice> get items => _collection.rows;

  /// The zero-based position of [id] in this snapshot's [items].
  ///
  /// Includes disabled rows. A null or unknown ID has no position.
  /// Replacing the controller's items leaves earlier positions intact.
  int? indexOf(String? id) => _collection.positions[id];

  final int revision;
  final String? active;
  final String? anchor;

  /// A read-only set of selected IDs in the display order of [items].
  ///
  /// Iteration follows row order even if IDs were selected or restored
  /// in a different order.
  /// After [SelectionController.replaceItems], the new set follows the
  /// updated row order. Earlier snapshots retain their original order.
  final Set<String> selected;
}

/// An attempted interaction. Rejections and no-ops reuse the old state.
final class Transition {
  const Transition._(
    this.before,
    this.after,
    this.action,
    this.target,
    this.origin,
    this.outcome,
  );

  final SelectionState before;
  final SelectionState after;
  final SelectionAction action;
  final String? target;
  final Origin origin;
  final ResultCode outcome;
}

/// Multiple selection with independent keyboard highlight and range anchor.
///
/// The owner disposes the controller. Observers are synchronous and read-only.
final class SelectionController {
  /// Start at the first enabled row, independent of saved membership.
  /// Unknown or disabled initial IDs throw [ArgumentError].
  SelectionController(
    Iterable<Choice> items, {
    Iterable<String> initialSelection = const [],
  }) {
    final indexed = _indexChoicePositions(items);
    _order = KataFocusOrder([
      for (final item in indexed.rows)
        if (item.enabled) item.id,
    ]);
    final selected = initialSelection.toSet();
    if (_invalidSelection(selected, indexed) != null) {
      throw ArgumentError('Initial selection must contain only enabled IDs');
    }
    _state = SelectionState._(
      indexed,
      0,
      _order.stops.firstOrNull,
      null,
      selected.isEmpty
          ? const <String>{}
          : _BitSetSelectionSet.fromIds(_order, selected),
    );
  }

  int _generation = 0;
  late KataFocusOrder<String> _order;
  late SelectionState _state;
  final _events = StreamController<Transition>.broadcast(sync: true);
  bool _dispatching = false;

  SelectionState get state => _state;
  Stream<Transition> get events => _events.stream;

  Choice? _choiceById(String? id) {
    final index = state.indexOf(id);
    return index == null ? null : _state.items[index];
  }

  /// Restore membership in one transition without moving the active row.
  ///
  /// Duplicate IDs collapse. Unknown or disabled IDs reject the entire write.
  /// A changed value resets the range anchor. Replaying the same membership
  /// in any order preserves an in-progress range.
  ResultCode setSelection(Iterable<String> ids) {
    return _apply(
      SelectionAction.setSelection,
      null,
      Origin.app,
      selection: ids.toSet(),
    );
  }

  ResultCode? _invalidSelection(Set<String> ids, _IndexedChoices collection) {
    for (final id in ids) {
      final index = collection.positions[id];
      if (index == null) {
        return ResultCode.unknown;
      }
      if (!collection.rows[index].enabled) {
        return ResultCode.disabled;
      }
    }
    return null;
  }

  /// Replace the ordered choices in one transition. A real change closes
  /// existing ports. Equivalent input preserves the revision and permissions.
  ///
  /// Keep enabled selections and anchor. If the active ID disappears, prefer
  /// the next surviving enabled neighbor in the old order, then the previous
  /// one, then the first enabled choice in the new list.
  ResultCode replaceItems(Iterable<Choice> items) {
    final indexed = _indexChoicePositions(items, previous: state._collection);
    return _apply(
      SelectionAction.replace,
      null,
      Origin.app,
      replacement: indexed,
    );
  }

  ResultCode _replace(_IndexedChoices indexed) {
    final rows = indexed.rows;
    if (_sameRows(state.items, rows)) {
      return ResultCode.unchanged;
    }

    // The index is shared only when every ID stayed in the same slot.
    // Membership and range storage also depend on the enabled order.
    if (identical(indexed.positions, state._collection.positions) &&
        _sameEligibility(rows)) {
      _state = SelectionState._(
        indexed,
        state.revision + 1,
        state.active,
        state.anchor,
        state.selected,
      );
    } else {
      _rebuildOrder(indexed);
    }
    // New labels are new data even when the row identities are unchanged.
    _generation++;
    return ResultCode.changed;
  }

  bool _sameEligibility(List<Choice> rows) {
    final previous = state.items;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].enabled != previous[i].enabled) {
        return false;
      }
    }
    return true;
  }

  void _rebuildOrder(_IndexedChoices indexed) {
    final rows = indexed.rows;
    final enabled = <String>{
      for (final item in rows)
        if (item.enabled) item.id,
    };
    final order = KataFocusOrder(enabled);
    final active = order.restore(state.active, previous: _order);
    final anchor = enabled.contains(state.anchor) ? state.anchor : null;
    final selected = state.selected.isEmpty
        ? const <String>{}
        : _BitSetSelectionSet.fromIds(
            order,
            state.selected.where(enabled.contains),
          );

    _state = SelectionState._(
      indexed,
      state.revision + 1,
      active,
      anchor,
      selected.isEmpty ? const <String>{} : selected,
    );
    _order = order;
  }

  /// Move by enabled positions, stopping at either end.
  ResultCode move(
    int delta, {
    bool extend = false,
    Origin origin = Origin.app,
  }) {
    final id = _order.move(state.active, delta);
    return dispatch(
      extend ? SelectionAction.extend : SelectionAction.highlight,
      target: id,
      origin: origin,
    );
  }

  /// Move by [delta] displayed rows, counting disabled rows in the distance.
  ///
  /// If the destination is disabled, continue in the same direction to an
  /// enabled row. Stop at the first or last enabled row without wrapping.
  /// As with [move], [extend] selects only enabled rows from the anchor.
  ResultCode moveByRows(
    int delta, {
    bool extend = false,
    Origin origin = Origin.app,
  }) {
    return dispatch(
      extend ? SelectionAction.extend : SelectionAction.highlight,
      target: _order._moveByPosition(
        state.active,
        delta,
        state._collection.positions,
      ),
      origin: origin,
    );
  }

  /// Apply one local intent. Use [replaceItems] for host collection changes.
  ResultCode dispatch(
    SelectionAction action, {
    String? target,
    Origin origin = Origin.app,
  }) {
    if (origin == Origin.agent) {
      throw ArgumentError('Use a scoped SelectionPort for agent requests.');
    }
    return _apply(action, target, origin);
  }

  ResultCode _apply(
    SelectionAction action,
    String? target,
    Origin origin, {
    ResultCode? rejection,
    _IndexedChoices? replacement,
    Set<String>? selection,
    Map<String, bool>? membership,
  }) {
    if (_events.isClosed) throw StateError('SelectionController disposed');
    if (_dispatching) {
      throw StateError('Cannot write from a selection observer');
    }
    final before = state;
    ResultCode finish(ResultCode result) {
      _dispatching = true;
      try {
        _events.add(
          Transition._(before, state, action, target, origin, result),
        );
      } finally {
        _dispatching = false;
      }
      return result;
    }

    if (rejection != null) return finish(rejection);
    if (action == SelectionAction.replace) {
      return finish(
        replacement == null ? ResultCode.denied : _replace(replacement),
      );
    }
    var active = before.active;
    var anchor = before.anchor;
    final Set<String> next;
    if (membership != null) {
      return finish(_updateMembership(membership));
    }
    if (action == SelectionAction.setSelection) {
      if (selection == null) {
        return finish(ResultCode.denied);
      }
      final invalid = _invalidSelection(selection, before._collection);
      if (invalid != null) {
        return finish(invalid);
      }
      if (selection.length == before.selected.length &&
          selection.every(before.selected.contains)) {
        return finish(ResultCode.unchanged);
      }
      _state = SelectionState._(
        before._collection,
        before.revision + 1,
        active,
        null,
        selection.isEmpty
            ? const <String>{}
            : _BitSetSelectionSet.fromIds(_order, selection),
      );
      return finish(ResultCode.changed);
    } else if (action == SelectionAction.clear ||
        action == SelectionAction.selectAll) {
      if (target != null) {
        throw ArgumentError('${action.name} takes no target');
      }
      if (action == SelectionAction.clear) {
        if (before.selected.isEmpty && anchor == null) {
          return finish(ResultCode.unchanged);
        }
        next = const <String>{};
        anchor = null;
      } else {
        // Only enabled IDs can be selected. Equal counts prove full membership,
        // but Select All still needs to clear an existing range anchor.
        if (anchor == null && before.selected.length == _order.stops.length) {
          return finish(ResultCode.unchanged);
        }
        next = _order.stops.isEmpty
            ? const <String>{}
            : _RangeSelectionSet(_order, 0, _order.stops.length - 1);
        anchor = null;
      }
    } else {
      final item = _choiceById(target);
      if (item == null) return finish(ResultCode.unknown);
      if (!item.enabled) return finish(ResultCode.disabled);
      final id = item.id;
      switch (action) {
        case SelectionAction.highlight:
          if (active == id) {
            return finish(ResultCode.unchanged);
          }
          _state = SelectionState._highlight(before, id);
          return finish(ResultCode.changed);
        case SelectionAction.extend:
          anchor ??= active ?? id;
          final (start, end) = _order._rangeBounds(anchor, id);
          next = _RangeSelectionSet(_order, start, end);
          active = id;
        case SelectionAction.toggle:
          final index = _order._indices[id]!;
          final base = _asBitSet(before.selected);
          _state = SelectionState._(
            before._collection,
            before.revision + 1,
            id,
            id,
            base.withBit(index, add: !base.containsIndex(index)),
          );
          return finish(ResultCode.changed);
        case SelectionAction.select:
          if (before.selected.contains(id)) {
            return finish(ResultCode.unchanged);
          }
          final index = _order._indices[id]!;
          _state = SelectionState._(
            before._collection,
            before.revision + 1,
            active,
            anchor,
            _asBitSet(before.selected).withBit(index, add: true),
          );
          return finish(ResultCode.changed);
        case SelectionAction.deselect:
          if (!before.selected.contains(id)) {
            return finish(ResultCode.unchanged);
          }
          final index = _order._indices[id]!;
          _state = SelectionState._(
            before._collection,
            before.revision + 1,
            active,
            anchor,
            _asBitSet(before.selected).withBit(index, add: false),
          );
          return finish(ResultCode.changed);
        case SelectionAction.clear:
        case SelectionAction.selectAll:
        case SelectionAction.setSelection:
        case SelectionAction.replace:
          throw StateError('Collection actions were handled above');
      }
    }
    if (active == before.active &&
        anchor == before.anchor &&
        _sameSelection(next, before.selected)) {
      return finish(ResultCode.unchanged);
    }
    _state = SelectionState._(
      before._collection,
      before.revision + 1,
      active,
      anchor,
      next,
    );
    return finish(ResultCode.changed);
  }

  // The port already checked the entire grant and revision. Resolve every
  // enabled position before writing, even when some values already match.
  ResultCode _updateMembership(Map<String, bool> membership) {
    final before = state;
    final edits = <int, bool>{};
    for (final entry in membership.entries) {
      final index = _order._indices[entry.key];
      if (index == null) {
        return ResultCode.disabled;
      }
      if (before.selected.contains(entry.key) != entry.value) {
        edits[index] = entry.value;
      }
    }
    if (edits.isEmpty) {
      return ResultCode.unchanged;
    }

    _state = SelectionState._(
      before._collection,
      before.revision + 1,
      before.active,
      before.anchor,
      _asBitSet(before.selected).withChanges(edits),
    );
    return ResultCode.changed;
  }

  _BitSetSelectionSet _asBitSet(Set<String> current) {
    if (current is _BitSetSelectionSet) {
      return current;
    }
    if (current is _RangeSelectionSet) {
      return current.toBitSet();
    }
    return _BitSetSelectionSet.empty(_order);
  }

  void dispose() {
    if (_dispatching) throw StateError('Cannot dispose from an observer');
    unawaited(_events.close());
  }
}

/// A visible choice and its next absolute write, if authorized.
typedef PortItem = ({
  String id,
  String label,
  bool selected,
  SelectionAction? action,
});

/// Host-owned capability. Only explicitly exposed items can be read or written.
/// Keep this object in trusted code and pass only snapshots to the model.
final class SelectionPort {
  SelectionPort(
    this._controller, {
    required Iterable<String> visible,
    Iterable<String> writable = const [],
  }) : _generation = _controller._generation,
       _writable = Set.unmodifiable(writable) {
    final granted = Set<String>.of(visible);
    final positions = _controller.state._collection.positions;
    if (!granted.containsAll(_writable) ||
        !granted.every(positions.containsKey)) {
      throw ArgumentError('Expected writable ⊆ visible ⊆ known IDs');
    }

    // A change to the collection closes this port, so the display order
    // is valid for its entire lifetime. Keep only indices within the grant.
    _visibleIndices = _resolveVisibleIndices(
      _controller.state.items,
      positions,
      granted,
    );
  }

  final SelectionController _controller;
  final int _generation;
  late final List<int> _visibleIndices;
  final Set<String> _writable;
  bool _revoked = false;

  static List<int> _resolveVisibleIndices(
    List<Choice> items,
    Map<String, int> positions,
    Set<String> granted,
  ) {
    if (granted.isEmpty) {
      return const [];
    }
    // Sort sparse grants in O(|visible| log |visible|); scan once dense.
    if (granted.length * 8 < items.length) {
      final indices = [for (final id in granted) positions[id]!];
      if (indices.length > 1) {
        indices.sort();
      }
      return List<int>.unmodifiable(indices);
    }
    return List<int>.unmodifiable([
      for (var i = 0; i < items.length; i++)
        if (granted.contains(items[i].id)) i,
    ]);
  }

  /// A revoked port, replaced collection or disposed owner closes access.
  bool get isClosed =>
      _revoked ||
      _controller._events.isClosed ||
      _generation != _controller._generation;

  void revoke() => _revoked = true;

  /// Read the same projection used by [snapshot] without parsing JSON.
  ({int revision, List<PortItem> items}) read() {
    if (isClosed) {
      throw StateError('Port closed');
    }
    final state = _controller.state;
    return (
      revision: state.revision,
      items: _readItems(state, 0, _visibleIndices.length),
    );
  }

  /// Read up to [limit] granted rows in display order, starting at [offset].
  ///
  /// The offset and total count only visible rows, including disabled ones.
  /// An offset at or beyond the end yields an empty page. Supply [revision]
  /// from the first page to return null after any intervening state change.
  /// Like [read], a closed port throws [StateError].
  ({int revision, int total, List<PortItem> items})? readPage({
    required int limit,
    int offset = 0,
    int? revision,
  }) {
    if (isClosed) {
      throw StateError('Port closed');
    }
    RangeError.checkNotNegative(offset, 'offset');
    if (limit <= 0) {
      throw RangeError.value(limit, 'limit', 'Expected a positive page size');
    }
    final state = _controller.state;
    if (revision != null && state.revision != revision) {
      return null;
    }

    final total = _visibleIndices.length;
    // Clamp before adding to avoid overflow for a very large page size.
    final start = offset.clamp(0, total);
    final end = start + limit.clamp(0, total - start);
    return (
      revision: state.revision,
      total: total,
      items: _readItems(state, start, end),
    );
  }

  List<PortItem> _readItems(SelectionState state, int start, int end) {
    final items = <PortItem>[];
    for (var i = start; i < end; i++) {
      final item = state.items[_visibleIndices[i]];
      final selected = state.selected.contains(item.id);
      SelectionAction? action;
      if (item.enabled && _writable.contains(item.id)) {
        action = selected ? SelectionAction.deselect : SelectionAction.select;
      }
      items.add((
        id: item.id,
        label: item.label,
        selected: selected,
        action: action,
      ));
    }
    return List<PortItem>.unmodifiable(items);
  }

  /// The original local snapshot format for callers that own a live port.
  Map<String, Object> snapshot() {
    final view = read();
    return {
      'revision': view.revision,
      'items': [
        for (final item in view.items)
          {
            'id': item.id,
            'label': item.label,
            'selected': item.selected,
            'actions': <String>[
              if (item.action case final action?) action.name,
            ],
          },
      ],
    };
  }

  /// Apply absolute membership values together at [revision].
  ///
  /// Every ID must be writable and enabled. A rejection leaves the entire
  /// selection intact. Omitted rows, highlight and range anchor are preserved.
  /// An empty map at the current revision is unchanged. A live port emits
  /// one [SelectionAction.setSelection] transition without a target ID.
  ResultCode setSelectedBatch(
    Map<String, bool> values, {
    required int revision,
  }) {
    if (isClosed) {
      return ResultCode.revoked;
    }
    // Finish reading caller-owned data before checking live permissions.
    final membership = Map<String, bool>.of(values);
    if (isClosed) {
      return ResultCode.revoked;
    }
    final rejection = !_writable.containsAll(membership.keys)
        ? ResultCode.denied
        : revision != _controller.state.revision
        ? ResultCode.stale
        : null;
    return _controller._apply(
      SelectionAction.setSelection,
      null,
      Origin.agent,
      membership: membership,
      rejection: rejection,
    );
  }

  /// Set membership without moving the user's highlight or range anchor.
  ResultCode setSelected(
    String id, {
    required bool selected,
    required int revision,
  }) {
    if (isClosed) return ResultCode.revoked;
    final rejection = !_writable.contains(id)
        ? ResultCode.denied
        : revision != _controller.state.revision
        ? ResultCode.stale
        : null;
    return _controller._apply(
      selected ? SelectionAction.select : SelectionAction.deselect,
      id,
      Origin.agent,
      rejection: rejection,
    );
  }
}
