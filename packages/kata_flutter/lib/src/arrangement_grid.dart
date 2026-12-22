part of '../kata_flutter.dart';

/// The host draws a tile. Kata owns its position, gestures, keys and
/// semantics.
///
/// [grabbed] is true while the tile is picked up. Then [proposal] is where
/// it would land on drop, and the tile is drawn there. [focused] is true
/// while the tile itself has keyboard focus, so the host can draw a focus
/// indicator.
typedef ArrangementTileBuilder = Widget Function(
  BuildContext context,
  ArrangementTile tile, {
  required bool focused,
  required bool grabbed,
  required GridPlacement? proposal,
});

/// Spoken names for the arrangement actions a screen reader offers on each
/// tile. Pass translated labels to [KataArrangementGrid.labels].
///
/// Left and right are visual: in a right-to-left layout "Move left" still
/// moves the tile toward the left of the screen.
final class ArrangementActionLabels {
  /// English defaults.
  const ArrangementActionLabels({
    this.pickUp = 'Pick up',
    this.drop = 'Drop',
    this.cancel = 'Cancel move',
    this.moveLeft = 'Move left',
    this.moveRight = 'Move right',
    this.moveUp = 'Move up',
    this.moveDown = 'Move down',
    this.wider = 'Wider',
    this.narrower = 'Narrower',
    this.taller = 'Taller',
    this.shorter = 'Shorter',
  });

  /// Grabs the tile.
  final String pickUp;

  /// Commits the grabbed tile's proposal.
  final String drop;

  /// Returns the grabbed tile to its committed place.
  final String cancel;

  /// Moves one column to the left.
  final String moveLeft;

  /// Moves one column to the right.
  final String moveRight;

  /// Moves one row up.
  final String moveUp;

  /// Moves one row down.
  final String moveDown;

  /// Adds a column to the width.
  final String wider;

  /// Removes a column from the width.
  final String narrower;

  /// Adds a row to the height.
  final String taller;

  /// Removes a row from the height.
  final String shorter;
}

/// Lays out an [Arrangement]'s tiles on its column grid and turns keys,
/// touch and screen reader actions into arrangement intents.
///
/// Columns share the available width, separated by [gap]. Every row is
/// [rowHeight] tall, and the grid is as tall as its lowest tile or
/// proposal, so give it unbounded or tall enough height, for example in a
/// scroll view. Column zero is at the start edge, so the grid mirrors in a
/// right-to-left layout.
///
/// - **Keys.** Each enabled tile is a focus stop in reading order (row,
///   then column). Space or Enter on a focused tile grabs it; while a tile
///   is grabbed, arrows [Nudge] it, Shift and arrows [Resize] it, Space or
///   Enter drops and Escape cancels. Left and right follow the screen in a
///   right-to-left layout. Other keys reach ancestors.
/// - **Touch and pointer.** Long press grabs a tile. It then follows the
///   finger, while its proposal moves by whole cells and the other tiles
///   make room for it. Releasing drops it, and a pointer the system cancels
///   puts it back. A [KataArrangementResizeHandle] in a tile resizes it by
///   whole cells.
/// - **Screen readers.** Each tile is one semantics node, labelled by
///   [tileSemanticLabel]. While [editable] the tile content is excluded;
///   otherwise it is read and its controls can be used.
///   Custom actions move, resize, pick up, drop and cancel, or in a list only
///   move up and down, pick up, drop and cancel. While nothing is grabbed a
///   move or resize action is one step: it grabs, applies the step and
///   drops, so it lands as a single change.
///
/// In a scroll view, a drag near the edge scrolls the page under the
/// finger, and a step by key or screen reader action scrolls the tile into
/// view.
///
/// [ArrangementState.announcement] is announced for every accepted result
/// and every step refused at an edge, whichever input or agent caused it. A
/// drag is the exception: it says when it grabs and where it drops or goes
/// back, not each cell it crosses. A refused grab says nothing.
///
/// A grab made through this widget is cancelled when the widget unmounts or
/// [editable] turns off.
///
/// Tiles are drawn where [ArrangementState.preview] puts them and slide
/// there in [moveDuration], or jump when the platform asks for less motion.
///
/// The caller owns the controller. Tile content should be presentational
/// while [editable]; a long press inside it starts a drag.
class KataArrangementGrid extends StatefulWidget {
  /// Builds a grid for [controller].
  const KataArrangementGrid({
    super.key,
    required this.controller,
    required this.tileBuilder,
    required this.rowHeight,
    this.gap = 8,
    this.placeholderBuilder,
    this.moveDuration = const Duration(milliseconds: 200),
    this.moveCurve = Curves.easeOutCubic,
    this.tileSemanticLabel,
    this.tileSemanticActions,
    this.onActivate,
    this.labels = const ArrangementActionLabels(),
    this.editable = true,
    this.announce = true,
  }) : assert(rowHeight > 0 && rowHeight < double.infinity),
       assert(gap >= 0 && gap < double.infinity);

  /// The arrangement to show and change.
  final Arrangement controller;

  /// Draws each tile.
  final ArrangementTileBuilder tileBuilder;

  /// Draws where the tile under the finger will land. Nothing is drawn
  /// there by default.
  final Widget Function(BuildContext context, ArrangementTile tile)?
  placeholderBuilder;

  /// How long a tile takes to slide to a new place. Pass [Duration.zero]
  /// to jump.
  final Duration moveDuration;

  /// The easing of that slide.
  final Curve moveCurve;

  /// The height of one row in logical pixels, without the gap. Rows do not
  /// grow with their content, so scale it with the text, for example with
  /// `MediaQuery.textScalerOf(context).scale(56)`.
  final double rowHeight;

  /// The space between neighbouring columns and rows.
  final double gap;

  /// The spoken label of a tile. Defaults to [ArrangementTile.label]. Use
  /// it to add the tile's summary, since tile content is not read while
  /// [editable]. Otherwise the content speaks for itself: there is no
  /// default label, and one given here is read before the content.
  final String Function(BuildContext context, ArrangementTile tile)?
  tileSemanticLabel;

  /// Host actions for a tile's semantics node, such as Refresh or Remove,
  /// offered after the arrangement actions.
  final Map<CustomSemanticsAction, VoidCallback> Function(
    BuildContext context,
    ArrangementTile tile,
  )?
  tileSemanticActions;

  /// Opens or uses an enabled tile: a tap, Enter, or a screen reader's double
  /// tap. Space still grabs, and while a tile is grabbed Enter drops it.
  /// Works when not [editable] too, where Space also activates. Does nothing
  /// while a person holds a tile.
  final ValueChanged<ArrangementTile>? onActivate;

  /// Names of the arrangement actions. English by default.
  final ArrangementActionLabels labels;

  /// When false, tiles are laid out and focusable but keys, gestures and
  /// semantics actions do not change the arrangement, and a long press is
  /// left to the tile's content. Announcements of changes from elsewhere,
  /// such as an agent, still play.
  final bool editable;

  /// Whether to send [ArrangementState.announcement] to the platform's
  /// screen reader. Turn it off only when the host announces instead.
  final bool announce;

  @override
  State<KataArrangementGrid> createState() => _KataArrangementGridState();
}

// A finger on a tile or on its resize handle. Whole cells are counted from
// [start], so the distance a finger goes past an edge is never lost.
class _TileDrag extends _Drag {
  _TileDrag(
    super.id, {
    required super.pointer,
    required super.position,
    required this.resizes,
    required this.start,
    required this.rows,
  }) : origin = position;

  final bool resizes;
  final GridPlacement start;

  // Where the finger was on the grid, and how far it has moved since.
  final Offset origin;
  Offset get offset => position - origin;

  // How many rows the grid had.
  final int rows;
}

// Visual left, right, up and down as cell steps, before mirroring.
final _arrowSteps = <LogicalKeyboardKey, (int, int)>{
  LogicalKeyboardKey.arrowLeft: (-1, 0),
  LogicalKeyboardKey.arrowRight: (1, 0),
  LogicalKeyboardKey.arrowUp: (0, -1),
  LogicalKeyboardKey.arrowDown: (0, 1),
};

class _KataArrangementGridState extends State<KataArrangementGrid>
    with _GrabHost<KataArrangementGrid, _TileDrag> {
  late final _handle = _HandleRecognizer(debugOwner: this)
    ..onUpdate = ((details) {
      if (_isResizing) {
        moveDrag(details.globalPosition);
      }
    })
    ..onEnd = ((_) => _endResize(const Drop()))
    ..onPointerCancel = (() => _endResize(const Cancel()));

  // From the last layout: the width, the distance from one cell to the
  // next, and the number of rows.
  double _width = 0;
  Size _pitch = Size.zero;
  int _rows = 0;

  ArrangementState get _state => widget.controller.state;

  bool get _isList => _state.mode == ArrangementMode.list;

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  Arrangement controllerOf(KataArrangementGrid widget) => widget.controller;

  @override
  bool editableOf(KataArrangementGrid widget) => widget.editable;

  @override
  bool announceOf(KataArrangementGrid widget) => widget.announce;

  @override
  VoidCallback? activationOf(Item item) => switch (widget.onActivate) {
    final onActivate? => () => onActivate(item as ArrangementTile),
    null => null,
  };

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  // Cell steps that follow the screen: column zero is at the start edge.
  (int, int) _visual((int, int) step) {
    final (dx, dy) = step;
    return (_rtl ? -dx : dx, dy);
  }

  @override
  ArrangementIntent? stepFor(LogicalKeyboardKey key, {required bool shift}) {
    final arrow = _arrowSteps[key];
    if (arrow == null) {
      return null;
    }
    final (dx, dy) = _visual(arrow);
    return shift ? Resize(dw: dx, dh: dy) : Nudge(dx: dx, dy: dy);
  }

  // Where [placement] is drawn.
  Rect _rectOf(GridPlacement placement) {
    final start = placement.column * _pitch.width;
    final extent = placement.width * _pitch.width - widget.gap;
    return Rect.fromLTWH(
      _rtl ? _width - start - extent : start,
      placement.row * _pitch.height,
      extent,
      placement.height * _pitch.height - widget.gap,
    );
  }

  @override
  Rect? placeOf(String id) {
    for (final tile in _state.preview) {
      if (tile.id == id) {
        return _rectOf(tile.placement);
      }
    }
    return null;
  }

  // A grid has no last row, but further than a tile's height below the
  // others there is nothing to scroll to.
  @override
  Rect boundsOf(_TileDrag drag) => Rect.fromLTWH(
    0,
    0,
    _width,
    (drag.rows + (_isList ? 0 : drag.start.height)) * _pitch.height,
  );

  // The tile under a mouse that is down. A finger has no Escape key, and a
  // focus indicator would only distract it.
  FocusNode? _mouseFocus;

  void _startDrag(String id, Offset pointer, {bool resizes = false}) {
    if (pickUp(id)) {
      // Escape needs focus to cancel.
      _mouseFocus?.requestFocus();
      startDrag(
        _TileDrag(
          id,
          pointer: pointer,
          position: toLocal(pointer),
          resizes: resizes,
          start: _state.proposal!,
          rows: _rows,
        ),
      );
    }
  }

  // A gesture outlives its drag when a key or the host ends the grab first,
  // and what it reports then must not touch another drag.
  bool _isMoving(String id) => drag?.id == id && !_isResizing;

  bool get _isResizing => drag?.resizes ?? false;

  void _onLongPressMove(String id, Offset pointer) {
    if (_isMoving(id)) {
      moveDrag(pointer);
    }
  }

  void _endMove(String id, ArrangementIntent intent) {
    if (_isMoving(id)) {
      endDrag(intent);
    }
  }

  void _endResize(ArrangementIntent intent) {
    if (_isResizing) {
      endDrag(intent);
    }
  }

  // The grid and not the handle owns the recognizer, so a tile that is
  // rebuilt without its handle does not lose the drag. It follows one finger,
  // so a second one elsewhere is not its business.
  void _onHandleDown(String id, PointerDownEvent event) {
    final tile = _state.tiles.where((tile) => tile.id == id).firstOrNull;
    final resizable = !_isList && (tile?.enabled ?? false);
    if (widget.editable && resizable && drag == null) {
      _handle
        ..onStart = ((details) =>
            _startDrag(id, details.globalPosition, resizes: true))
        ..addPointer(event);
    }
  }

  // Moves or resizes by whole cells. Clamped to the grid, so a finger past
  // an edge holds the tile there instead of repeating the edge message.
  @override
  void followDrag(_TileDrag drag) {
    setState(() {});
    if (_pitch.width <= 0 || _pitch.height <= 0) {
      return;
    }
    final _TileDrag(:start, :offset) = drag;
    final (dx, dy) = _visual((
      (offset.dx / _pitch.width).round(),
      (offset.dy / _pitch.height).round(),
    ));

    final now = _state.proposal!;
    final ArrangementIntent step;
    if (drag.resizes) {
      final width = (start.width + dx).clamp(1, _state.columns - now.column);
      final height = math.max(1, start.height + dy);
      step = Resize(dw: width - now.width, dh: height - now.height);
    } else {
      final column = (start.column + dx).clamp(0, _state.columns - now.width);
      final row = _isList
          ? (start.row + dy).clamp(0, _state.tiles.length - 1)
          : math.max(0, start.row + dy);
      step = Nudge(dx: column - now.column, dy: row - now.row);
    }
    // Still in the same cell.
    if (step == const Nudge() || step == const Resize()) {
      return;
    }
    apply(step, Origin.pointer);
  }

  Map<CustomSemanticsAction, VoidCallback> _actionsFor(ArrangementTile tile) {
    final labels = widget.labels;
    final (left, _) = _visual((-1, 0));
    final id = tile.id;
    return actionsFor(
      tile,
      steps: {
        if (!_isList) ...{
          labels.moveLeft: Nudge(dx: left, id: id),
          labels.moveRight: Nudge(dx: -left, id: id),
        },
        labels.moveUp: Nudge(dy: -1, id: id),
        labels.moveDown: Nudge(dy: 1, id: id),
        if (!_isList) ...{
          labels.wider: Resize(dw: 1, id: id),
          labels.narrower: Resize(dw: -1, id: id),
          labels.taller: Resize(dh: 1, id: id),
          labels.shorter: Resize(dh: -1, id: id),
        },
      },
      pickUp: labels.pickUp,
      drop: labels.drop,
      cancel: labels.cancel,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Reading order follows the committed layout, so a grabbed tile keeps
    // its turn while it travels.
    final ordered = [..._state.tiles]
      ..sort((a, b) {
        final pa = a.placement;
        final pb = b.placement;
        return pa.row != pb.row
            ? pa.row.compareTo(pb.row)
            : pa.column.compareTo(pb.column);
      });
    final landing = {
      for (final tile in _state.preview) tile.id: tile.placement,
    };
    final rows = landing.values.fold(
      0,
      (rows, placement) => math.max(rows, placement.bottom),
    );
    // A page that became shorter during a drag would scroll the tile away
    // from the finger.
    _rows = drag == null ? rows : math.max(rows, _rows);

    return LayoutBuilder(
      builder: (context, constraints) {
        assert(
          constraints.hasBoundedWidth,
          'KataArrangementGrid needs a bounded width.',
        );
        final gap = widget.gap;
        final columns = _state.columns;
        _width = constraints.maxWidth;
        final cell = math.max(0, (_width - gap * (columns - 1)) / columns);
        final pitch = Size(cell + gap, widget.rowHeight + gap);
        // Tiles slide when the layout changes, not when the screen does.
        final duration =
            pitch != _pitch ||
                (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
            ? Duration.zero
            : widget.moveDuration;
        _pitch = pitch;

        return _GrabGroup(
          width: _width,
          height: math.max(0, _rows * pitch.height - gap),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Stack(
              clipBehavior: Clip.none,
              children: _buildTiles(context, ordered, landing, duration),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildTiles(
    BuildContext context,
    List<ArrangementTile> ordered,
    Map<String, GridPlacement> landing,
    Duration duration,
  ) {
    final ArrangementState(:grabbed, :proposal) = _state;
    final placeholder = widget.placeholderBuilder;
    final children = <Widget>[];
    Widget? lifted;
    for (final (turn, tile) in ordered.indexed) {
      final id = tile.id;
      final target = _rectOf(landing[id]!);
      final carried = _carriedRect(id);
      final positioned = AnimatedPositioned.fromRect(
        key: ValueKey(id),
        rect: carried ?? target,
        duration: carried == null ? duration : Duration.zero,
        curve: widget.moveCurve,
        child: _buildTile(context, tile, turn, id == grabbed ? proposal : null),
      );
      if (id != grabbed) {
        children.add(positioned);
        continue;
      }
      // The grabbed tile is drawn last, above the others.
      lifted = positioned;
      if (placeholder != null && carried != null) {
        children.insert(
          0,
          Positioned.fromRect(
            key: ValueKey(('placeholder', id)),
            rect: target,
            child: ExcludeSemantics(child: placeholder(context, tile)),
          ),
        );
      }
    }
    return [...children, ?lifted];
  }

  // Where the finger has carried the tile, at the size it has now. Null for
  // a tile that is not being moved by a finger.
  Rect? _carriedRect(String id) {
    final proposal = _state.proposal;
    if (!_isMoving(id) || proposal == null) {
      return null;
    }
    final _TileDrag(:start, :offset) = drag!;
    return _rectOf(
      GridPlacement(
        column: start.column,
        row: start.row,
        width: proposal.width,
        height: proposal.height,
      ),
    ).shift(offset);
  }

  Widget _buildTile(
    BuildContext context,
    ArrangementTile tile,
    int turn,
    GridPlacement? proposal,
  ) {
    final id = tile.id;
    final movable = widget.editable && tile.enabled;
    return _GrabItem(
      host: this,
      item: tile,
      turn: turn,
      label:
          widget.tileSemanticLabel?.call(context, tile) ??
          (widget.editable ? tile.label : null),
      actions: {
        ..._actionsFor(tile),
        ...?widget.tileSemanticActions?.call(context, tile),
      },
      builder: (context, focus) => _ArrangementTileScope(
        grid: this,
        id: id,
        // The recognizer says nothing when the system cancels a pointer
        // after the long press began.
        child: Listener(
          onPointerDown: (event) => _mouseFocus =
              event.kind == PointerDeviceKind.mouse ? focus : null,
          onPointerCancel: (_) => _endMove(id, const Cancel()),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onLongPressStart: movable
                ? (details) => _startDrag(id, details.globalPosition)
                : null,
            onLongPressMoveUpdate: movable
                ? (details) => _onLongPressMove(id, details.globalPosition)
                : null,
            onLongPressEnd: movable ? (_) => _endMove(id, const Drop()) : null,
            child: widget.tileBuilder(
              context,
              tile,
              focused: focus.hasPrimaryFocus,
              grabbed: proposal != null,
              proposal: proposal,
            ),
          ),
        ),
      ),
    );
  }
}

/// Claims a pointer as soon as it touches a resize handle, which has no
/// other meaning, before a scroll view or the tile's long press can.
class _HandleRecognizer extends PanGestureRecognizer {
  _HandleRecognizer({super.debugOwner}) : super(supportedDevices: _dragDevices);

  // The superclass reports a cancelled pointer as a normal end.
  VoidCallback? onPointerCancel;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) {
      onPointerCancel?.call();
    }
    super.handleEvent(event);
  }
}

// Lets a resize handle find its tile and grid.
class _ArrangementTileScope extends InheritedWidget {
  const _ArrangementTileScope({
    required this.grid,
    required this.id,
    required super.child,
  });

  final _KataArrangementGridState grid;
  final String id;

  @override
  bool updateShouldNotify(_ArrangementTileScope oldWidget) =>
      grid != oldWidget.grid || id != oldWidget.id;
}

/// A corner a finger or pointer drags to resize its tile by whole cells.
///
/// Place it inside a tile built by [KataArrangementGrid.tileBuilder], and
/// show it while the app is in its edit mode. Do not wait for the tile to
/// be grabbed: a long press ends in a drop, so a handle shown only then is
/// gone before the same finger can reach it.
///
/// Touching the handle grabs the tile, and never scrolls the page or moves
/// the tile. Dragging resizes the proposal from the top corner at the start
/// edge, and releasing drops, so one drag is one change. A pointer the
/// system cancels restores the size. The handle does nothing in a list, on
/// a disabled tile, and while the grid is not editable. It is hidden from
/// screen readers, which resize with the tile's actions instead.
class KataArrangementResizeHandle extends StatelessWidget {
  /// Wraps [child], the visible handle.
  const KataArrangementResizeHandle({super.key, required this.child});

  /// What the handle looks like. Give it a comfortable touch size.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_ArrangementTileScope>();
    assert(
      scope != null,
      'KataArrangementResizeHandle must be inside a KataArrangementGrid tile.',
    );
    return ExcludeSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => scope!.grid._onHandleDown(scope.id, event),
        child: child,
      ),
    );
  }
}
