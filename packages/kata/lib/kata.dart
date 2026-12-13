import 'dart:async';

part 'src/picker.dart';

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

/// The origin is diagnostic metadata, never an authorization credential.
enum Origin { app, pointer, keyboard, accessibility, agent }

enum Outcome { changed, unchanged, disabled, unknown, denied, stale, revoked }

/// Absolute writes are safe to retry. Toggle is reserved for local callers.
enum SelectionAction { select, deselect, toggle, extend, highlight, clear }

/// A read-only view of one revision of a fixed, ordered collection.
final class SelectionState {
  SelectionState._(
    this.items,
    this.revision,
    this.active,
    this.anchor,
    Iterable<String> ids,
  ) : selected = Set.unmodifiable(ids);

  final List<Choice> items;
  final int revision;
  final String? active;
  final String? anchor;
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
  final Outcome outcome;
}

/// Multiple selection with independent keyboard highlight and range anchor.
///
/// The owner disposes the controller. Observers are synchronous and read-only.
final class SelectionController {
  SelectionController(Iterable<Choice> items) {
    _byId = _indexChoices(items);
    _enabled = [
      for (final item in _byId.values)
        if (item.enabled) item.id,
    ];
    _state = SelectionState._(
      List.unmodifiable(_byId.values),
      0,
      _enabled.firstOrNull,
      null,
      const [],
    );
  }

  late final Map<String, Choice> _byId;
  late final List<String> _enabled;
  late SelectionState _state;
  final _events = StreamController<Transition>.broadcast(sync: true);
  bool _dispatching = false;

  SelectionState get state => _state;
  Stream<Transition> get events => _events.stream;

  /// Move by enabled positions, stopping at either end.
  Outcome move(int delta, {bool extend = false, Origin origin = Origin.app}) {
    final index = _enabled.indexOf(state.active ?? '');
    final id = index < 0
        ? null
        : _enabled[(index + delta).clamp(0, _enabled.length - 1)];
    return dispatch(
      extend ? SelectionAction.extend : SelectionAction.highlight,
      target: id,
      origin: origin,
    );
  }

  /// Apply one local intent. Only [SelectionAction.clear] omits the target.
  Outcome dispatch(
    SelectionAction action, {
    String? target,
    Origin origin = Origin.app,
  }) {
    if (origin == Origin.agent) {
      throw ArgumentError('Use a scoped SelectionPort for agent requests.');
    }
    return _apply(action, target, origin);
  }

  Outcome _apply(
    SelectionAction action,
    String? target,
    Origin origin, {
    Outcome? rejection,
  }) {
    if (_events.isClosed) throw StateError('SelectionController disposed');
    if (_dispatching) {
      throw StateError('Cannot write from a selection observer');
    }
    final before = state;
    Outcome finish(Outcome result) {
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
    var active = before.active;
    var anchor = before.anchor;
    final next = {...before.selected};
    if (action == SelectionAction.clear) {
      if (target != null) throw ArgumentError('Clear takes no target');
      next.clear();
      anchor = null;
    } else {
      final item = _byId[target];
      if (item == null) return finish(Outcome.unknown);
      if (!item.enabled) return finish(Outcome.disabled);
      final id = item.id;
      switch (action) {
        case SelectionAction.highlight:
          active = id;
        case SelectionAction.extend:
          anchor ??= active ?? id;
          final from = _enabled.indexOf(anchor);
          final to = _enabled.indexOf(id);
          final (start, end) = from <= to ? (from, to) : (to, from);
          next
            ..clear()
            ..addAll(_enabled.getRange(start, end + 1));
          active = id;
        case SelectionAction.toggle:
          if (!next.add(id)) next.remove(id);
          active = anchor = id;
        case SelectionAction.select:
          next.add(id);
        case SelectionAction.deselect:
          next.remove(id);
        case SelectionAction.clear:
          throw StateError('Clear was handled above');
      }
    }
    if (active == before.active &&
        anchor == before.anchor &&
        next.length == before.selected.length &&
        next.containsAll(before.selected)) {
      return finish(Outcome.unchanged);
    }
    _state = SelectionState._(
      before.items,
      before.revision + 1,
      active,
      anchor,
      next,
    );
    return finish(Outcome.changed);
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
  }) : _visible = Set.unmodifiable(visible),
       _writable = Set.unmodifiable(writable) {
    if (!_visible.containsAll(_writable) ||
        !_controller._byId.keys.toSet().containsAll(_visible)) {
      throw ArgumentError('Expected writable ⊆ visible ⊆ known IDs');
    }
  }

  final SelectionController _controller;
  final Set<String> _visible;
  final Set<String> _writable;
  bool _revoked = false;

  /// A revoked port or a disposed owner no longer accepts reads or writes.
  bool get isClosed => _revoked || _controller._events.isClosed;

  void revoke() => _revoked = true;

  /// Read the same projection used by [snapshot] without parsing JSON.
  ({int revision, List<PortItem> items}) read() {
    if (isClosed) {
      throw StateError('Port closed');
    }
    final state = _controller.state;
    final items = <PortItem>[];
    for (final item in state.items) {
      if (!_visible.contains(item.id)) {
        continue;
      }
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
    return (
      revision: state.revision,
      items: List<PortItem>.unmodifiable(items),
    );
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

  /// Set membership without moving the user's highlight or range anchor.
  Outcome setSelected(
    String id, {
    required bool selected,
    required int revision,
  }) {
    if (isClosed) return Outcome.revoked;
    final rejection = !_writable.contains(id)
        ? Outcome.denied
        : revision != _controller.state.revision
        ? Outcome.stale
        : null;
    return _controller._apply(
      selected ? SelectionAction.select : SelectionAction.deselect,
      id,
      Origin.agent,
      rejection: rejection,
    );
  }
}
