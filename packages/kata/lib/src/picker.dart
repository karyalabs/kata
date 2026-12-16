part of '../kata.dart';

/// What happens when the user commits a visible choice.
enum PickerMode {
  /// Replace the selection and close.
  single,

  /// Toggle one choice and keep the filtered list open.
  multiple,

  /// Emit a command and close without selecting anything.
  command,
}

enum PickerAction {
  open,
  search,
  move,
  commit,
  remove,
  dismiss,
  replace,
  setSelection,
}

/// Committed search text. The editor owns intermediate IME text.
final class PickerQuery {
  PickerQuery(String text) : this._(text, text.trim().toLowerCase());

  PickerQuery._(this.text, this._needle) : _asciiNeedle = _isAscii(_needle);

  /// Preserve the original text so filtering never rewrites the editor.
  final String text;
  final String _needle;
  final bool _asciiNeedle;

  /// The default label match, also available inside a custom [PickerMatcher].
  bool matches(Choice item) => matchesText(item.label);

  /// Apply the default case-insensitive substring search to an alias.
  bool matchesText(String candidate) {
    if (_needle.isEmpty) {
      return true;
    }
    if (!_asciiNeedle) {
      return candidate.toLowerCase().contains(_needle);
    }
    return _containsIgnoreCase(candidate, _needle);
  }

  static bool _isAscii(String value) {
    for (var i = 0; i < value.length; i++) {
      if (value.codeUnitAt(i) >= 128) {
        return false;
      }
    }
    return true;
  }

  static bool _containsIgnoreCase(String candidate, String needle) {
    final candidateLength = candidate.length;
    final needleLength = needle.length;
    final limit = candidateLength - needleLength;
    if (limit < 0) {
      return _isAscii(candidate)
          ? false
          : candidate.toLowerCase().contains(needle);
    }

    final first = needle.codeUnitAt(0);
    for (var start = 0; start <= limit; start++) {
      final head = candidate.codeUnitAt(start);
      if (head >= 128) {
        return candidate.toLowerCase().contains(needle);
      }
      if (_lowerAscii(head) != first) {
        continue;
      }
      var matched = true;
      for (var offset = 1; offset < needleLength; offset++) {
        final unit = candidate.codeUnitAt(start + offset);
        if (unit >= 128) {
          return candidate.toLowerCase().contains(needle);
        }
        if (_lowerAscii(unit) != needle.codeUnitAt(offset)) {
          matched = false;
          break;
        }
      }
      if (matched) {
        return true;
      }
    }

    // Check the remaining tail so non-ASCII expansions (e.g. 'İ', '\u212A')
    // still fall back to full Unicode case folding.
    for (var i = limit + 1; i < candidateLength; i++) {
      if (candidate.codeUnitAt(i) >= 128) {
        return candidate.toLowerCase().contains(needle);
      }
    }
    return false;
  }

  static int _lowerAscii(int codeUnit) =>
      codeUnit >= 65 && codeUnit <= 90 ? codeUnit | 32 : codeUnit;
}

/// Decide whether a choice matches a nonblank committed query.
///
/// Keep this synchronous and side-effect free. Matching controls visibility
/// only. The controller still owns ordering, eligibility and selection.
typedef PickerMatcher = bool Function(PickerQuery query, Choice item);

/// An immutable snapshot. Choices and selection survive dismissal.
final class PickerState {
  PickerState._closed({
    required _IndexedChoices collection,
    required this.revision,
    required this.selected,
  }) : _collection = collection,
       isOpen = false,
       query = PickerQuery(''),
       visible = const [],
       activeIndex = null;

  const PickerState._open({
    required _IndexedChoices collection,
    required this.revision,
    required this.selected,
    required this.query,
    required this.visible,
    required this.activeIndex,
  }) : _collection = collection,
       isOpen = true;

  final int revision;
  final bool isOpen;
  final PickerQuery query;

  /// All choices at this revision, including those hidden by the query.
  List<Choice> get items => _collection.rows;
  final _IndexedChoices _collection;

  /// Matching choices in display order, including disabled rows.
  final List<Choice> visible;

  /// Zero-based display position, including disabled rows. Returns null
  /// when closed or when [id] is absent from this snapshot's results.
  int? visibleIndexOf(String id) {
    final position = _collection.positions[id];
    if (position == null || visible.isEmpty) {
      return null;
    }
    if (identical(visible, items)) {
      return position;
    }

    // Filtering preserves source order. Search by source position without
    // allocating another ID map for each query.
    var low = 0;
    var high = visible.length;
    while (low < high) {
      final middle = low + ((high - low) >> 1);
      final candidate = _collection.positions[visible[middle].id]!;
      if (candidate == position) {
        return middle;
      }
      if (candidate < position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return null;
  }

  /// The highlighted ID, or null if no visible choice is enabled.
  String? get active => activeChoice?.id;

  /// The active row in this snapshot, independent of committed selection.
  Choice? get activeChoice =>
      activeIndex == null ? null : visible[activeIndex!];

  /// Position within [visible], including disabled rows. Use [active] for
  /// persistent identity because a new query can change the position.
  final int? activeIndex;

  /// Committed IDs, including any hidden by the current query.
  final Set<String> selected;

  PickerState _close({Set<String>? selection}) {
    return PickerState._closed(
      collection: _collection,
      revision: revision + 1,
      selected: selection ?? selected,
    );
  }

  PickerState _updateOpen({int? cursor, Set<String>? selection}) {
    return PickerState._open(
      collection: _collection,
      revision: revision + 1,
      selected: selection ?? selected,
      query: query,
      visible: visible,
      activeIndex: cursor ?? activeIndex,
    );
  }
}

/// One attempted action. Rejected and unchanged actions reuse [before].
///
/// Keep this stream local. A snapshot may contain private search terms.
final class PickerTransition {
  const PickerTransition._({
    required this.before,
    required this.after,
    required this.action,
    required this.origin,
    required this.outcome,
    this.target,
    this.command,
  });

  final PickerState before;
  final PickerState after;
  final PickerAction action;
  final Origin origin;
  final ResultCode outcome;
  final String? target;

  /// Only populated for a successful command activation.
  final String? command;
}

/// A local picker over an ordered collection. Dispose with its owner.
final class PickerController {
  /// Start closed at revision zero, optionally with a saved value.
  /// Invalid initial IDs or a selection incompatible with [mode] throw
  /// [ArgumentError]. For untrusted values, use [setSelection] after creation.
  PickerController(
    Iterable<Choice> choices, {
    this.mode = PickerMode.single,
    this.matcher,
    Iterable<String> initialSelection = const [],
  }) {
    final indexed = _indexChoicePositions(choices);
    final selected = _immutableSet(initialSelection);
    final rejection = _validateSelection(selected, indexed);
    if (rejection != null) {
      throw ArgumentError('Invalid initialSelection: ${rejection.name}');
    }

    _state = PickerState._closed(
      revision: 0,
      collection: indexed,
      selected: selected,
    );
  }

  final PickerMode mode;

  /// Overrides [PickerQuery.matches] during search and collection refresh.
  /// A blank query always shows every row. If matching throws, the error
  /// propagates and no partial results or transitions are published.
  final PickerMatcher? matcher;

  List<Choice> get items => state.items;

  final _events = StreamController<PickerTransition>.broadcast(sync: true);
  bool _notifying = false;
  bool _matching = false;
  Object? _pendingRefresh;
  late PickerState _state;

  PickerState get state => _state;

  /// Committed choices in selection order, independent of the current query.
  List<Choice> get selectedItems => List.unmodifiable(
    state.selected.map((id) => items[state._collection.positions[id]!]),
  );

  /// Synchronous observers can read the new state but cannot change it.
  Stream<PickerTransition> get events => _events.stream;

  /// Apply a complete snapshot when it arrives, using the latest cursor and
  /// selection. The host owns fetching, cancellation and error handling.
  ///
  /// Returns [ResultCode.stale] without emitting a transition if a newer request,
  /// direct replacement, query change, open, dismissal or disposal intervenes.
  /// Loading errors propagate to the caller even for superseded requests.
  Future<ResultCode> refreshItems(Future<Iterable<Choice>> snapshot) async {
    if (_matching) {
      snapshot.ignore();
      throw StateError('Cannot start a refresh from a picker matcher');
    }
    final request = Object();
    _pendingRefresh = request;
    bool isCurrent() => !_events.isClosed && _pendingRefresh == request;

    try {
      final choices = await snapshot;
      if (!isCurrent()) {
        return ResultCode.stale;
      }
      final indexed = _indexChoicePositions(
        choices,
        previous: state._collection,
      );
      // Iterating a lazy collection can itself run host code.
      if (!isCurrent()) {
        return ResultCode.stale;
      }
      return _replaceItems(indexed);
    } finally {
      if (_pendingRefresh == request) {
        _pendingRefresh = null;
      }
    }
  }

  /// Replace the complete collection without closing or rewriting the query.
  ///
  /// Keep selected IDs that are still enabled, even outside the filter. When
  /// the cursor disappears, prefer its next surviving visible neighbor, then
  /// the previous one, then the first available result. Never invoke a command.
  ResultCode replaceItems(Iterable<Choice> choices) {
    _checkWrite(Origin.app);
    return _replaceItems(
      _indexChoicePositions(choices, previous: state._collection),
    );
  }

  ResultCode _replaceItems(_IndexedChoices indexed) {
    final rows = indexed.rows;
    if (_sameRows(items, rows)) {
      return _publish(PickerAction.replace, Origin.app);
    }

    final selected = _immutableSet(
      state.selected.where((id) {
        final index = indexed.positions[id];
        return index != null && rows[index].enabled;
      }),
    );
    final next = state.isOpen
        ? _refreshOpen(indexed, selected)
        : PickerState._closed(
            revision: state.revision + 1,
            collection: indexed,
            selected: selected,
          );
    return _publish(PickerAction.replace, Origin.app, next: next);
  }

  PickerState _refreshOpen(_IndexedChoices indexed, Set<String> selected) {
    final query = state.query;
    final previousActive = state.active;
    final filtered = _filterWithCursor(indexed.rows, query, previousActive);
    final int? activeIndex;
    if (filtered.activeIndex >= 0) {
      activeIndex = filtered.activeIndex;
    } else if (previousActive == null) {
      activeIndex = filtered.firstEnabled;
    } else {
      final restored = _enabledOrder(
        filtered.matches,
      ).restore(previousActive, previous: _enabledOrder(state.visible));
      activeIndex = restored == null
          ? null
          : filtered.matches.indexWhere((row) => row.id == restored);
    }
    return PickerState._open(
      collection: indexed,
      revision: state.revision + 1,
      selected: selected,
      query: query,
      visible: filtered.matches,
      activeIndex: activeIndex,
    );
  }

  KataFocusOrder<String> _enabledOrder(List<Choice> rows) {
    return KataFocusOrder([
      for (final row in rows)
        if (row.enabled) row.id,
    ]);
  }

  /// Reopen at the first selected choice in display order.
  ResultCode open({Origin origin = Origin.app}) {
    if (state.isOpen) {
      return _publish(PickerAction.open, origin);
    }

    final selected = switch (state.selected.length) {
      0 => -1,
      1 => state._collection.positions[state.selected.first]!,
      _ => items.indexWhere((item) => state.selected.contains(item.id)),
    };
    final next = PickerState._open(
      collection: state._collection,
      revision: state.revision + 1,
      selected: state.selected,
      query: PickerQuery(''),
      visible: items,
      activeIndex: selected < 0 ? _firstEnabled(items) : selected,
    );
    return _publish(PickerAction.open, origin, next: next);
  }

  /// Discard the query and cursor without changing the selection.
  ResultCode dismiss({Origin origin = Origin.app}) {
    final next = state.isOpen ? state._close() : null;
    return _publish(PickerAction.dismiss, origin, next: next);
  }

  /// Keep the cursor on the same ID while it still matches the query.
  ResultCode search(String text, {Origin origin = Origin.app}) {
    if (!state.isOpen || text == state.query.text) {
      return _publish(PickerAction.search, origin);
    }

    _checkWrite(origin);
    final query = PickerQuery(text);
    final previousQuery = state.query;
    if (matcher == null && query._needle == previousQuery._needle) {
      final next = PickerState._open(
        collection: state._collection,
        revision: state.revision + 1,
        selected: state.selected,
        query: query,
        visible: state.visible,
        activeIndex: state.activeIndex,
      );
      return _publish(PickerAction.search, origin, next: next);
    }

    // Substring containment is monotonic for the default matcher, so narrowing
    // queries can filter the previous visible slice instead of all items.
    final source =
        matcher == null &&
            previousQuery._needle.isNotEmpty &&
            query._needle.contains(previousQuery._needle)
        ? state.visible
        : items;

    final filtered = _filterWithCursor(source, query, state.active);
    final next = PickerState._open(
      collection: state._collection,
      revision: state.revision + 1,
      selected: state.selected,
      query: query,
      visible: filtered.matches,
      activeIndex: filtered.activeIndex >= 0
          ? filtered.activeIndex
          : filtered.firstEnabled,
    );
    return _publish(PickerAction.search, origin, next: next);
  }

  ({List<Choice> matches, int activeIndex, int? firstEnabled})
  _filterWithCursor(List<Choice> source, PickerQuery query, String? active) {
    if (query._needle.isEmpty) {
      return _scanCursor(source, active);
    }

    final match = matcher;
    final matches = <Choice>[];
    var activeIndex = -1;
    int? firstEnabled;

    if (match != null) {
      _matching = true;
    }
    try {
      for (final row in source) {
        final matched = match == null ? query.matches(row) : match(query, row);
        if (!matched) {
          continue;
        }
        final index = matches.length;
        matches.add(row);
        if (row.enabled) {
          firstEnabled ??= index;
          if (activeIndex < 0 && active != null && row.id == active) {
            activeIndex = index;
          }
        }
      }
    } finally {
      if (match != null) {
        _matching = false;
      }
    }

    return (
      matches: UnmodifiableListView(matches),
      activeIndex: activeIndex,
      firstEnabled: firstEnabled,
    );
  }

  ({List<Choice> matches, int activeIndex, int? firstEnabled}) _scanCursor(
    List<Choice> source,
    String? active,
  ) {
    var activeIndex = -1;
    int? firstEnabled;
    for (var i = 0; i < source.length; i++) {
      final row = source[i];
      if (!row.enabled) {
        continue;
      }
      firstEnabled ??= i;
      if (active == null) {
        break;
      }
      if (row.id == active) {
        activeIndex = i;
        break;
      }
    }
    return (
      matches: source,
      activeIndex: activeIndex,
      firstEnabled: firstEnabled,
    );
  }

  int? _firstEnabled(List<Choice> choices) {
    final index = choices.indexWhere((item) => item.enabled);
    return index < 0 ? null : index;
  }

  /// Move by enabled rows, stopping at either end of the filtered list.
  ResultCode move(int delta, {Origin origin = Origin.app}) {
    final current = state.activeIndex;
    if (current == null) {
      return _publish(PickerAction.move, origin);
    }

    // Walk only the rows crossed by this request. A disabled row advances
    // the scan but never consumes a step or becomes the edge destination.
    final rows = state.visible;
    final step = delta.sign;
    var remaining = delta;
    var destination = current;
    var index = current;
    while (remaining != 0) {
      index += step;
      if (index < 0 || index >= rows.length) {
        break;
      }
      if (rows[index].enabled) {
        destination = index;
        remaining -= step;
      }
    }

    return _moveTo(destination, origin);
  }

  /// Move by [delta] displayed results, counting disabled rows in the distance.
  ///
  /// If the landing row is disabled, continue in the same direction to an
  /// enabled result. Stop at the first or last enabled result without wrapping.
  /// Like [move], this leaves the query and committed choices untouched.
  ResultCode moveByRows(int delta, {Origin origin = Origin.app}) {
    final current = state.activeIndex;
    if (current == null) {
      return _publish(PickerAction.move, origin);
    }

    final rows = state.visible;
    final step = delta.sign;
    final landing = current + delta.clamp(-current, rows.length - 1 - current);
    var index = landing;
    while (index >= 0 && index < rows.length) {
      if (rows[index].enabled) {
        return _moveTo(index, origin);
      }
      index += step;
    }

    // The page ended in a disabled tail. Walk back toward the known
    // enabled cursor to find the outermost eligible result.
    index = landing;
    do {
      index -= step;
    } while (!rows[index].enabled);
    return _moveTo(index, origin);
  }

  ResultCode _moveTo(int destination, Origin origin) {
    final target = state.visible[destination].id;
    final next = destination == state.activeIndex
        ? null
        : state._updateOpen(cursor: destination);

    return _publish(PickerAction.move, origin, target: target, next: next);
  }

  /// Commit a visible row, defaulting to the current cursor.
  ResultCode commit({String? target, Origin origin = Origin.app}) {
    final id = target ?? state.active;
    const action = PickerAction.commit;
    if (!state.isOpen || id == null) {
      return _publish(action, origin, target: id);
    }

    final index = id == state.active
        ? state.activeIndex
        : state.visibleIndexOf(id);
    if (index == null) {
      return _publish(
        action,
        origin,
        target: id,
        rejection: ResultCode.unknown,
      );
    }
    if (!state.visible[index].enabled) {
      return _publish(
        action,
        origin,
        target: id,
        rejection: ResultCode.disabled,
      );
    }

    final next = switch (mode) {
      PickerMode.single => state._close(selection: UnmodifiableSetView({id})),
      PickerMode.multiple => state._updateOpen(
        cursor: index,
        selection: _OrderedDeltaSet.toggle(state.selected, id),
      ),
      PickerMode.command => state._close(),
    };
    return _publish(
      action,
      origin,
      target: id,
      next: next,
      command: mode == PickerMode.command ? id : null,
    );
  }

  static Set<String> _immutableSet(Iterable<String> ids) {
    // Calling ids.toSet() can preserve a comparator that equates distinct IDs.
    final copy = Set<String>.of(ids);
    return copy.isEmpty ? const <String>{} : UnmodifiableSetView(copy);
  }

  /// Apply a complete form value without committing a row or moving the cursor.
  ///
  /// The first occurrence of each ID defines tag order. Pass an empty iterable
  /// to clear a single or multiple picker. Command pickers reject all writes.
  /// Invalid values leave the entire selection intact.
  ResultCode setSelection(Iterable<String> ids) {
    const action = PickerAction.setSelection;
    if (mode == PickerMode.command) {
      return _publish(action, Origin.app, rejection: ResultCode.denied);
    }

    final selected = _immutableSet(ids);
    final rejection = _validateSelection(selected, state._collection);
    if (rejection != null) {
      return _publish(action, Origin.app, rejection: rejection);
    }
    if (_sameSelectionOrder(selected)) {
      return _publish(action, Origin.app);
    }

    final next = state.isOpen
        ? state._updateOpen(selection: selected)
        : state._close(selection: selected);
    return _publish(action, Origin.app, next: next);
  }

  ResultCode? _validateSelection(Set<String> ids, _IndexedChoices indexed) {
    if (ids.isNotEmpty && mode == PickerMode.command) {
      return ResultCode.denied;
    }
    if (ids.length > 1 && mode == PickerMode.single) {
      return ResultCode.denied;
    }
    for (final id in ids) {
      final position = indexed.positions[id];
      if (position == null) {
        return ResultCode.unknown;
      }
      if (!indexed.rows[position].enabled) {
        return ResultCode.disabled;
      }
    }
    return null;
  }

  bool _sameSelectionOrder(Set<String> ids) {
    if (ids.length != state.selected.length) {
      return false;
    }
    final current = state.selected.iterator;
    for (final id in ids) {
      if (!current.moveNext() || current.current != id) {
        return false;
      }
    }
    return true;
  }

  /// A tag can be removed even when its row is hidden or the picker is closed.
  ResultCode remove(String id, {Origin origin = Origin.app}) {
    const action = PickerAction.remove;
    if (mode != PickerMode.multiple) {
      return _publish(action, origin, target: id, rejection: ResultCode.denied);
    }
    if (!state._collection.positions.containsKey(id)) {
      return _publish(
        action,
        origin,
        target: id,
        rejection: ResultCode.unknown,
      );
    }
    if (!state.selected.contains(id)) {
      return _publish(action, origin, target: id);
    }

    final remaining = _OrderedDeltaSet.removeId(state.selected, id);
    final next = state.isOpen
        ? state._updateOpen(selection: remaining)
        : state._close(selection: remaining);

    return _publish(action, origin, target: id, next: next);
  }

  void _checkWrite(Origin origin) {
    if (_events.isClosed) {
      throw StateError('PickerController disposed');
    }
    if (_notifying) {
      throw StateError('Cannot write from a picker observer');
    }
    if (origin == Origin.agent) {
      throw ArgumentError('No agent port is available for pickers');
    }
    if (_matching) {
      throw StateError('Cannot write from a picker matcher');
    }
  }

  /// Publish exactly once per intent. Only a new snapshot advances the revision.
  ResultCode _publish(
    PickerAction action,
    Origin origin, {
    String? target,
    PickerState? next,
    String? command,
    ResultCode? rejection,
  }) {
    _checkWrite(origin);
    assert(next == null || rejection == null);
    final before = state;
    final outcome = next == null
        ? rejection ?? ResultCode.unchanged
        : ResultCode.changed;

    _state = next ?? before;
    // Closed selection edits create a fresh empty query but do not supersede
    // an in-flight collection request.
    if (action == PickerAction.replace ||
        before.isOpen != _state.isOpen ||
        before.query.text != _state.query.text) {
      _pendingRefresh = null;
    }
    final event = PickerTransition._(
      before: before,
      after: state,
      action: action,
      origin: origin,
      target: target,
      outcome: outcome,
      command: command,
    );

    _notifying = true;
    try {
      _events.add(event);
    } finally {
      _notifying = false;
    }
    return outcome;
  }

  void dispose() {
    if (_notifying || _matching) {
      throw StateError('Cannot dispose from a picker callback');
    }
    unawaited(_events.close());
  }
}
