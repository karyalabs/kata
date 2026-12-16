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

  final String id;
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
  final ValueChanged<SpatialDecision<String>>? onDecision;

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
  // Not a valid group ID, so it cannot collide with one.
  static const _rootId = '\u0000region';

  final _anchors = <String, _FocusAnchor>{};
  late final FocusGraph _graph;
  FocusNode? _expected;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    _updateGroups();
    _graph = FocusGraph(_tree(widget));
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
    final anchor = current?.ancestors
        .whereType<_FocusAnchor>()
        .where((ancestor) => _anchors[ancestor.id] == ancestor)
        .firstOrNull;
    anchor?.remembered = current;

    // Focus that arrives any other way than a region move starts afresh,
    // so a later reversal cannot retrace an old spatial path.
    if (current != _expected) {
      _expected = null;
      if (anchor == null) {
        _graph.apply(const Blur(), origin: Origin.keyboard);
      } else {
        _graph.apply(FocusOn(anchor.id), origin: Origin.keyboard);
      }
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberFocus);
    _graph.dispose();
    for (final anchor in _anchors.values) {
      anchor.dispose();
    }
    super.dispose();
  }

  void _updateGroups() {
    final ids = <String>{};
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
  }

  /// A one-level snapshot of the groups as Dart sees them. A group without
  /// a mounted, traversable descendant is disabled for this snapshot.
  FocusRegion _tree(KataFocusRegion config) {
    final children = [
      for (final group in config.groups)
        if (_anchors[group.id]?.entry case final entry?)
          FocusStop(
            group.id,
            enabled: group.enabled,
            bounds: config.spatial ? _screenBounds(entry) : null,
          )
        else
          FocusStop(group.id, enabled: false),
    ];
    if (config.spatial) {
      return FocusRegion.spatial(
        id: _rootId,
        bubbleAtEdge: config.bubbleAtEdge,
        children: children,
      );
    }
    return FocusRegion.linear(
      id: _rootId,
      axis: config.axis == Axis.vertical
          ? FocusAxis.vertical
          : FocusAxis.horizontal,
      wrap: config.wrap,
      bubbleAtEdge: config.bubbleAtEdge,
      children: children,
    );
  }

  void _sync(KataFocusRegion config) {
    _graph.replace(
      _tree(config),
      rightToLeft: Directionality.maybeOf(context) == TextDirection.rtl,
    );
  }

  FocusNode? _firstEntry() {
    _sync(widget);
    return _anchors[_graph.entryOf(_rootId)]?.entry;
  }

  bool _eligible(String id) {
    final node = _anchors[id]?.entry;
    return widget.spatial ? _screenBounds(node) != null : node != null;
  }

  @override
  void didUpdateWidget(KataFocusRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final source = oldWidget.groups
        .where((group) => group.enabled && _anchors[group.id]!.hasFocus)
        .firstOrNull
        ?.id;
    if (source != null) {
      // Record the old order while its groups are still mounted.
      _sync(oldWidget);
      if (_graph.focused != source) {
        _graph.apply(FocusOn(source));
      }
    }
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
      _sync(widget);
      final destination = _graph.focused;
      if (destination != null) {
        _requestEntry(_anchors[destination]?.entry);
      } else if (hidden) {
        current.unfocus();
      }
    });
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

  KeyEventResult _onKey(String id, KeyEvent event) {
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => FocusDirection.left,
      LogicalKeyboardKey.arrowRight => FocusDirection.right,
      LogicalKeyboardKey.arrowUp => FocusDirection.up,
      LogicalKeyboardKey.arrowDown => FocusDirection.down,
      _ => null,
    };
    if (direction == null) {
      return KeyEventResult.ignored;
    }
    final arrow = SingleActivator(event.logicalKey);
    if (!arrow.accepts(event, HardwareKeyboard.instance)) {
      return KeyEventResult.ignored;
    }

    _sync(widget);
    if (_graph.focused != id) {
      _graph.apply(FocusOn(id));
    }
    final move = _graph.move(direction, origin: Origin.keyboard);
    final target = _anchors[move.focused]?.entry;
    _expected = target;
    if (move.outcome == ResultCode.changed) {
      _requestEntry(target);
    }
    if (widget.spatial && move.decision != null) {
      widget.onDecision?.call(move.decision!);
    }

    // Let Flutter continue up the existing focus path. Re-dispatching would
    // give the child a second chance to act on the same physical key.
    return move.handled ? KeyEventResult.handled : KeyEventResult.ignored;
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

  final String id;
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
