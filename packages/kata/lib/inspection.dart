/// Opt-in, read-only diagnostics for trusted local tools.
///
/// No service is registered. Never substitute these views for a scoped
/// [Grant]. Even redacted events reveal activity and item counts.
library;

import 'dart:async';
import 'dart:collection';

import 'package:kata/kata.dart';

/// A supported operation and the choices it applies to in this revision.
///
/// An empty target list represents a component-level operation.
final class InspectionAction {
  const InspectionAction._(this.name, this.targets, [this._total]);

  final int? _total;

  /// Number of eligible targets, including those beyond a summary preview.
  int get targetCount => _total ?? targets.length;

  final String name;
  final List<int> targets;

  Map<String, Object> toJson() => {'name': name, 'targets': targets};
}

/// A projected attempt. Unchanged and rejected attempts keep the same revision.
final class InspectionEvent {
  const InspectionEvent._({
    required this.action,
    required this.origin,
    required this.outcome,
    required this.target,
    required this.before,
    required this.after,
  });

  final String action;
  final Origin origin;
  final ResultCode outcome;
  final int? target;
  final int before;
  final int after;

  Map<String, Object?> toJson() => {
    'action': action,
    'origin': origin.name,
    'outcome': outcome.name,
    'target': target,
    'before': before,
    'after': after,
  };
}

/// Current one-based positions, including empty groups and disabled choices.
/// Positions can change on reorder even when the cursor keeps the same IDs.
final class GroupedInspection {
  GroupedInspection._(GroupedCursor cursor)
    : groupCount = cursor.groups.length,
      active = _position(cursor);

  final int groupCount;

  /// Null when no group contains an enabled choice.
  final ({int group, int item, int itemCount})? active;

  static ({int group, int item, int itemCount})? _position(
    GroupedCursor cursor,
  ) {
    final location = cursor.active;
    if (location == null) {
      return null;
    }
    final index = cursor.indexOf(location.groupId)!;
    final group = cursor.groups[index];
    return (
      group: index + 1,
      item: group.indexOf(location.itemId)! + 1,
      itemCount: group.items.length,
    );
  }

  Map<String, int> toJson() => {
    'groupCount': groupCount,
    if (active case final position?) ...{
      'group': position.group,
      'item': position.item,
      'itemCount': position.itemCount,
    },
  };
}

/// An immutable local projection. Choice numbers are one-based positions
/// on first observation, stable while an ID remains in the collection.
final class InspectionSnapshot {
  InspectionSnapshot._({
    required this.target,
    required this.kind,
    required this.revision,
    required this.active,
    required this.activeSelected,
    this.activePosition,
    this.anchorPosition,
    this.grouped,
    required this.hasFocus,
    required this.anchor,
    required this.isOpen,
    required this.isSummary,
    required this.visibleCount,
    required this.selectedCount,
    required this.visible,
    required this.selected,
    required Iterable<InspectionAction> actions,
    required Iterable<InspectionEvent> history,
  }) : actions = List.unmodifiable(actions),
       history = List.unmodifiable(history);

  final int target;
  final String kind;
  final int revision;

  /// Grouped cursors report positions here and leave flat choice fields empty.
  final GroupedInspection? grouped;

  /// Logical cursor, which can remain active after keyboard focus leaves.
  final int? active;

  /// Whether the logical cursor points to a selected choice.
  /// False when there is no active choice.
  final bool activeSelected;

  /// One-based display position of [active], including disabled rows.
  /// Null without an active row or for a grouped cursor.
  final int? activePosition;

  /// One-based display position of the selection [anchor], if set.
  final int? anchorPosition;

  /// Whether keyboard focus is inside the component at the time of the read.
  /// Null when the host did not report focus. This value is independent of
  /// [active] and [isOpen].
  final bool? hasFocus;

  final int? anchor;

  /// Null for always-present collections.
  final bool? isOpen;

  /// Summaries omit visible ordinals and preview at most five selected
  /// choices and five targets per action. Counts always describe all rows.
  final bool isSummary;
  final int visibleCount;
  final int selectedCount;

  final List<int> visible;
  final List<int> selected;
  final List<InspectionAction> actions;

  /// Oldest to newest, with no raw queries, labels or caller IDs.
  final List<InspectionEvent> history;

  Map<String, Object?> toJson() => {
    'target': target,
    'kind': kind,
    'revision': revision,
    'active': active,
    if (activePosition != null) 'activePosition': activePosition,
    if (anchorPosition != null) 'anchorPosition': anchorPosition,
    if (grouped != null) 'grouped': grouped!.toJson(),
    if (hasFocus != null) 'hasFocus': hasFocus,
    'anchor': anchor,
    'open': isOpen,
    if (isSummary) ...{
      'visibleCount': visibleCount,
      'selectedCount': selectedCount,
      'activeSelected': activeSelected,
    } else
      'visible': visible,
    'selected': selected,
    'actions': [
      for (final action in actions)
        if (isSummary)
          {
            'name': action.name,
            'targets': action.targets,
            'targetCount': action.targetCount,
          }
        else
          action.toJson(),
    ],
    'history': [for (final event in history) event.toJson()],
  };
}

/// A host-owned collection of live targets. IDs are unique for the lifetime
/// of this registry. Detaching a target never disposes its controller.
final class InteractionInspector {
  InteractionInspector({this.historyLimit = 32}) {
    RangeError.checkNotNegative(historyLimit, 'historyLimit');
  }

  final int historyLimit;
  final _targets = <int, _Target>{};
  int _nextId = 1;
  bool _disposed = false;

  /// Returns a copy so callers can safely iterate during detach.
  List<int> get targets => List.unmodifiable(_targets.keys);

  /// The only target reporting keyboard focus, or null if none or several do.
  ///
  /// Discovery samples focus readers without building snapshots. Missing or
  /// failing readers are skipped so one view cannot hide another's focus.
  int? get focusedTarget {
    int? focused;
    for (final id in targets) {
      try {
        if (_targets[id]?.readFocus?.call() != true) {
          continue;
        }
      } catch (_) {
        // A host exception may contain private application data.
        continue;
      }
      if (focused != null) {
        return null;
      }
      focused = id;
    }
    return _targets.containsKey(focused) ? focused : null;
  }

  /// Read the current projection, or null for a detached target.
  ///
  /// This samples the optional host focus reader once per snapshot. A focus
  /// change alone leaves the controller revision and event history untouched.
  InspectionSnapshot? read(int id) => _targets[id]?.snapshot(summary: false);

  /// Read counts and five-item previews without expanding a large selection.
  /// Focus and history are sampled just as for [read]. Detached IDs return null.
  InspectionSnapshot? readSummary(int id) =>
      _targets[id]?.snapshot(summary: true);

  _Target _register(List<Choice> choices, bool? Function()? readFocus) {
    if (_disposed) {
      throw StateError('Inspector disposed');
    }
    final target = _Target(_nextId++, choices, historyLimit, readFocus);
    _targets[target.id] = target;
    return target;
  }

  /// Observe a list from its current revision onwards.
  ///
  /// Supply a synchronous, side-effect-free [readFocus] to report keyboard
  /// focus within the list. Return null while the host cannot tell.
  /// Detach before disposing any focus objects captured by the callback.
  int watchSelection(
    SelectionController controller, {
    bool? Function()? readFocus,
  }) {
    final target = _register(controller.state.items, readFocus);
    target.snapshot = ({required summary}) =>
        target.selection(controller.state, summary: summary);
    target.subscription = controller.transitions.listen((event) {
      if (event.before.items != event.after.items) {
        target.index(event.after.items);
      }
      final (action, id) = _describe(event);
      target.record(
        action: action,
        origin: event.origin,
        outcome: event.result,
        id: id,
        before: event.before.revision,
        after: event.after.revision,
      );
    }, onDone: () => _targets.remove(target.id));
    return target.id;
  }

  /// Observe current positions without indexing choices in other groups.
  ///
  /// Grouped snapshots do not record attempt history yet.
  int watchGrouped(GroupedCursor cursor, {bool? Function()? readFocus}) {
    final target = _register(const [], readFocus);
    target.snapshot = ({required summary}) => InspectionSnapshot._(
      isSummary: summary,
      target: target.id,
      kind: 'grouped',
      visibleCount: 0,
      selectedCount: 0,
      revision: cursor.revision,
      grouped: GroupedInspection._(cursor),
      hasFocus: readFocus?.call(),
      active: null,
      activeSelected: false,
      anchor: null,
      isOpen: null,
      visible: const [],
      selected: const [],
      actions: [
        if (cursor.active != null) ...[
          const InspectionAction._('moveGroup', []),
          const InspectionAction._('moveItem', []),
        ],
      ],
      history: const [],
    );
    target.subscription = cursor.transitions.listen(
      null,
      onDone: () => _targets.remove(target.id),
    );
    return target.id;
  }

  /// Observe a picker without retaining transition objects or search text.
  ///
  /// [readFocus] has the same lifetime as in [watchSelection]. Include any
  /// trigger, editor and popup that belong to this component.
  int watchPicker(PickerController controller, {bool? Function()? readFocus}) {
    final target = _register(controller.items, readFocus);
    target.snapshot = ({required summary}) =>
        target.picker(controller.mode, controller.state, summary: summary);
    target.subscription = controller.transitions.listen((event) {
      if (event.intent == null) {
        target.index(event.after.items);
      }
      final (action, id) = _describePicker(event);
      target.record(
        action: action,
        origin: event.origin,
        outcome: event.result,
        id: id,
        before: event.before.revision,
        after: event.after.revision,
      );
    }, onDone: () => _targets.remove(target.id));
    return target.id;
  }

  /// Observe any [Interaction], such as an [Arrangement], [Commands] or a
  /// [FocusGraph], from its current revision onwards.
  ///
  /// History records each attempt's intent wire type, such as
  /// `arrangement.grab` (or `replace` for a host data change), with its
  /// origin, result and revisions. Intent fields and IDs are left out.
  /// Snapshots report [label] as the kind, or `interaction` without one,
  /// plus the revision, focus and history; choice fields stay empty.
  /// [readFocus] has the same lifetime as in [watchSelection].
  int watch(
    Interaction<Object?, KataIntent> controller, {
    String? label,
    bool? Function()? readFocus,
  }) {
    final target = _register(const [], readFocus);
    target.snapshot = ({required summary}) => InspectionSnapshot._(
      isSummary: summary,
      target: target.id,
      kind: label ?? 'interaction',
      visibleCount: 0,
      selectedCount: 0,
      revision: controller.revision,
      hasFocus: readFocus?.call(),
      active: null,
      activeSelected: false,
      anchor: null,
      isOpen: null,
      visible: const [],
      selected: const [],
      actions: const [],
      history: target._history,
    );

    // Transitions carry states, not revisions. Every transition is
    // delivered synchronously, so the last one seen is the one before.
    var revision = controller.revision;
    target.subscription = controller.transitions.listen((event) {
      final before = revision;
      revision = controller.revision;
      target.record(
        action: event.intent?.type ?? 'replace',
        origin: event.origin,
        outcome: event.result,
        id: null,
        before: before,
        after: revision,
      );
    }, onDone: () => _targets.remove(target.id));
    return target.id;
  }

  /// Stop observing immediately. Safe to call again after stream closure.
  void detach(int id) {
    final target = _targets.remove(id);
    if (target != null) {
      unawaited(target.subscription.cancel());
    }
  }

  /// Cancel all subscriptions and permanently close this registry.
  void dispose() {
    _disposed = true;
    for (final id in targets) {
      detach(id);
    }
  }
}

class _Target {
  _Target(this.id, List<Choice> items, this.limit, this.readFocus) {
    index(items);
  }

  int _nextPosition = 1;
  List<Choice>? _indexed;

  void index(List<Choice> items) {
    final previous = _indexed;
    if (identical(items, previous)) {
      return;
    }
    _indexed = items;
    if (previous != null && _sameLayout(previous, items)) {
      // A label change can affect a filter. Only carry forward the projection
      // when it covered the entire source list.
      if (identical(_rows, previous)) {
        _rows = items;
      }
      return;
    }
    _rows = null;
    _selection = null;
    final current = items.map((item) => item.id).toSet();
    _positions.removeWhere((id, _) => !current.contains(id));
    for (final id in current) {
      _positions.putIfAbsent(id, () => _nextPosition++);
    }
  }

  bool _sameLayout(List<Choice> before, List<Choice> after) {
    if (before.length != after.length) {
      return false;
    }
    for (var i = 0; i < before.length; i++) {
      if (before[i].id != after[i].id ||
          before[i].enabled != after[i].enabled) {
        return false;
      }
    }
    return true;
  }

  final int id;
  final int limit;
  final bool? Function()? readFocus;
  final _positions = <String, int>{};
  final _history = Queue<InspectionEvent>();
  late final StreamSubscription<void> subscription;
  late final InspectionSnapshot Function({required bool summary}) snapshot;

  // Both controllers share immutable collections across cursor moves. Keep
  // only the last projection of each, never a snapshot or a focus reading.
  List<Choice>? _rows;
  Set<String>? _selection;
  late List<int> _visible;
  late List<int> _enabled;
  late List<int> _selected;

  static const _previewSize = 5;
  bool _summary = false;
  int _enabledCount = 0;

  void _project(
    List<Choice> rows,
    Set<String> selection, {
    required bool summary,
  }) {
    if (!identical(rows, _rows) || summary != _summary) {
      _visible = summary
          ? const []
          : List.unmodifiable(rows.map((row) => _positions[row.id]!));
      final enabled = <int>[];
      var count = 0;
      for (final row in rows) {
        if (row.enabled) {
          if (!summary || count < _previewSize) {
            enabled.add(_positions[row.id]!);
          }
          count++;
        }
      }
      _enabledCount = count;
      _enabled = List.unmodifiable(enabled);
      _rows = rows;
    }
    if (!identical(selection, _selection) || summary != _summary) {
      final ids = summary ? selection.take(_previewSize) : selection;
      _selected = List.unmodifiable(ids.map((key) => _positions[key]!));
      _selection = selection;
    }
    _summary = summary;
  }

  void record({
    required String action,
    required Origin origin,
    required ResultCode outcome,
    required String? id,
    required int before,
    required int after,
  }) {
    if (limit == 0) {
      return;
    }
    if (_history.length == limit) {
      _history.removeFirst();
    }
    _history.add(
      InspectionEvent._(
        action: action,
        origin: origin,
        outcome: outcome,
        target: _positions[id],
        before: before,
        after: after,
      ),
    );
  }

  // Stable choice numbers and current display positions can differ after
  // a reorder or filter. Use the controller's indices even for large lists.
  int? _position(int? index) => index == null ? null : index + 1;

  InspectionSnapshot selection(SelectionState state, {required bool summary}) {
    // A listener registered before the inspector can read the new state
    // while the replacement event is still being delivered.
    index(state.items);
    _project(state.items, state.selected, summary: summary);
    return InspectionSnapshot._(
      isSummary: summary,
      visibleCount: state.items.length,
      selectedCount: state.selected.length,
      target: id,
      kind: 'selection',
      activePosition: _position(state.indexOf(state.active)),
      anchorPosition: _position(state.indexOf(state.anchor)),
      revision: state.revision,
      active: _positions[state.active],
      activeSelected: state.selected.contains(state.active),
      hasFocus: readFocus?.call(),
      anchor: _positions[state.anchor],
      isOpen: null,
      visible: _visible,
      selected: _selected,
      actions: [
        if (_enabled.isNotEmpty)
          for (final action in _targetedActions)
            InspectionAction._(action, _enabled, _enabledCount),
        const InspectionAction._('clear', []),
        if (_enabled.isNotEmpty) const InspectionAction._('selectAll', []),
      ],
      history: _history,
    );
  }

  InspectionSnapshot picker(
    PickerMode mode,
    PickerState state, {
    required bool summary,
  }) {
    index(state.items);
    _project(state.visible, state.selected, summary: summary);
    return InspectionSnapshot._(
      isSummary: summary,
      visibleCount: state.visible.length,
      selectedCount: state.selected.length,
      target: id,
      kind: mode.name,
      activePosition: _position(state.activeIndex),
      revision: state.revision,
      active: _positions[state.active],
      activeSelected: state.selected.contains(state.active),
      hasFocus: readFocus?.call(),
      anchor: null,
      isOpen: state.isOpen,
      visible: _visible,
      selected: _selected,
      actions: [
        if (state.isOpen) ...[
          const InspectionAction._('dismiss', []),
          const InspectionAction._('search', []),
          if (_enabled.isNotEmpty) ...[
            const InspectionAction._('move', []),
            InspectionAction._('commit', _enabled, _enabledCount),
          ],
        ] else
          const InspectionAction._('open', []),
        if (mode == PickerMode.multiple && state.selected.isNotEmpty)
          InspectionAction._('remove', _selected, state.selected.length),
      ],
      history: _history,
    );
  }
}

const _targetedActions = [
  'select',
  'deselect',
  'toggle',
  'extend',
  'highlight',
];

// Inspection keeps its own short action names, independent of the intent
// wire types. A relative move records the row it reached.
(String, String?) _describe(SelectionTransition event) {
  return switch (event.intent) {
    null => ('replace', null),
    Highlight(:final id) => ('highlight', id),
    Select(:final id) => ('select', id),
    Deselect(:final id) => ('deselect', id),
    Toggle(:final id) => ('toggle', id),
    Extend(:final id) => ('extend', id),
    MoveActive(:final extend) => (
      extend ? 'extend' : 'highlight',
      event.result.isAccepted ? event.after.active : null,
    ),
    ClearSelection() => ('clear', null),
    SelectAll() => ('selectAll', null),
    SetSelection() || UpdateMembership() => ('setSelection', null),
  };
}

(String, String?) _describePicker(PickerTransition event) {
  return switch (event.intent) {
    null => ('replace', null),
    OpenPicker() => ('open', null),
    DismissPicker() => ('dismiss', null),
    Search() => ('search', null),
    MoveActive() => (
      'move',
      event.result.isAccepted ? event.after.active : null,
    ),
    Commit(:final id) => ('commit', id),
    RemoveTag(:final id) => ('remove', id),
    SetSelection() => ('setSelection', null),
  };
}
