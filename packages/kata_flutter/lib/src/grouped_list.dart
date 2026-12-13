part of '../kata_flutter.dart';

/// A single keyboard stop for a collection of nested, perpendicular lists.
///
/// Give the collection bounded dimensions. [groupExtent] includes the heading
/// and spacing supplied by [groupBuilder]. [itemExtent] includes card spacing.
/// The host owns [cursor] and paints each card without adding focus handlers.
class KataGroupedList extends StatefulWidget {
  const KataGroupedList({
    super.key,
    required this.cursor,
    required this.groupExtent,
    required this.itemExtent,
    required this.itemBuilder,
    required this.onActivate,
    this.groupBuilder,
    this.groupAxis = Axis.vertical,
    this.autofocus = false,
    this.focusNode,
  }) : assert(groupExtent > 0 && groupExtent < double.infinity),
       assert(itemExtent > 0 && itemExtent < double.infinity);

  final GroupedCursor cursor;

  /// Horizontal groups form columns with vertical lists of items.
  /// Vertical groups form rows with horizontal lists of items.
  final Axis groupAxis;
  final double groupExtent;
  final double itemExtent;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<GroupedLocation> onActivate;

  /// Place the supplied list once, with bounded dimensions.
  final Widget Function(BuildContext, ChoiceGroup, Widget items)? groupBuilder;
  final Widget Function(
    BuildContext,
    ChoiceGroup,
    Choice, {
    required bool active,
  })
  itemBuilder;

  @override
  State<KataGroupedList> createState() => _KataGroupedListState();
}

class _KataGroupedListState extends State<KataGroupedList> {
  final _defaultFocus = FocusNode(debugLabel: 'KataGroupedList');
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;
  late StreamSubscription<void> _subscription;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = widget.cursor.changes.listen((_) => _refresh());
  }

  // A blocked arrow must also reveal a cursor hidden by a manual scroll.
  void _refresh() => setState(() => _revision++);

  @override
  void didUpdateWidget(KataGroupedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cursor != widget.cursor) {
      _subscription.cancel();
      _revision++;
      _listen();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _defaultFocus.dispose();
    super.dispose();
  }

  void _move(Axis axis, int delta) {
    final cursor = widget.cursor;
    final before = cursor.active;
    if (axis == widget.groupAxis) {
      cursor.moveGroup(delta);
    } else {
      cursor.moveItem(delta);
    }
    if (cursor.active == before) {
      _refresh();
    }
  }

  void _open() {
    final location = widget.cursor.active;
    if (location != null) {
      widget.onActivate(location);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cursor = widget.cursor;
    final active = _focus.hasFocus ? cursor.active : null;
    final forward = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _move(Axis.vertical, -1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _move(Axis.vertical, 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _move(Axis.horizontal, -forward),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _move(Axis.horizontal, forward),
        for (final key in const [
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ])
          SingleActivator(key, includeRepeats: false): _open,
      },
      child: ExcludeFocus(
        excluding: cursor.active == null,
        child: Focus.withExternalFocusNode(
          focusNode: _focus,
          autofocus: widget.autofocus,
          includeSemantics: false,
          onFocusChange: (_) => _refresh(),
          child: _IndexedViewport(
            axis: widget.groupAxis,
            extent: widget.groupExtent,
            index: active == null ? null : cursor.indexOf(active.groupId),
            revision: _revision,
            count: cursor.groups.length,
            indexOf: cursor.indexOf,
            builder: (context, index) =>
                _buildGroup(context, cursor.groups[index], active),
          ),
        ),
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    ChoiceGroup group,
    GroupedLocation? active,
  ) {
    final items = _IndexedViewport(
      axis: flipAxis(widget.groupAxis),
      extent: widget.itemExtent,
      index: active != null && active.groupId == group.id
          ? group.indexOf(active.itemId)
          : null,
      revision: _revision,
      count: group.items.length,
      indexOf: group.indexOf,
      builder: (context, index) =>
          _buildCard(context, group, group.items[index], active),
    );
    return KeyedSubtree(
      key: ValueKey(group.id),
      child: widget.groupBuilder?.call(context, group, items) ?? items,
    );
  }

  Widget _buildCard(
    BuildContext context,
    ChoiceGroup group,
    Choice item,
    GroupedLocation? active,
  ) {
    final location = (groupId: group.id, itemId: item.id);
    final focused = active == location;
    final cursor = widget.cursor;
    final snapshot = cursor.groups;

    void activate() {
      // Old semantic actions may arrive after a replacement reused both IDs.
      if (!mounted ||
          widget.cursor != cursor ||
          !identical(snapshot, cursor.groups)) {
        return;
      }
      _focus.requestFocus();
      cursor.highlight(location);
      _open();
    }

    return Semantics(
      key: ValueKey(item.id),
      container: true,
      excludeSemantics: true,
      label: '${group.label}, ${item.label}',
      button: true,
      enabled: item.enabled,
      focusable: item.enabled,
      focused: focused,
      onTap: item.enabled ? activate : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: item.enabled ? activate : null,
        child: widget.itemBuilder(context, group, item, active: focused),
      ),
    );
  }
}
