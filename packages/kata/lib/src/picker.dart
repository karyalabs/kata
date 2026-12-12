part of '../kata.dart';

enum PickerMode { single, multiple, command }

enum PickerAction { open, search, move, commit, remove, dismiss }

/// Committed search text. The Flutter editor owns intermediate IME text.
final class PickerQuery {
  PickerQuery(this.text) : _needle = text.trim().toLowerCase();

  final String text;
  final String _needle;

  bool matches(Choice item) => item.label.toLowerCase().contains(_needle);
}

final class PickerState {
  PickerState._(
    this.revision,
    this.isOpen,
    this.query,
    this.visible,
    this.active,
    this.selected,
  );

  final int revision;
  final bool isOpen;
  final PickerQuery query;
  final List<Choice> visible;
  final String? active;
  final Set<String> selected;
}

/// Trusted local diagnostics. Snapshots may include private search terms.
final class PickerTransition {
  const PickerTransition._(
    this.before,
    this.after,
    this.action,
    this.origin,
    this.target,
    this.outcome,
    this.command,
  );

  final PickerState before;
  final PickerState after;
  final PickerAction action;
  final Origin origin;
  final String? target;
  final Outcome outcome;

  /// Only populated for a successful command activation.
  final String? command;
}

/// A local picker over a fixed collection. Dispose with its owner.
final class PickerController {
  PickerController(Iterable<Choice> choices, {this.mode = PickerMode.single})
    : _items = _indexChoices(choices);

  final PickerMode mode;
  final Map<String, Choice> _items;
  late final List<Choice> items = List.unmodifiable(_items.values);
  final _events = StreamController<PickerTransition>.broadcast(sync: true);
  bool _dispatching = false;
  PickerState _state = PickerState._(
    0,
    false,
    PickerQuery(''),
    const [],
    null,
    const {},
  );
  PickerState get state => _state;
  Stream<PickerTransition> get events => _events.stream;

  Outcome open({Origin origin = Origin.app}) =>
      _apply(PickerAction.open, origin);
  Outcome dismiss({Origin origin = Origin.app}) =>
      _apply(PickerAction.dismiss, origin);
  Outcome search(String text, {Origin origin = Origin.app}) =>
      _apply(PickerAction.search, origin, text: text);
  Outcome move(int delta, {Origin origin = Origin.app}) =>
      _apply(PickerAction.move, origin, delta: delta);

  /// Commit a visible row or the current cursor when no ID is supplied.
  Outcome commit({String? target, Origin origin = Origin.app}) =>
      _apply(PickerAction.commit, origin, target: target ?? state.active);

  /// Remove a selected tag even when filtered out or closed.
  Outcome remove(String id, {Origin origin = Origin.app}) =>
      _apply(PickerAction.remove, origin, target: id);

  Outcome _apply(
    PickerAction action,
    Origin origin, {
    String? target,
    String text = '',
    int delta = 0,
  }) {
    if (_events.isClosed || _dispatching) {
      throw StateError('Picker is disposed or notifying observers');
    }
    if (origin == Origin.agent) {
      throw ArgumentError('No agent port is available for pickers');
    }
    final before = state;
    var active = before.active;
    var visible = before.visible;
    var query = before.query;
    var selected = before.selected;
    var opened = before.isOpen;
    String? command;

    Outcome emit(Outcome outcome) {
      _dispatching = true;
      try {
        _events.add(
          PickerTransition._(
            before,
            state,
            action,
            origin,
            target,
            outcome,
            command,
          ),
        );
      } finally {
        _dispatching = false;
      }
      return outcome;
    }

    if (!opened &&
        action != PickerAction.open &&
        action != PickerAction.remove) {
      return emit(Outcome.unchanged);
    }
    switch (action) {
      case PickerAction.open:
        if (opened) return emit(Outcome.unchanged);
        opened = true;
        visible = items;
        active =
            items.where((i) => selected.contains(i.id)).firstOrNull?.id ??
            items.where((i) => i.enabled).firstOrNull?.id;
      case PickerAction.search:
        if (text == query.text) return emit(Outcome.unchanged);
        query = PickerQuery(text);
        visible = List.unmodifiable(items.where(query.matches));
        if (!visible.any((i) => i.id == active)) {
          active = visible.where((i) => i.enabled).firstOrNull?.id;
        }
      case PickerAction.move:
        if (active == null) return emit(Outcome.unchanged);
        final rows = visible.where((i) => i.enabled).toList();
        final index = rows.indexWhere((i) => i.id == active);
        target = rows[(index + delta).clamp(0, rows.length - 1)].id;
        if (target == active) return emit(Outcome.unchanged);
        active = target;
      case PickerAction.commit:
        if (target == null) return emit(Outcome.unchanged);
        final item = _items[target];
        if (item == null || !visible.contains(item)) {
          return emit(Outcome.unknown);
        }
        if (!item.enabled) return emit(Outcome.disabled);
        switch (mode) {
          case PickerMode.single:
            selected = Set.unmodifiable([item.id]);
            opened = false;
          case PickerMode.command:
            command = item.id;
            opened = false;
          case PickerMode.multiple:
            final ids = {...selected};
            if (!ids.add(item.id)) ids.remove(item.id);
            selected = Set.unmodifiable(ids);
            active = item.id;
        }
      case PickerAction.remove:
        if (mode != PickerMode.multiple) return emit(Outcome.denied);
        if (!_items.containsKey(target)) return emit(Outcome.unknown);
        if (!selected.contains(target)) return emit(Outcome.unchanged);
        selected = Set.unmodifiable({...selected}..remove(target));
      case PickerAction.dismiss:
        opened = false;
    }

    if (!opened) {
      active = null;
      query = PickerQuery('');
      visible = const [];
    }
    _state = PickerState._(
      before.revision + 1,
      opened,
      query,
      visible,
      active,
      selected,
    );
    return emit(Outcome.changed);
  }

  void dispose() {
    if (_dispatching) throw StateError('Cannot dispose from an observer');
    unawaited(_events.close());
  }
}
