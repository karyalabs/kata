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

  /// IDs the agent may change, in display order.
  List<String> get writable;

  /// The visible part of the controller's state as JSON. Hidden items, and
  /// any text that could name them, are left out.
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
  ResultCode apply(KataIntent intent, {required int revision});

  /// Closes the grant. Safe to call again.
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
    required this._targets,
    required this._view,
  }) : _visible = Set.unmodifiable(visible) {
    _writable = Set.unmodifiable(writable);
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
    _subscription = _controller.transitions.listen((transition) {
      if (transition.intent == null &&
          transition.result == ResultCode.changed) {
        revoke();
      }
    }, onDone: revoke);
  }

  final _Transitions<S, I> _controller;
  final Set<String> _visible;
  late final Set<String> _writable;
  final _allowed = <String>{};

  // The IDs an intent would change, read before applying it.
  final Iterable<String> Function(S state, I intent) _targets;
  final JsonMap Function(S state, Set<String> visible) _view;
  late final StreamSubscription<Transition<S, I>> _subscription;
  bool _closed = false;

  @override
  final String kind;

  @override
  final String itemsKey;

  @override
  int get revision => _controller.revision;

  @override
  bool get isClosed => _closed;

  @override
  List<String> get intents => List.unmodifiable(_allowed);

  @override
  List<String> get writable => List.unmodifiable(_writable);

  @override
  JsonMap view() => _view(_controller.state, _visible);

  @override
  ResultCode apply(KataIntent intent, {required int revision}) {
    if (_closed) {
      return ResultCode.revoked;
    }
    if (intent is! I || !_allowed.contains(intent.type)) {
      return ResultCode.denied;
    }
    if (revision != _controller.revision) {
      return ResultCode.stale;
    }
    final targets = _targets(_controller.state, intent);
    if (!targets.every(_writable.contains)) {
      return ResultCode.denied;
    }
    final result = _controller._applyAsAgent(intent);
    return result == ResultCode.unknown ? ResultCode.denied : result;
  }

  @override
  void revoke() {
    if (_closed) {
      return;
    }
    _closed = true;
    unawaited(_subscription.cancel());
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
