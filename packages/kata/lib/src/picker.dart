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
    required this._collection,
    required this.revision,
    required this.selected,
  }) : isOpen = false,
       query = PickerQuery(''),
       visible = const [],
       activeIndex = null;

  const PickerState._open({
    required this._collection,
    required this.revision,
    required this.selected,
    required this.query,
    required this.visible,
    required this.activeIndex,
  }) : isOpen = true;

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

/// One attempted picker change. Rejected and unchanged attempts reuse
/// [Transition.before]. A commit records the ID it committed, even when the
/// intent named none.
///
/// Keep this stream local. A snapshot may contain private search terms.
typedef PickerTransition = Transition<PickerState, PickerIntent>;

/// Reads a command or committed choice from a picker transition.
extension PickerCommit on PickerTransition {
  /// The ID a successful [Commit] activated. In [PickerMode.command] this is
  /// the command to run.
  String? get committed => switch (intent) {
    Commit(:final id) when result == ResultCode.changed => id,
    _ => null,
  };
}

/// A request to change a [PickerController].
///
/// [MoveActive] and [SetSelection] are shared with [SelectionController].
sealed class PickerIntent extends KataIntent {
  const PickerIntent();
}

/// Open at the first selected choice, or the first enabled one.
final class OpenPicker extends PickerIntent {
  const OpenPicker();

  @override
  String get type => 'picker.open';
}

/// Discard the query and cursor without changing the selection.
final class DismissPicker extends PickerIntent {
  const DismissPicker();

  @override
  String get type => 'picker.dismiss';
}

/// Filter the open list. The cursor stays on the same ID while it matches.
final class Search extends PickerIntent {
  const Search(this.text);

  final String text;

  @override
  String get type => 'picker.search';

  @override
  JsonMap get _fields => {'text': text};
}

/// Commit a visible row, or the cursor when [id] is null. What a commit
/// does depends on [PickerMode].
final class Commit extends PickerIntent {
  const Commit([this.id]);

  final String? id;

  @override
  String get type => 'picker.commit';

  @override
  JsonMap get _fields => {if (id != null) 'id': id};
}

/// Remove a tag from a multiple picker, even when its row is hidden or the
/// picker is closed.
final class RemoveTag extends PickerIntent {
  const RemoveTag(this.id);

  final String id;

  @override
  String get type => 'picker.remove';

  @override
  JsonMap get _fields => {'id': id};
}

const _pickerIntentTypes = <Type, String>{
  OpenPicker: 'picker.open',
  DismissPicker: 'picker.dismiss',
  Search: 'picker.search',
  MoveActive: 'selection.move',
  Commit: 'picker.commit',
  RemoveTag: 'picker.remove',
  SetSelection: 'selection.set',
};

final _pickerIntentDecoders = <String, _IntentDecoder>{
  'picker.open': (body) => body.done(const OpenPicker()),
  'picker.dismiss': (body) => body.done(const DismissPicker()),
  'picker.search': (body) => body.done(Search(body.text('text'))),
  'picker.commit': (body) => body.done(Commit(body.optionalId())),
  'picker.remove': (body) => body.done(RemoveTag(body.id())),
};

/// A local picker over an ordered collection. Dispose with its owner.
final class PickerController
    with _Transitions<PickerState, PickerIntent>
    implements Interaction<PickerState, PickerIntent> {
  /// Start closed at revision zero, optionally with a saved value.
  /// Invalid initial IDs or a selection incompatible with [mode] throw
  /// [ArgumentError]. For untrusted values, apply a [SetSelection] after creation.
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

  bool _matching = false;
  Object? _pendingRefresh;
  late PickerState _state;

  @override
  PickerState get state => _state;

  @override
  int get revision => _state.revision;

  /// Committed choices in selection order, independent of the current query.
  List<Choice> get selectedItems => List.unmodifiable(
    state.selected.map((id) => items[state._collection.positions[id]!]),
  );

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
    bool isCurrent() => !isDisposed && _pendingRefresh == request;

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
      return _publish(null, Origin.app);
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
    return _publish(null, Origin.app, next: next);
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
      final restored = _enabledOrder(filtered.matches)
          .restore(previousActive, previous: _enabledOrder(state.visible));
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

  /// Lets an agent see the [visible] choices and apply [intents], changing
  /// only [writable] ones, which must also be visible. See [Grant].
  ///
  /// [OpenPicker], [DismissPicker], [Search] and [MoveActive] change no
  /// choice. A [Commit] without an ID targets the active choice.
  ///
  /// [MoveActive] is left out by default. It steps over hidden choices too,
  /// so with [Search] it tells an agent how many of them match a query.
  Grant grant({
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    Set<Type> intents = const {OpenPicker, Search, Commit, DismissPicker},
  }) {
    return _ControllerGrant<PickerState, PickerIntent>(
      this,
      kind: 'picker',
      itemsKey: 'results',
      items: (state) => state.items,
      family: _pickerIntentTypes,
      intents: intents,
      visible: visible,
      writable: writable,
      targets: (state, intent) => switch (intent) {
        OpenPicker() || DismissPicker() || Search() || MoveActive() => const [],
        // A single picker replaces the selection it had.
        Commit(:final id) => {
          ?(id ?? state.active),
          if (mode == PickerMode.single) ...state.selected,
        },
        RemoveTag(:final id) => [id],
        SetSelection(:final ids) => {...ids, ...state.selected},
      },
      // Otherwise Search and Commit together would reveal a hidden label.
      ifHidden: (state, intent) => switch (intent) {
        Commit(id: null) => (state.active, ResultCode.unchanged),
        _ => null,
      },
      view: (state, visible) => {
        'mode': mode.name,
        'open': state.isOpen,
        'query': state.query.text,
        'active': _visibleId(state.active, visible),
        'results': [
          for (final item in state.visible)
            if (visible.contains(item.id)) _choiceJson(item, state.selected),
        ],
        'selected': [
          for (final id in state.selected)
            if (visible.contains(id)) id,
        ],
      },
    );
  }

  /// Apply one local intent. Use [replaceItems] or [refreshItems] for host
  /// collection changes. Use a [grant] for agents.
  @override
  ResultCode apply(PickerIntent intent, {Origin origin = Origin.app}) {
    return switch (intent) {
      OpenPicker() => _open(intent, origin),
      DismissPicker() => _dismiss(intent, origin),
      Search(:final text) => _search(intent, text, origin),
      MoveActive(extend: true) => _publish(
        intent,
        origin,
        rejection: ResultCode.invalid,
      ),
      MoveActive(:final by, countDisabled: false) => _move(intent, by, origin),
      MoveActive(:final by, countDisabled: true) => _moveByRows(
        intent,
        by,
        origin,
      ),
      Commit(:final id) => _commit(id, origin),
      RemoveTag(:final id) => _remove(intent, id, origin),
      SetSelection(:final ids) => _setSelection(intent, ids, origin),
    };
  }

  ResultCode _open(PickerIntent intent, Origin origin) {
    if (state.isOpen) {
      return _publish(intent, origin);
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
    return _publish(intent, origin, next: next);
  }

  ResultCode _dismiss(PickerIntent intent, Origin origin) {
    final next = state.isOpen ? state._close() : null;
    return _publish(intent, origin, next: next);
  }

  // Keep the cursor on the same ID while it still matches the query.
  ResultCode _search(PickerIntent intent, String text, Origin origin) {
    if (!state.isOpen || text == state.query.text) {
      return _publish(intent, origin);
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
      return _publish(intent, origin, next: next);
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
    final cursor = filtered.activeIndex >= 0
        ? filtered.activeIndex
        : filtered.firstEnabled;
    final next = PickerState._open(
      collection: state._collection,
      revision: state.revision + 1,
      selected: state.selected,
      query: query,
      visible: filtered.matches,
      activeIndex: _reachable(filtered.matches, cursor),
    );
    return _publish(intent, origin, next: next);
  }

  // An agent's search passes over matches it cannot see. A cursor that
  // stopped on one would tell it that something hidden matches.
  int? _reachable(List<Choice> matches, int? cursor) {
    final seen = _applyingFor?._visible;
    if (seen == null || cursor == null || seen.contains(matches[cursor].id)) {
      return cursor;
    }
    final index = matches.indexWhere(
      (item) => item.enabled && seen.contains(item.id),
    );
    // With nothing to show the agent, its view has no cursor either way, and
    // the person keeps theirs.
    return index < 0 ? cursor : index;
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

  // Move by enabled rows, stopping at either end of the filtered list.
  ResultCode _move(PickerIntent intent, int delta, Origin origin) {
    final current = state.activeIndex;
    if (current == null) {
      return _publish(intent, origin);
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

    return _moveTo(intent, destination, origin);
  }

  // Move by [delta] displayed results, counting disabled rows in the
  // distance. A disabled landing row continues in the same direction to an
  // enabled result. Stop at the first or last enabled result.
  ResultCode _moveByRows(PickerIntent intent, int delta, Origin origin) {
    final current = state.activeIndex;
    if (current == null) {
      return _publish(intent, origin);
    }

    final rows = state.visible;
    final step = delta.sign;
    final landing = current + delta.clamp(-current, rows.length - 1 - current);
    var index = landing;
    while (index >= 0 && index < rows.length) {
      if (rows[index].enabled) {
        return _moveTo(intent, index, origin);
      }
      index += step;
    }

    // The page ended in a disabled tail. Walk back toward the known
    // enabled cursor to find the outermost eligible result.
    index = landing;
    do {
      index -= step;
    } while (!rows[index].enabled);
    return _moveTo(intent, index, origin);
  }

  ResultCode _moveTo(PickerIntent intent, int destination, Origin origin) {
    final next = destination == state.activeIndex
        ? null
        : state._updateOpen(cursor: destination);
    return _publish(intent, origin, next: next);
  }

  // The transition records the ID that was committed, even for the cursor.
  ResultCode _commit(String? target, Origin origin) {
    final id = target ?? state.active;
    final intent = Commit(id);
    if (!state.isOpen || id == null) {
      return _publish(intent, origin);
    }

    final index = id == state.active
        ? state.activeIndex
        : state.visibleIndexOf(id);
    if (index == null) {
      return _publish(intent, origin, rejection: ResultCode.unknown);
    }
    if (!state.visible[index].enabled) {
      return _publish(intent, origin, rejection: ResultCode.disabled);
    }

    final next = switch (mode) {
      PickerMode.single => state._close(selection: UnmodifiableSetView({id})),
      PickerMode.multiple => state._updateOpen(
        cursor: index,
        selection: _OrderedDeltaSet.toggle(state.selected, id),
      ),
      PickerMode.command => state._close(),
    };
    return _publish(intent, origin, next: next);
  }

  static Set<String> _immutableSet(Iterable<String> ids) {
    // Calling ids.toSet() can preserve a comparator that equates distinct IDs.
    final copy = Set<String>.of(ids);
    return copy.isEmpty ? const <String>{} : UnmodifiableSetView(copy);
  }

  // A complete form value, without committing a row or moving the cursor.
  // The first occurrence of each ID defines tag order. An empty set clears
  // a single or multiple picker. Command pickers reject all writes. Invalid
  // values leave the entire selection intact.
  ResultCode _setSelection(
    PickerIntent intent,
    Set<String> ids,
    Origin origin,
  ) {
    if (mode == PickerMode.command) {
      return _publish(intent, origin, rejection: ResultCode.denied);
    }

    final selected = _immutableSet(ids);
    final rejection = _validateSelection(selected, state._collection);
    if (rejection != null) {
      return _publish(intent, origin, rejection: rejection);
    }
    if (_sameSelectionOrder(selected)) {
      return _publish(intent, origin);
    }

    final next = state.isOpen
        ? state._updateOpen(selection: selected)
        : state._close(selection: selected);
    return _publish(intent, origin, next: next);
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

  ResultCode _remove(PickerIntent intent, String id, Origin origin) {
    if (mode != PickerMode.multiple) {
      return _publish(intent, origin, rejection: ResultCode.denied);
    }
    if (!state._collection.positions.containsKey(id)) {
      return _publish(intent, origin, rejection: ResultCode.unknown);
    }
    if (!state.selected.contains(id)) {
      return _publish(intent, origin);
    }

    final remaining = _OrderedDeltaSet.removeId(state.selected, id);
    final next = state.isOpen
        ? state._updateOpen(selection: remaining)
        : state._close(selection: remaining);

    return _publish(intent, origin, next: next);
  }

  void _checkWrite(Origin origin) {
    _checkWritable();
    _checkOrigin(origin);
    if (_matching) {
      throw StateError('Cannot write from a picker matcher');
    }
  }

  /// Publish exactly once per intent. Only a new snapshot advances the revision.
  ResultCode _publish(
    PickerIntent? intent,
    Origin origin, {
    PickerState? next,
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
    if (intent == null ||
        before.isOpen != _state.isOpen ||
        before.query.text != _state.query.text) {
      _pendingRefresh = null;
    }
    return _emit(before, intent, origin, outcome);
  }

  @override
  void dispose() {
    if (_matching) {
      throw StateError('Cannot dispose from a picker matcher');
    }
    super.dispose();
  }
}
