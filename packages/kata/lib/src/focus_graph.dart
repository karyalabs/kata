part of '../kata.dart';

/// The axis a linear region moves along.
enum FocusAxis { horizontal, vertical }

/// One node in a focus tree: a [FocusStop] that can hold focus, or a
/// [FocusRegion] of further nodes.
///
/// IDs are nonblank and unique within the whole tree, so a region can
/// remember a child and recovery can follow an ID across a rebuild.
sealed class FocusElement {
  const FocusElement._({required this.id, this.enabled = true, this.bounds});

  final String id;

  /// A disabled element stays in the tree but never receives focus.
  final bool enabled;

  /// Screen edges, read only by a spatial parent region. A region without
  /// bounds of its own uses the bounds of the stop it would enter.
  final SpatialBounds? bounds;
}

/// A leaf that can hold focus.
final class FocusStop extends FocusElement {
  const FocusStop(String id, {super.enabled = true, super.bounds})
    : super._(id: id);
}

/// An ordered group of elements and the rule for moving between them.
///
/// Entering a region focuses the child it last held, if that child can
/// still take focus, and otherwise its first eligible child. A child is
/// eligible when it is enabled and has an eligible stop of its own. Inside
/// a spatial region it also needs usable bounds.
final class FocusRegion extends FocusElement {
  /// Move in declared order along [axis]. Horizontal regions follow the
  /// graph's reading direction. The other axis passes to the parent.
  FocusRegion.linear({
    required super.id,
    required Iterable<FocusElement> children,
    FocusAxis this.axis = FocusAxis.vertical,
    this.wrap = false,
    this.bubbleAtEdge = false,
    super.enabled = true,
    super.bounds,
  }) : children = List.unmodifiable(children),
       super._();

  /// Move in all four physical directions by screen geometry, using
  /// [resolveSpatialFocus]. Children without usable bounds are skipped.
  FocusRegion.spatial({
    required super.id,
    required Iterable<FocusElement> children,
    this.bubbleAtEdge = false,
    super.enabled = true,
    super.bounds,
  }) : children = List.unmodifiable(children),
       axis = null,
       wrap = false,
       super._();

  final List<FocusElement> children;

  /// Null for a spatial region.
  final FocusAxis? axis;

  bool get spatial => axis == null;

  /// Continue from the opposite end instead of stopping at an edge.
  final bool wrap;

  /// Let the parent region handle the same direction when no local move is
  /// possible. A successful wrap stays local. Leave false to hold focus at
  /// the edge.
  final bool bubbleAtEdge;
}

/// A request to change focus in a [FocusGraph].
sealed class FocusIntent extends KataIntent {
  const FocusIntent();
}

/// Move from the focused stop in a physical direction.
final class MoveFocus extends FocusIntent {
  const MoveFocus(this.direction);

  final FocusDirection direction;

  @override
  String get type => 'focus.move';

  @override
  JsonMap get _fields => {'direction': direction.name};
}

/// Focus a stop, or the entry of a region. Use for pointer, accessibility
/// and app requests. It starts a fresh spatial path, so a later reversal
/// cannot jump back.
final class FocusOn extends FocusIntent {
  const FocusOn(this.id);

  final String id;

  @override
  String get type => 'focus.on';

  @override
  JsonMap get _fields => {'id': id};
}

/// Drop focus, for example when platform focus leaves the tree. Regions keep
/// their remembered children for the next entry.
final class Blur extends FocusIntent {
  const Blur();

  @override
  String get type => 'focus.blur';
}

final _focusIntentDecoders = <String, _IntentDecoder>{
  'focus.move': (body) =>
      body.done(MoveFocus(body.value('direction', FocusDirection.values))),
  'focus.on': (body) => body.done(FocusOn(body.id())),
  'focus.blur': (body) => body.done(const Blur()),
};

/// One revision of a [FocusGraph].
final class FocusState {
  const FocusState._({
    required this.root,
    required this.focused,
    required this.path,
    required this.revision,
  });

  final FocusRegion root;

  /// The focused stop, or null before entry or when nothing is eligible.
  final String? focused;

  /// IDs from the root to [focused], or empty when nothing has focus.
  final List<String> path;

  final int revision;
}

/// The result of one directional move.
final class FocusMove {
  const FocusMove._({
    required this.outcome,
    required this.handled,
    required this.focused,
    this.decision,
  });

  /// [ResultCode.changed] when focus moved, [ResultCode.unchanged] at an edge or
  /// off axis, and [ResultCode.unknown] when nothing had focus.
  final ResultCode outcome;

  /// Whether a region on the focused path consumed the direction, either by
  /// moving or by holding focus at its edge. A binding lets an unhandled
  /// key continue to its own ancestors.
  final bool handled;

  /// The focused stop after the move.
  final String? focused;

  /// The last spatial decision taken during the move, for diagnostics.
  /// It contains caller IDs and should remain in trusted app code.
  final SpatialDecision<String>? decision;
}

/// Focus traversal for a tree of nested regions, without a UI framework.
///
/// The graph owns three rules: how a direction moves between elements, which
/// child a region enters, and where focus goes when the tree changes. A
/// binding supplies the tree, maps keys to [FocusDirection]s and moves
/// platform focus to [focused]. The owner calls [dispose].
///
/// A grouped layout such as a TV catalog is a vertical region of horizontal
/// shelf regions. Each shelf remembers its own title.
final class FocusGraph
    with _Transitions<FocusState, FocusIntent>
    implements Interaction<FocusState, FocusIntent> {
  FocusGraph(FocusRegion root, {this.rightToLeft = false}) {
    _index = _indexTree(root);
    _root = root;
  }

  late FocusRegion _root;
  late Map<String, _Placement> _index;
  final _memory = <String, String>{};
  // The last decision per spatial region. Only the region that moved focus
  // keeps one, so an immediate reversal can retrace the same path.
  final _returnPaths = <String, SpatialDecision<String>>{};
  String? _focused;
  int _revision = 0;
  FocusState? _snapshot;

  @override
  FocusState get state => _snapshot ??= FocusState._(
    root: _root,
    focused: _focused,
    path: List.unmodifiable([
      for (final element in _pathTo(_focused)) element.id,
    ]),
    revision: _revision,
  );

  /// Physical left and right swap meaning in horizontal linear regions.
  /// Spatial regions always use physical directions.
  bool rightToLeft;

  /// Shorthand for the focused stop in [state].
  String? get focused => _focused;

  /// Number of accepted focus changes and tree replacements.
  @override
  int get revision => _revision;

  /// The stop that focusing [id] would reach, or null if it cannot take
  /// focus. Use this to find a region's entry without moving focus.
  String? entryOf(String id) {
    final placement = _index[id];
    if (placement == null || !_reachable(placement)) {
      return null;
    }
    return _entry(placement.element);
  }

  @override
  ResultCode apply(FocusIntent intent, {Origin origin = Origin.app}) {
    if (intent is MoveFocus) {
      return move(intent.direction, origin: origin).outcome;
    }
    _checkWritable();
    final before = state;
    final result = switch (intent) {
      FocusOn(:final id) => _focusOn(id),
      Blur() => _blur(),
      MoveFocus() => throw StateError('Handled above'),
    };
    return _emit(before, intent, origin, result);
  }

  ResultCode _focusOn(String id) {
    _returnPaths.clear();
    final placement = _index[id];
    if (placement == null) {
      return ResultCode.unknown;
    }
    final stop = _reachable(placement) ? _entry(placement.element) : null;
    if (stop == null) {
      return ResultCode.disabled;
    }
    return _commit(stop);
  }

  ResultCode _blur() {
    _returnPaths.clear();
    if (_focused == null) {
      return ResultCode.unchanged;
    }
    _focused = null;
    _advance();
    return ResultCode.changed;
  }

  /// Move from the focused stop in a physical [direction].
  ///
  /// The innermost region on the focused path tries first. A region passes
  /// the direction to its parent when it is off its axis, or at an edge
  /// with [FocusRegion.bubbleAtEdge] set. Entering a region restores the
  /// child it last held.
  ///
  /// Same as applying [MoveFocus], but returns whether a region consumed the
  /// direction, which a binding needs to decide whether a key bubbles.
  FocusMove move(FocusDirection direction, {Origin origin = Origin.app}) {
    _checkWritable();
    final before = state;
    final move = _move(direction);
    _emit(before, MoveFocus(direction), origin, move.outcome);
    return move;
  }

  FocusMove _move(FocusDirection direction) {
    final path = _pathTo(_focused);
    if (path.isEmpty) {
      return const FocusMove._(
        outcome: ResultCode.unknown,
        handled: false,
        focused: null,
      );
    }

    SpatialDecision<String>? decision;
    for (var depth = path.length - 2; depth >= 0; depth--) {
      final region = path[depth] as FocusRegion;
      final source = path[depth + 1].id;

      final String? target;
      if (region.spatial) {
        decision = _resolveSpatially(region, source, direction);
        target = decision.destination == source ? null : decision.destination;
      } else {
        final delta = _linearStep(region.axis!, direction);
        if (delta == null) {
          continue;
        }
        target = _moveInOrder(region, source, delta);
      }

      if (target == null) {
        // An edge decision replaces the return path, as a real press would.
        if (decision != null && region.spatial) {
          _returnPaths[region.id] = decision;
        }
        if (region.bubbleAtEdge) {
          continue;
        }
        return FocusMove._(
          outcome: ResultCode.unchanged,
          handled: true,
          focused: _focused,
          decision: decision,
        );
      }

      _returnPaths.clear();
      if (region.spatial) {
        _returnPaths[region.id] = decision!;
      }
      _commit(_entry(_index[target]!.element)!);
      return FocusMove._(
        outcome: ResultCode.changed,
        handled: true,
        focused: _focused,
        decision: decision,
      );
    }

    return FocusMove._(
      outcome: ResultCode.unchanged,
      handled: false,
      focused: _focused,
      decision: decision,
    );
  }

  /// Replace the tree in one revision, keeping focus where it can.
  ///
  /// Keep the focused stop if it is still eligible. Otherwise the deepest
  /// surviving region on the old path chooses: the next eligible survivor
  /// in its previous order, then the previous survivor, then its first
  /// eligible child. With no eligible destination, [focused] becomes null.
  /// Remembered children follow their IDs and are dropped when they vanish.
  ///
  /// The transition carries no intent: a new tree is host data.
  ResultCode replace(FocusRegion root, {bool? rightToLeft}) {
    _checkWritable();
    final before = state;
    final index = _indexTree(root);
    final oldPath = _pathTo(_focused);
    // Eligibility depends on the current tree. Capture old orders first.
    final oldOrders = [
      for (final element in oldPath)
        if (element is FocusRegion) _eligibleOrder(element) else null,
    ];

    _root = root;
    _index = index;
    if (rightToLeft != null) {
      this.rightToLeft = rightToLeft;
    }
    _memory.removeWhere(
      (region, child) =>
          _index[region]?.element is! FocusRegion ||
          _index[child]?.parent?.id != region,
    );
    _returnPaths.removeWhere((region, _) => !_index.containsKey(region));
    _focused = _recover(oldPath, oldOrders);
    _advance();
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

  String? _recover(
    List<FocusElement> oldPath,
    List<KataFocusOrder<String>?> oldOrders,
  ) {
    final focused = _focused;
    if (focused == null) {
      return null;
    }
    final current = _index[focused];
    if (current != null &&
        current.element is FocusStop &&
        _reachable(current)) {
      _remember(focused);
      return focused;
    }

    for (var depth = oldPath.length - 2; depth >= 0; depth--) {
      final placement = _index[oldPath[depth].id];
      final region = placement?.element;
      if (region is! FocusRegion || !_reachable(placement!)) {
        continue;
      }
      final child = _eligibleOrder(region)
          .restore(oldPath[depth + 1].id, previous: oldOrders[depth]!);
      if (child != null) {
        final stop = _entry(_index[child]!.element)!;
        _remember(stop);
        return stop;
      }
    }
    return null;
  }

  ResultCode _commit(String stop) {
    if (stop == _focused) {
      return ResultCode.unchanged;
    }
    _remember(stop);
    _focused = stop;
    _advance();
    return ResultCode.changed;
  }

  void _remember(String stop) {
    for (var placement = _index[stop]!; placement.parent != null;) {
      final parent = placement.parent!;
      _memory[parent.id] = placement.element.id;
      placement = _index[parent.id]!;
    }
  }

  String? _moveInOrder(FocusRegion region, String source, int delta) {
    final order = _eligibleOrder(region);
    if (order.stops.length <= 1) {
      return null;
    }
    final target = order.move(source, delta, wrap: region.wrap);
    return target == source ? null : target;
  }

  SpatialDecision<String> _resolveSpatially(
    FocusRegion region,
    String source,
    FocusDirection direction,
  ) {
    return resolveSpatialFocus(
      source: source,
      direction: direction,
      bounds: {
        for (final child in region.children)
          child.id: _entry(child) == null ? null : _boundsOf(child),
      },
      previous: _returnPaths[region.id],
    );
  }

  int? _linearStep(FocusAxis axis, FocusDirection direction) {
    return switch ((axis, direction)) {
      (FocusAxis.vertical, FocusDirection.up) => -1,
      (FocusAxis.vertical, FocusDirection.down) => 1,
      (FocusAxis.horizontal, FocusDirection.left) => rightToLeft ? 1 : -1,
      (FocusAxis.horizontal, FocusDirection.right) => rightToLeft ? -1 : 1,
      _ => null,
    };
  }

  KataFocusOrder<String> _eligibleOrder(FocusRegion region) {
    return KataFocusOrder([
      for (final child in region.children)
        if (_eligibleIn(region, child)) child.id,
    ]);
  }

  bool _eligibleIn(FocusRegion region, FocusElement child) {
    if (_entry(child) == null) {
      return false;
    }
    if (!region.spatial) {
      return true;
    }
    final bounds = _boundsOf(child);
    return bounds != null && _usable(bounds);
  }

  // Every element from the root down must be enabled and eligible in its
  // parent. A disabled region hides its whole subtree.
  bool _reachable(_Placement placement) {
    for (var current = placement; ; current = _index[current.parent!.id]!) {
      final parent = current.parent;
      if (parent == null) {
        return current.element.enabled;
      }
      if (!_eligibleIn(parent, current.element)) {
        return false;
      }
    }
  }

  String? _entry(FocusElement element) {
    if (!element.enabled) {
      return null;
    }
    switch (element) {
      case FocusStop():
        return element.id;
      case FocusRegion():
        final remembered = _index[_memory[element.id]];
        if (remembered != null &&
            remembered.parent?.id == element.id &&
            _eligibleIn(element, remembered.element)) {
          return _entry(remembered.element);
        }
        for (final child in element.children) {
          if (_eligibleIn(element, child)) {
            return _entry(child);
          }
        }
        return null;
    }
  }

  SpatialBounds? _boundsOf(FocusElement element) {
    if (element.bounds case final bounds?) {
      return bounds;
    }
    if (element is FocusRegion) {
      final stop = _entry(element);
      return stop == null ? null : _index[stop]!.element.bounds;
    }
    return null;
  }

  List<FocusElement> _pathTo(String? id) {
    final path = <FocusElement>[];
    for (var placement = _index[id]; placement != null;) {
      path.add(placement.element);
      placement = placement.parent == null
          ? null
          : _index[placement.parent!.id];
    }
    return path.reversed.toList();
  }

  void _advance() {
    _revision++;
    _snapshot = null;
  }
}

typedef _Placement = ({FocusElement element, FocusRegion? parent});

Map<String, _Placement> _indexTree(FocusRegion root) {
  final index = <String, _Placement>{};
  void visit(FocusElement element, FocusRegion? parent) {
    if (element.id.trim().isEmpty || index.containsKey(element.id)) {
      throw ArgumentError.value(
        element.id,
        'root',
        'Expected a unique nonempty focus ID',
      );
    }
    index[element.id] = (element: element, parent: parent);
    if (element is FocusRegion) {
      for (final child in element.children) {
        visit(child, element);
      }
    }
  }

  visit(root, null);
  return index;
}
