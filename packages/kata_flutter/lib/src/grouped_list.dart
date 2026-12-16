part of '../kata_flutter.dart';

/// A single keyboard stop for a collection of nested, perpendicular lists.
///
/// Home and End move to the first and last enabled choice in the current
/// group. Enter, keypad Enter, Space and Select activate the current choice
/// once per press, even before it mounts. Page Up and Page Down move by
/// whole groups in reading order unless [pageAxis] selects the item axis.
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
    this.itemHint,
    this.groupAxis = Axis.vertical,
    this.pageAxis,
    this.autofocus = false,
    this.focusNode,
  }) : assert(groupExtent > 0 && groupExtent < double.infinity),
       assert(itemExtent > 0 && itemExtent < double.infinity);

  final GroupedCursor cursor;

  /// Horizontal groups form columns with vertical lists of items.
  /// Vertical groups form rows with horizontal lists of items.
  final Axis groupAxis;

  /// Direction of Page Up and Page Down. Defaults to [groupAxis].
  ///
  /// Set the perpendicular axis to page within the active group. Each page
  /// spans the whole cards that fit after the group heading, at least one.
  /// Before a new group mounts, the last active viewport supplies the size.
  final Axis? pageAxis;

  final double groupExtent;
  final double itemExtent;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Called for the current choice. Replacing a [ChoiceGroup] or the [cursor]
  /// cancels pending taps on its cards, even when the IDs are reused.
  final ValueChanged<GroupedLocation> onActivate;

  /// A localized description of what activating an enabled card will do.
  /// The card label already names the group and choice.
  final String? Function(BuildContext, ChoiceGroup, Choice)? itemHint;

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

class _KataGroupedListState extends State<KataGroupedList>
    with _Inspected<KataGroupedList> {
  @override
  GroupedCursor controllerOf(KataGroupedList widget) => widget.cursor;

  @override
  int watch(InteractionInspector inspector) =>
      inspector.watchGrouped(widget.cursor, readFocus: () => _focus.hasFocus);

  final _defaultFocus = FocusNode(debugLabel: 'KataGroupedList');
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;
  late StreamSubscription<void> _subscription;
  int _revision = 0;
  int _itemPageSize = 1;

  bool get _pagesItems => widget.pageAxis == flipAxis(widget.groupAxis);

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = widget.cursor.transitions.listen((_) => _refresh());
  }

  // A key can reveal an evicted card even when the cursor stays put.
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
      cursor.apply(MoveGroup(by: delta));
    } else {
      cursor.apply(MoveActive(by: delta));
    }
    if (cursor.active == before) {
      _refresh();
    }
  }

  void _page(int direction) {
    final cursor = widget.cursor;
    final before = cursor.active;
    if (_pagesItems) {
      cursor.apply(
        MoveActive(by: direction * _itemPageSize, countDisabled: true),
      );
    } else {
      final count = _pageSize(context, widget.groupAxis, widget.groupExtent);
      cursor.apply(MoveGroup(by: direction * count, countEmpty: true));
    }
    if (cursor.active == before) {
      _refresh();
    }
  }

  void _moveToEdge(int direction) {
    final cursor = widget.cursor;
    final current = cursor.active;
    if (current == null) {
      return;
    }

    // An earlier arrow can change groups before the next build.
    final group = cursor.groups[cursor.indexOf(current.groupId)!];
    _move(flipAxis(widget.groupAxis), direction * group.items.length);
  }

  void _activateCurrent() {
    final location = widget.cursor.active;
    if (location != null) {
      _refresh();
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
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _page(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _page(1),
        const SingleActivator(LogicalKeyboardKey.home): () => _moveToEdge(-1),
        const SingleActivator(LogicalKeyboardKey.end): () => _moveToEdge(1),
        for (final key in _activationKeys)
          SingleActivator(key, includeRepeats: false): _activateCurrent,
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
    final list = _pagesItems ? _measurePage(group, items) : items;
    return KeyedSubtree(
      key: ValueKey(group.id),
      child: widget.groupBuilder?.call(context, group, list) ?? list,
    );
  }

  Widget _measurePage(ChoiceGroup group, Widget items) {
    // Measure inside the host's group builder so headings and padding are
    // excluded. Keep this size for key bursts before the next group mounts.
    return LayoutBuilder(
      builder: (_, constraints) {
        if (widget.cursor.active?.groupId == group.id) {
          final available = widget.groupAxis == Axis.horizontal
              ? constraints.maxHeight
              : constraints.maxWidth;
          _itemPageSize = _wholeSlots(available, widget.itemExtent);
        }
        return items;
      },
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

    void focusCard({bool activate = false}) {
      // Old semantic actions may arrive after a replacement reused both IDs.
      if (!mounted ||
          widget.cursor != cursor ||
          !identical(snapshot, cursor.groups)) {
        return;
      }
      if (!activate && !_focus.canRequestFocus) {
        return;
      }
      _focus.requestFocus();
      final outcome = cursor.apply(
        HighlightChoice(groupId: location.groupId, itemId: location.itemId),
      );
      if (outcome == ResultCode.unchanged) {
        _refresh();
      }
      if (activate) {
        widget.onActivate(location);
      }
    }

    void activate() => focusCard(activate: true);

    final canFocus = item.enabled && _focus.canRequestFocus;

    // The viewport follows item IDs through reorders. A new group or cursor
    // needs its own tap recognizer and semantic node, even if those IDs match.
    return KeyedSubtree(
      key: ValueKey(item.id),
      child: Semantics(
        key: ValueKey((cursor, group)),
        container: true,
        excludeSemantics: true,
        label: '${group.label}, ${item.label}',
        hint: item.enabled ? widget.itemHint?.call(context, group, item) : null,
        button: true,
        enabled: item.enabled,
        focusable: canFocus,
        focused: canFocus ? focused : null,
        // Match Flutter Focus. Browsing a card must never activate it.
        onFocus: canFocus && defaultTargetPlatform != TargetPlatform.iOS
            ? focusCard
            : null,
        onTap: item.enabled ? activate : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: item.enabled ? activate : null,
          child: widget.itemBuilder(context, group, item, active: focused),
        ),
      ),
    );
  }
}
