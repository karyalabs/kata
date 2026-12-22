part of '../kata.dart';

/// What an agent may see and do on one controller: a scoped, revocable
/// view of its state and the intents it may apply.
///
/// Create one with a controller's `grant` method, such as
/// [Arrangement.grant], and combine grants in an `AgentSession` from
/// `package:kata/agent.dart`. A grant closes when the host replaces the
/// controller's data or disposes it, and when [revoke] is called. Revoking
/// leaves the controller and other grants intact.
abstract final class Grant {
  /// The controller family, such as `selection` or `arrangement`.
  String get kind;

  /// The controller's current revision. Requests must name it.
  int get revision;

  /// Whether the grant was revoked or its controller's data changed.
  bool get isClosed;

  /// The wire types of the intents this grant allows, such as
  /// `arrangement.nudge`.
  List<String> get intents;

  /// IDs the agent may change now, in display order. Leaves out disabled
  /// items, and is empty once the grant closes.
  List<String> get writable;

  /// The visible part of the controller's state as JSON. Hidden items, and
  /// any text that could name them, are left out. Throws [StateError] once
  /// the grant closes.
  JsonMap view();

  /// The key in [view] that holds the grant's item list, such as `items`
  /// or `tiles`. Each entry is a JSON object with an `id`. A session pages
  /// this list and keeps every other key of the view whole.
  String get itemsKey;

  /// Applies [intent] for the agent if the grant allows it.
  ///
  /// Returns [ResultCode.revoked] once closed, [ResultCode.denied] for an
  /// intent this grant does not allow or one that would change an item
  /// outside [writable], and [ResultCode.stale] when [revision] is not the
  /// current one. Otherwise the controller's result, with
  /// [ResultCode.unknown] reported as denied so hidden IDs cannot be probed.
  ///
  /// The host sees each attempt as a [Transition] with [Origin.agent], even
  /// a stale or denied one. Only a closed grant, or an intent for another
  /// kind of controller, is refused without one.
  ResultCode apply(KataIntent intent, {required int revision});

  /// Closes the grant and cancels a grab made through it. Safe to call
  /// again.
  void revoke();
}

final class _ControllerGrant<S, I extends KataIntent> extends Grant {
  _ControllerGrant(
    this._controller, {
    required this.kind,
    required Map<Type, String> family,
    required Set<Type> intents,
    required Iterable<String> visible,
    required Iterable<String> writable,
    required this.itemsKey,
    required this._items,
    required this._targets,
    required this._view,
    this._ifHidden,
  }) : _generation = _controller._generation,
       _visible = Set.unmodifiable(visible),
       _writable = Set.unmodifiable(writable) {
    final unknown = {..._visible}
      ..removeAll([for (final item in _items(_controller.state)) item.id]);
    if (unknown.isNotEmpty) {
      throw ArgumentError.value(unknown, 'visible', 'Unknown $kind items');
    }
    for (final id in _writable) {
      if (!_visible.contains(id)) {
        throw ArgumentError.value(id, 'writable', 'Must also be visible');
      }
    }
    for (final type in intents) {
      final wire = family[type];
      if (wire == null) {
        throw ArgumentError.value(type, 'intents', 'Not a $kind intent');
      }
      _allowed.add(wire);
    }
  }

  final _Transitions<S, I> _controller;
  final int _generation;
  final Set<String> _visible;
  final Set<String> _writable;
  final _allowed = <String>{};

  // Every item, in display order.
  final Iterable<Item> Function(S state) _items;

  // The IDs an intent would change, read before applying it.
  final Iterable<String> Function(S state, I intent) _targets;
  final JsonMap Function(S state, Set<String> visible) _view;

  // For an intent that acts on the current item without naming it: that
  // item, and the result there would be if there were none. An agent gets
  // the same result when the item is hidden, so it cannot tell them apart.
  final (String? item, ResultCode otherwise)? Function(S state, I intent)?
  _ifHidden;
  bool _revoked = false;

  @override
  final String kind;

  @override
  final String itemsKey;

  @override
  int get revision => _controller.revision;

  @override
  bool get isClosed =>
      _revoked ||
      _controller.isDisposed ||
      _generation != _controller._generation;

  @override
  List<String> get intents => List.unmodifiable(_allowed);

  @override
  List<String> get writable => List.unmodifiable([
    if (!isClosed)
      for (final item in _items(_controller.state))
        if (item.enabled && _writable.contains(item.id)) item.id,
  ]);

  @override
  JsonMap view() {
    if (isClosed) {
      throw StateError('The $kind grant is closed');
    }
    return _view(_controller.state, _visible);
  }

  @override
  ResultCode apply(KataIntent intent, {required int revision}) {
    if (isClosed) {
      return ResultCode.revoked;
    }
    if (intent is! I) {
      return ResultCode.denied;
    }

    final rejection = _rejection(intent, revision: revision);
    if (rejection != null) {
      return _controller._rejectAsAgent(intent, rejection);
    }
    final result = _controller._applyAsAgent(intent);
    if (intent is Grab && result == ResultCode.changed) {
      _controller._grabbedThrough = this;
    }
    return result == ResultCode.unknown ? ResultCode.denied : result;
  }

  ResultCode? _rejection(I intent, {required int revision}) {
    if (!_allowed.contains(intent.type)) {
      return ResultCode.denied;
    }
    if (revision != _controller.revision) {
      return ResultCode.stale;
    }
    if (_ifHidden?.call(_controller.state, intent)
        case (final item?, final otherwise) when !_visible.contains(item)) {
      return otherwise;
    }
    final targets = _targets(_controller.state, intent);
    return targets.every(_writable.contains) ? null : ResultCode.denied;
  }

  @override
  void revoke() {
    final holds = !isClosed && identical(_controller._grabbedThrough, this);
    _revoked = true;
    // An observer cannot write. The next grab then takes over instead.
    if (holds && !_controller._notifying) {
      _controller._releaseAgentGrab();
    }
  }
}

JsonMap _choiceJson(Choice item, Set<String> selected) => {
  'id': item.id,
  'label': item.label,
  'description': ?item.description,
  if (!item.enabled) 'enabled': false,
  if (selected.contains(item.id)) 'selected': true,
};

String? _visibleId(String? id, Set<String> visible) =>
    id != null && visible.contains(id) ? id : null;
