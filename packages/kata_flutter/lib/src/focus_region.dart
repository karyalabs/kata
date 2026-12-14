part of '../kata_flutter.dart';

/// One ordered stop in a [KataFocusRegion]. Keep [id] stable across rebuilds.
///
/// The child can be a focusable widget or a composite with its own traversal.
/// Entry uses its last focused descendant, falling back to the first eligible
/// descendant. If a region rebuild removes the focused field, disables it
/// or hides it with [Offstage], the region prefers an eligible sibling.
/// A newer host request takes precedence over offstage recovery. If no
/// destination remains, the hidden field releases focus to its scope.
/// Disabled groups stay visible but cannot receive focus.
class KataFocusGroup {
  const KataFocusGroup({
    required this.id,
    required this.child,
    this.enabled = true,
  });

  final Object id;
  final Widget child;
  final bool enabled;
}

/// Moves between groups along one axis, leaving Tab and the other axis to
/// Flutter and the controls inside each group. Child handlers run first.
///
/// Place each widget supplied to [builder] once, in logical reading order.
/// The region handles mounted groups. Use stable, unique IDs and omit groups
/// that no longer exist. It does not require a particular layout widget.
class KataFocusRegion extends StatefulWidget {
  KataFocusRegion({
    super.key,
    required Iterable<KataFocusGroup> groups,
    required this.builder,
    this.axis = Axis.vertical,
    this.autofocus = false,
    this.bubbleAtEdge = false,
    this.wrap = false,
  }) : groups = List.unmodifiable(groups),
       spatial = false,
       onDecision = null;

  /// Resolve all four arrows from the screen bounds of each group's entry.
  /// Use one group per target in a mounted, freeform layout. Physical arrows
  /// keep their meaning in RTL. Edges hold focus by default.
  KataFocusRegion.spatial({
    super.key,
    required Iterable<KataFocusGroup> groups,
    required this.builder,
    this.autofocus = false,
    this.bubbleAtEdge = false,
    this.onDecision,
  }) : groups = List.unmodifiable(groups),
       spatial = true,
       axis = Axis.vertical,
       wrap = false;

  /// Whether movement uses screen geometry instead of declared order.
  final bool spatial;

  /// Local diagnostics for each spatial arrow press, including edge stops.
  /// The decision contains caller IDs and should remain in trusted app code.
  final ValueChanged<SpatialDecision<Object>>? onDecision;

  final List<KataFocusGroup> groups;
  final Widget Function(BuildContext, List<Widget>) builder;
  final Axis axis;

  /// Ask Flutter to enter the first available group when the region mounts.
  final bool autofocus;

  /// Let an ancestor handle the same arrow when no local move is possible.
  ///
  /// Use this on an inner region to leave it at either end. A successful
  /// wrap stays local. With a single eligible group, the arrow can bubble.
  /// Leave false to consume the arrow and keep focus at the edge.
  final bool bubbleAtEdge;

  /// Continue from the opposite edge instead of stopping at the boundary.
  final bool wrap;

  @override
  State<KataFocusRegion> createState() => _KataFocusRegionState();
}

class _KataFocusRegionState extends State<KataFocusRegion> {
  final _anchors = <Object, _FocusAnchor>{};
  final _stopIndices = <Object, int>{};
  late KataFocusOrder<Object> _order;
  SpatialDecision<Object>? _previous;
  FocusNode? _expected;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    _updateGroups();
    FocusManager.instance.addListener(_rememberFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered || !widget.autofocus) {
      return;
    }
    // Android can mount the route before the view has a physical size.
    // Wait for real metrics rather than consuming autofocus on a zero frame.
    if (widget.spatial && (MediaQuery.maybeSizeOf(context)?.isEmpty ?? false)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _entered || !widget.autofocus) {
        return;
      }
      final target = _firstEntry();
      if (target != null) {
        _entered = true;
        FocusScope.of(context).autofocus(target);
      }
    });
  }

  void _rememberFocus() {
    final current = FocusManager.instance.primaryFocus;
    if (current != _expected) {
      _previous = null;
      _expected = null;
    }
    if (current == null) {
      return;
    }
    for (final ancestor in current.ancestors.whereType<_FocusAnchor>()) {
      if (_anchors[ancestor.id] == ancestor) {
        ancestor.remembered = current;
        return;
      }
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberFocus);
    for (final anchor in _anchors.values) {
      anchor.dispose();
    }
    super.dispose();
  }

  void _updateGroups() {
    final ids = <Object>{};
    for (final group in widget.groups) {
      if (!ids.add(group.id)) {
        throw ArgumentError.value(group.id, 'groups', 'Duplicate focus group');
      }
      _anchors.putIfAbsent(group.id, () => _FocusAnchor(group.id));
    }
    for (final id in _anchors.keys.toSet().difference(ids)) {
      final removed = _anchors.remove(id)!;
      // The old Focus widget detaches during this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
    }
    _order = KataFocusOrder([
      for (final group in widget.groups)
        if (group.enabled) group.id,
    ]);
    _stopIndices.clear();
    for (final (index, id) in _order.stops.indexed) {
      _stopIndices[id] = index;
    }
  }

  FocusNode? _firstEntry() {
    for (final id in _order.stops) {
      final entry = _anchors[id]?.entry;
      if (entry == null) {
        continue;
      }
      if (!widget.spatial || _screenBounds(entry) != null) {
        return entry;
      }
    }
    return null;
  }

  bool _eligible(Object id) {
    final node = _anchors[id]?.entry;
    return widget.spatial ? _screenBounds(node) != null : node != null;
  }

  KataFocusOrder<Object> _available() => KataFocusOrder([
    for (final id in _order.stops)
      if (_eligible(id)) id,
  ]);

  @override
  void didUpdateWidget(KataFocusRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _order;
    final source = previous.stops
        .where((id) => _anchors[id]!.hasFocus)
        .firstOrNull;
    _updateGroups();
    if (source == null) {
      return;
    }

    // New destinations may be inserted in this same frame. Wait for their
    // focus nodes to attach, and never pull focus back from a different route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final anchor = _anchors[source];
      final current = primaryFocus;
      if (current != null && anchor?.hasFocus != true) {
        return;
      }

      // A detached field clears primary focus immediately. An offstage field
      // stays attached, even while a host focus request is still pending.
      final hidden = current != null && !_isOnstage(current);
      if (hidden) {
        FocusManager.instance.applyFocusChangesIfNeeded();
        if (primaryFocus != current) {
          return;
        }
      }

      if (_eligible(source)) {
        if (current == null || !current.canRequestFocus || hidden) {
          _requestEntry(anchor?.entry);
        }
        return;
      }
      final destination = _available().restore(source, previous: previous);
      if (destination != null) {
        _requestEntry(_anchors[destination]?.entry);
      } else if (hidden) {
        current.unfocus();
      }
    });
  }

  bool _move(Object source, int delta) {
    final sourceIndex = _stopIndices[source];
    if (sourceIndex == null || _anchors[source]?.entry == null) {
      return false;
    }
    final stops = _order.stops;
    if (delta == 0 || stops.length <= 1) {
      return false;
    }

    final step = delta.sign;
    for (var offset = 1; offset < stops.length; offset++) {
      final raw = sourceIndex + step * offset;
      if (!widget.wrap && (raw < 0 || raw >= stops.length)) {
        return false;
      }
      final index = widget.wrap ? raw % stops.length : raw;
      final entry = _anchors[stops[index]]?.entry;
      if (entry != null) {
        _requestEntry(entry);
        return true;
      }
    }
    return false;
  }

  bool _moveSpatially(Object source, SpatialDirection direction) {
    final entries = {
      for (final group in widget.groups)
        group.id: group.enabled ? _anchors[group.id]?.entry : null,
    };
    final decision = resolveSpatialFocus(
      source: source,
      direction: direction,
      bounds: {
        for (final entry in entries.entries)
          entry.key: _screenBounds(entry.value),
      },
      previous: _previous,
    );
    final target = entries[decision.destination];
    _previous = decision;
    _expected = target;
    final moved = target != null && decision.destination != source;
    if (moved) {
      _requestEntry(target);
    }
    widget.onDecision?.call(decision);
    return moved;
  }

  void _requestEntry(FocusNode? target) {
    if (target == null) {
      return;
    }
    target.requestFocus();
    // Restoration can run after layout, and a plain Focus child need not
    // rebuild. Schedule a frame to check where focus actually landed.
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !target.hasPrimaryFocus || target.context == null) {
        return;
      }
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        Scrollable.ensureVisible(target.context!, alignmentPolicy: policy);
      }
    });
  }

  SpatialBounds? _screenBounds(FocusNode? node) {
    final render = node?.context?.findRenderObject();
    if (render is! RenderBox ||
        !render.attached ||
        !render.hasSize ||
        render.size.isEmpty) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      render.getTransformTo(null),
      Offset.zero & render.size,
    );
    if (!rect.isFinite || rect.isEmpty) {
      return null;
    }
    return (
      left: rect.left,
      top: rect.top,
      right: rect.right,
      bottom: rect.bottom,
    );
  }

  KeyEventResult _onKey(Object id, KeyEvent event) {
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => SpatialDirection.left,
      LogicalKeyboardKey.arrowRight => SpatialDirection.right,
      LogicalKeyboardKey.arrowUp => SpatialDirection.up,
      LogicalKeyboardKey.arrowDown => SpatialDirection.down,
      _ => null,
    };
    if (direction == null) {
      return KeyEventResult.ignored;
    }
    final arrow = SingleActivator(event.logicalKey);
    if (!arrow.accepts(event, HardwareKeyboard.instance)) {
      return KeyEventResult.ignored;
    }

    final bool moved;
    if (widget.spatial) {
      moved = _moveSpatially(id, direction);
    } else {
      final delta = _logicalStep(direction);
      if (delta == null) {
        return KeyEventResult.ignored;
      }
      moved = _move(id, delta);
    }

    // Let Flutter continue up the existing focus path. Re-dispatching would
    // give the child a second chance to act on the same physical key.
    if (!moved && widget.bubbleAtEdge) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  int? _logicalStep(SpatialDirection direction) {
    if (widget.axis == Axis.vertical) {
      return switch (direction) {
        SpatialDirection.up => -1,
        SpatialDirection.down => 1,
        _ => null,
      };
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return switch (direction) {
      SpatialDirection.left => rtl ? 1 : -1,
      SpatialDirection.right => rtl ? -1 : 1,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, [
      for (final group in widget.groups)
        Focus(
          key: ValueKey(group.id),
          focusNode: _anchors[group.id],
          includeSemantics: false,
          descendantsAreFocusable: group.enabled,
          onKeyEvent: (_, event) => _onKey(group.id, event),
          child: group.child,
        ),
    ]);
  }
}

// Offstage children still participate in Flutter's focus tree. Check this
// before choosing a group entry so one hidden field cannot mask its siblings.
// A field outside a scroll viewport remains eligible for reveal.
bool _isOnstage(FocusNode node) {
  final render = node.context?.findRenderObject();
  if (render == null || !render.attached) {
    return false;
  }
  for (RenderObject? parent = render; parent != null; parent = parent.parent) {
    if (parent is RenderOffstage && parent.offstage) {
      return false;
    }
  }
  return true;
}

/// A transparent boundary in Flutter's focus tree, never a Tab stop.
class _FocusAnchor extends FocusNode {
  _FocusAnchor(this.id) : super(canRequestFocus: false);

  final Object id;
  FocusNode? remembered;

  FocusNode? get entry {
    final eligible = traversalDescendants;
    final previous = remembered;
    if (previous != null &&
        eligible.contains(previous) &&
        _isOnstage(previous)) {
      return previous;
    }
    remembered = null;
    return eligible.where(_isOnstage).firstOrNull;
  }
}
