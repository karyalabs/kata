part of '../kata_flutter.dart';

/// One ordered stop in a [KataFocusRegion]. Keep [id] stable across rebuilds.
///
/// The child can be a focusable widget or a composite with its own traversal.
/// Entry uses its last focused descendant, falling back to the first eligible
/// descendant. Disabled groups stay visible but cannot receive focus.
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
    this.wrap = false,
  }) : groups = List.unmodifiable(groups);

  final List<KataFocusGroup> groups;
  final Widget Function(BuildContext, List<Widget>) builder;
  final Axis axis;

  /// Ask Flutter to enter the first available group when the region mounts.
  final bool autofocus;

  /// Continue from the opposite edge instead of stopping at the boundary.
  final bool wrap;

  @override
  State<KataFocusRegion> createState() => _KataFocusRegionState();
}

class _KataFocusRegionState extends State<KataFocusRegion> {
  final _anchors = <Object, _FocusAnchor>{};
  late KataFocusOrder<Object> _order;

  @override
  void initState() {
    super.initState();
    _updateGroups();
    FocusManager.instance.addListener(_rememberFocus);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final first = _available().stops.firstOrNull;
        final target = _anchors[first]?.entry;
        if (target != null) {
          FocusScope.of(context).autofocus(target);
        }
      });
    }
  }

  void _rememberFocus() {
    final current = FocusManager.instance.primaryFocus;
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
  }

  KataFocusOrder<Object> _available() => KataFocusOrder([
    for (final id in _order.stops)
      if (_anchors[id]?.entry != null) id,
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
      if (_anchors[source]?.entry != null) {
        return;
      }
      final destination = _available().restore(source, previous: previous);
      _anchors[destination]?.entry?.requestFocus();
    });
  }

  void _move(Object source, int delta) {
    final target = _available().move(source, delta, wrap: widget.wrap);
    if (target != source) {
      _anchors[target]?.entry?.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.axis == Axis.vertical;
    final reversed =
        !vertical && Directionality.of(context) == TextDirection.rtl;
    final next = vertical
        ? LogicalKeyboardKey.arrowDown
        : LogicalKeyboardKey.arrowRight;
    final previous = vertical
        ? LogicalKeyboardKey.arrowUp
        : LogicalKeyboardKey.arrowLeft;

    return widget.builder(context, [
      for (final group in widget.groups)
        CallbackShortcuts(
          key: ValueKey(group.id),
          bindings: {
            SingleActivator(next): () => _move(group.id, reversed ? -1 : 1),
            SingleActivator(previous): () => _move(group.id, reversed ? 1 : -1),
          },
          child: Focus(
            focusNode: _anchors[group.id],
            includeSemantics: false,
            descendantsAreFocusable: group.enabled,
            child: group.child,
          ),
        ),
    ]);
  }
}

/// A transparent boundary in Flutter's focus tree, never a Tab stop.
class _FocusAnchor extends FocusNode {
  _FocusAnchor(this.id) : super(canRequestFocus: false);

  final Object id;
  FocusNode? remembered;

  FocusNode? get entry {
    final eligible = traversalDescendants;
    if (!eligible.contains(remembered)) {
      remembered = null;
    }
    return remembered ?? eligible.firstOrNull;
  }
}
