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
/// - **Keys.** Each tile is a focus stop in reading order (row, then
///   column). Space or Enter on a focused tile grabs it; while a tile is
///   grabbed, arrows [Nudge] it, Shift and arrows [Resize] it, Space or
///   Enter drops and Escape cancels. Left and right follow the screen in a
///   right-to-left layout. Other keys reach ancestors.
/// - **Touch and pointer.** Long press grabs a tile. It then follows the
///   finger, while its proposal moves by whole cells and the other tiles
///   make room for it. Releasing drops it, and a pointer the system cancels
///   puts it back. A [KataArrangementResizeHandle] in a tile resizes it by
///   whole cells.
/// - **Screen readers.** Each tile is one semantics node, labelled by
///   [tileSemanticLabel], with the tile content excluded. Custom actions
///   pick up, move, resize, drop and cancel. While nothing is grabbed a
///   move or resize action is one step: it grabs, applies the step and
///   drops, so it lands as a single change. Every accepted result, and
///   every move refused at an edge, is announced with
///   [ArrangementState.announcement], whichever input or agent caused it.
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

  /// The height of one row in logical pixels, without the gap.
  final double rowHeight;

  /// The space between neighbouring columns and rows.
  final double gap;

  /// The spoken label of a tile. Defaults to [ArrangementTile.label]. Use
  /// it to add the tile's summary, since tile content is not read.
  final String Function(BuildContext context, ArrangementTile tile)?
  tileSemanticLabel;

  /// Host actions for a tile's semantics node, such as Refresh or Remove,
  /// offered after the arrangement actions.
  final Map<CustomSemanticsAction, VoidCallback> Function(
    BuildContext context,
    ArrangementTile tile,
  )?
  tileSemanticActions;

  /// Names of the arrangement actions. English by default.
  final ArrangementActionLabels labels;

  /// When false, tiles are laid out and focusable but keys, gestures and
  /// semantics actions do not change the arrangement. Announcements of
  /// changes from elsewhere, such as an agent, still play.
  final bool editable;

  /// Whether to send [ArrangementState.announcement] to the platform's
  /// screen reader. Turn it off only when the host announces instead.
  final bool announce;

  @override
  State<KataArrangementGrid> createState() => _KataArrangementGridState();
}

// A drag in progress: which tile, where it was when the drag started, and
// how far the finger has moved since.
typedef _Drag = ({String id, GridPlacement start, Offset offset});

// Visual left, right, up and down as cell steps, before mirroring.
final _arrowSteps = <LogicalKeyboardKey, (int, int)>{
  LogicalKeyboardKey.arrowLeft: (-1, 0),
  LogicalKeyboardKey.arrowRight: (1, 0),
  LogicalKeyboardKey.arrowUp: (0, -1),
  LogicalKeyboardKey.arrowDown: (0, 1),
};

class _KataArrangementGridState extends State<KataArrangementGrid> {
  final _focusNodes = <String, FocusNode>{};
  String? _focused;
  _Drag? _drag;
  late StreamSubscription<Transition<ArrangementState, ArrangementIntent>>
  _subscription;

  // Set while a one-step semantics action runs its grab, step and drop, so
  // only the outcome is spoken.
  bool _quiet = false;

  // Cell pitch from the last layout, for drags.
  Size _pitch = Size.zero;

  Arrangement get _controller => widget.controller;

  // An agent's grab does not count: a person can grab over it.
  String? get _heldByPerson {
    final state = _controller.state;
    return state.grabbedBy == Origin.agent ? null : state.grabbed;
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = _controller.transitions.listen(_onTransition);
  }

  @override
  void didUpdateWidget(KataArrangementGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final replaced = oldWidget.controller != widget.controller;
    if (replaced || !widget.editable) {
      _abandonDrag(oldWidget.controller);
    }
    if (replaced) {
      _subscription.cancel();
      _listen();
      _pruneFocusNodes();
    }
  }

  @override
  void dispose() {
    _abandonDrag(_controller);
    _subscription.cancel();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  // Cancels a drag this widget can no longer finish. Waits for the end of
  // the frame because other observers of the arrangement may rebuild.
  void _abandonDrag(Arrangement arrangement) {
    final id = _drag?.id;
    if (id == null) {
      return;
    }
    _drag = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!arrangement.isDisposed && arrangement.state.grabbed == id) {
        arrangement.apply(const Cancel(), origin: Origin.pointer);
      }
    });
  }

  void _onTransition(Transition<ArrangementState, ArrangementIntent> event) {
    final before = event.before;
    final after = event.after;
    if (!mounted) {
      return;
    }
    if (after.revision != before.revision ||
        after.announcement != before.announcement) {
      setState(() {});
    }
    if (event.intent == null && after.tiles != before.tiles) {
      _pruneFocusNodes();
    }
    if (_drag?.id case final id? when after.grabbed != id) {
      _drag = null;
    }

    if (_shouldAnnounce(event)) {
      _speak(after.announcement);
    }
  }

  // Accepted results speak. So does a move or resize refused at an edge,
  // which writes a new announcement without a new revision, even when the
  // words repeat. A host data change speaks only if it wrote new words,
  // for example when the grabbed tile disappears.
  bool _shouldAnnounce(Transition<ArrangementState, ArrangementIntent> event) {
    if (_quiet) {
      return false;
    }
    return switch (event.intent) {
      null => event.after.announcement != event.before.announcement,
      Nudge() || Resize() =>
        event.result == ResultCode.changed ||
            event.result == ResultCode.unchanged,
      _ => event.result == ResultCode.changed,
    };
  }

  void _speak(String message) {
    if (widget.announce && mounted) {
      _announce(context, message);
    }
  }

  // Focus nodes of removed tiles are disposed after the frame that
  // unmounts their Focus widgets.
  void _pruneFocusNodes() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final ids = {for (final tile in _controller.state.tiles) tile.id};
      _focusNodes.removeWhere((id, node) {
        if (ids.contains(id)) {
          return false;
        }
        node.dispose();
        return true;
      });
    });
  }

  FocusNode _focusNodeFor(String id) => _focusNodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'KataArrangementGrid tile $id'),
  );

  ResultCode _apply(ArrangementIntent intent, Origin origin) =>
      _controller.apply(intent, origin: origin);

  bool get _isList => _controller.state.mode == ArrangementMode.list;

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  // Cell steps that follow the screen: column zero is at the start edge.
  (int, int) _visual((int, int) step) {
    final (dx, dy) = step;
    return (_rtl ? -dx : dx, dy);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.editable || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final grabbed = _heldByPerson;
    final focused = _focused;
    final onTile =
        focused != null && (_focusNodes[focused]?.hasPrimaryFocus ?? false);

    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // A held key must not toggle between grab and drop.
      if (event is KeyRepeatEvent) {
        return grabbed != null || onTile
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (grabbed != null) {
        _apply(const Drop(), Origin.keyboard);
        return KeyEventResult.handled;
      }
      if (onTile) {
        _apply(Grab(focused), Origin.keyboard);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (grabbed == null) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      _apply(const Cancel(), Origin.keyboard);
      return KeyEventResult.handled;
    }
    final arrow = _arrowSteps[key];
    if (arrow == null) {
      return KeyEventResult.ignored;
    }
    final (dx, dy) = _visual(arrow);
    _apply(
      keyboard.isShiftPressed ? Resize(dw: dx, dh: dy) : Nudge(dx: dx, dy: dy),
      Origin.keyboard,
    );
    return KeyEventResult.handled;
  }

  void _onLongPressStart(String id) {
    if (!widget.editable) {
      return;
    }
    // Unchanged means a person already picked this tile up with a key or an
    // action, and now takes it with a finger.
    final result = _apply(Grab(id), Origin.pointer);
    if (result != ResultCode.changed && result != ResultCode.unchanged) {
      return;
    }
    _drag = (id: id, start: _controller.state.proposal!, offset: Offset.zero);
  }

  // Whole cells from the drag origin, clamped to the grid so a finger past
  // an edge holds the tile there instead of repeating the edge message.
  void _onLongPressMove(String id, Offset offset) {
    final drag = _drag;
    final proposal = _controller.state.proposal;
    if (drag == null || drag.id != id || proposal == null) {
      return;
    }
    setState(() => _drag = (id: id, start: drag.start, offset: offset));
    final (dx, dy) = _cellsIn(offset);
    final column = (drag.start.column + dx).clamp(
      0,
      _controller.state.columns - proposal.width,
    );
    final row = _isList
        ? (drag.start.row + dy).clamp(0, _controller.state.tiles.length - 1)
        : math.max(0, drag.start.row + dy);
    if (column == proposal.column && row == proposal.row) {
      return;
    }
    _apply(
      Nudge(dx: column - proposal.column, dy: row - proposal.row),
      Origin.pointer,
    );
  }

  void _endDrag(String id, ArrangementIntent intent) {
    if (_drag?.id == id) {
      setState(() => _drag = null);
      _apply(intent, Origin.pointer);
    }
  }

  // An offset in logical pixels as whole cells in grid direction.
  (int, int) _cellsIn(Offset offset) {
    if (_pitch.width <= 0 || _pitch.height <= 0) {
      return (0, 0);
    }
    return _visual((
      (offset.dx / _pitch.width).round(),
      (offset.dy / _pitch.height).round(),
    ));
  }

  // While nothing is grabbed, a step grabs, applies the step and drops or
  // cancels, so a screen reader user changes the layout in one action and
  // hears one sentence: where the tile landed, or why it could not move.
  void _step(String id, ArrangementIntent step) {
    if (_heldByPerson == id) {
      _apply(step, Origin.accessibility);
      return;
    }

    String message;
    _quiet = true;
    try {
      if (_apply(Grab(id), Origin.accessibility) != ResultCode.changed) {
        return;
      }
      final moved = _apply(step, Origin.accessibility) == ResultCode.changed;
      message = _controller.state.announcement;
      if (moved) {
        _apply(const Drop(), Origin.accessibility);
        message = _controller.state.announcement;
      } else {
        _apply(const Cancel(), Origin.accessibility);
      }
    } finally {
      _quiet = false;
    }
    _speak(message);
  }

  Map<CustomSemanticsAction, VoidCallback> _arrangementActions(
    ArrangementTile tile,
  ) {
    final grabbed = _heldByPerson;
    if (!widget.editable ||
        !tile.enabled ||
        (grabbed != null && grabbed != tile.id)) {
      return const {};
    }

    final labels = widget.labels;
    final id = tile.id;
    final (left, _) = _visual((-1, 0));
    final steps = <String, ArrangementIntent>{
      if (!_isList) ...{
        labels.moveLeft: Nudge(dx: left),
        labels.moveRight: Nudge(dx: -left),
      },
      labels.moveUp: const Nudge(dy: -1),
      labels.moveDown: const Nudge(dy: 1),
      if (!_isList) ...{
        labels.wider: const Resize(dw: 1),
        labels.narrower: const Resize(dw: -1),
        labels.taller: const Resize(dh: 1),
        labels.shorter: const Resize(dh: -1),
      },
    };
    return {
      if (grabbed == null)
        CustomSemanticsAction(label: labels.pickUp): () =>
            _apply(Grab(id), Origin.accessibility),
      for (final MapEntry(key: label, value: step) in steps.entries)
        CustomSemanticsAction(label: label): () => _step(id, step),
      if (grabbed == id) ...{
        CustomSemanticsAction(label: labels.drop): () =>
            _apply(const Drop(), Origin.accessibility),
        CustomSemanticsAction(label: labels.cancel): () =>
            _apply(const Cancel(), Origin.accessibility),
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final rtl = _rtl;
    // Reading order follows the committed layout, so a grabbed tile keeps
    // its turn while it travels.
    final ordered = [...state.tiles]
      ..sort((a, b) {
        final pa = a.placement;
        final pb = b.placement;
        return pa.row != pb.row
            ? pa.row.compareTo(pb.row)
            : pa.column.compareTo(pb.column);
      });
    final landing = {for (final tile in state.preview) tile.id: tile.placement};
    final rows = landing.values.fold(
      0,
      (rows, placement) => math.max(rows, placement.bottom),
    );

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          assert(
            constraints.hasBoundedWidth,
            'KataArrangementGrid needs a bounded width.',
          );
          final width = constraints.maxWidth;
          final columns = state.columns;
          final gap = widget.gap;
          final cell = math.max(0, (width - gap * (columns - 1)) / columns);
          final pitch = Size(cell + gap, widget.rowHeight + gap);
          // Tiles slide when the layout changes, not when the screen does.
          final duration =
              pitch != _pitch ||
                  (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
              ? Duration.zero
              : widget.moveDuration;
          _pitch = pitch;

          Rect rectOf(GridPlacement placement) {
            final start = placement.column * _pitch.width;
            final extent = placement.width * _pitch.width - gap;
            return Rect.fromLTWH(
              rtl ? width - start - extent : start,
              placement.row * _pitch.height,
              extent,
              placement.height * _pitch.height - gap,
            );
          }

          final drag = _drag;
          final children = <Widget>[];
          Widget? lifted;
          for (final (order, tile) in ordered.indexed) {
            final id = tile.id;
            final carried = drag?.id == id;
            final target = rectOf(landing[id]!);
            final positioned = AnimatedPositioned.fromRect(
              key: ValueKey(id),
              rect: carried ? rectOf(drag!.start).shift(drag.offset) : target,
              duration: carried ? Duration.zero : duration,
              curve: widget.moveCurve,
              child: _buildTile(
                context,
                tile,
                order,
                id == state.grabbed ? state.proposal : null,
              ),
            );
            if (id != state.grabbed) {
              children.add(positioned);
              continue;
            }
            // The grabbed tile is drawn last, above the others.
            lifted = positioned;
            final placeholder = widget.placeholderBuilder;
            if (placeholder != null && carried) {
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

          return SizedBox(
            width: width,
            height: math.max(0, rows * _pitch.height - gap),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Stack(
                clipBehavior: Clip.none,
                children: [...children, ?lifted],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTile(
    BuildContext context,
    ArrangementTile tile,
    int order,
    GridPlacement? proposal,
  ) {
    final id = tile.id;
    final node = _focusNodeFor(id);
    final focused = _focused == id && node.hasPrimaryFocus;
    return FocusTraversalOrder(
      order: NumericFocusOrder(order.toDouble()),
      child: Semantics(
        sortKey: OrdinalSortKey(order.toDouble()),
        container: true,
        excludeSemantics: true,
        label: widget.tileSemanticLabel?.call(context, tile) ?? tile.label,
        focusable: node.canRequestFocus,
        focused: node.hasFocus,
        onFocus: node.requestFocus,
        customSemanticsActions: {
          ..._arrangementActions(tile),
          ...?widget.tileSemanticActions?.call(context, tile),
        },
        child: Focus(
          focusNode: node,
          includeSemantics: false,
          onFocusChange: (hasFocus) => setState(() {
            if (hasFocus) {
              _focused = id;
            } else if (_focused == id) {
              _focused = null;
            }
          }),
          child: _ArrangementTileScope(
            grid: this,
            id: id,
            // The recognizer says nothing when the system cancels a pointer
            // after the long press began.
            child: Listener(
              onPointerCancel: (_) => _endDrag(id, const Cancel()),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (_) => _onLongPressStart(id),
                onLongPressMoveUpdate: (details) =>
                    _onLongPressMove(id, details.offsetFromOrigin),
                onLongPressEnd: (_) => _endDrag(id, const Drop()),
                child: widget.tileBuilder(
                  context,
                  tile,
                  focused: focused,
                  grabbed: proposal != null,
                  proposal: proposal,
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
/// Place it inside a tile built by [KataArrangementGrid.tileBuilder],
/// usually only while the tile is grabbed. Dragging grabs the tile if
/// nothing is grabbed, resizes its proposal from the top-left corner and
/// drops on release, so one drag is one change. The handle is hidden from
/// screen readers, which resize with the tile's actions instead.
class KataArrangementResizeHandle extends StatefulWidget {
  /// Wraps [child], the visible handle.
  const KataArrangementResizeHandle({super.key, required this.child});

  /// What the handle looks like. Give it a comfortable touch size.
  final Widget child;

  @override
  State<KataArrangementResizeHandle> createState() =>
      _KataArrangementResizeHandleState();
}

class _KataArrangementResizeHandleState
    extends State<KataArrangementResizeHandle> {
  // The proposal and pointer position when the drag began.
  GridPlacement? _start;
  Offset _origin = Offset.zero;

  _ArrangementTileScope get _scope {
    final scope = context
        .getInheritedWidgetOfExactType<_ArrangementTileScope>();
    assert(
      scope != null,
      'KataArrangementResizeHandle must be inside a KataArrangementGrid tile.',
    );
    return scope!;
  }

  void _onStart() {
    final scope = _scope;
    final grid = scope.grid;
    final controller = grid._controller;
    if (!grid.widget.editable) {
      return;
    }
    if (grid._heldByPerson == null) {
      grid._apply(Grab(scope.id), Origin.pointer);
    }
    _start = controller.state.grabbed == scope.id
        ? controller.state.proposal
        : null;
  }

  // Clamped like a move drag, so a finger past the edge holds the size.
  void _onUpdate(Offset offset) {
    final start = _start;
    final grid = _scope.grid;
    final proposal = grid._controller.state.proposal;
    if (start == null || proposal == null) {
      return;
    }
    final (dw, dh) = grid._cellsIn(offset);
    final width = (start.width + dw).clamp(
      1,
      grid._controller.state.columns - proposal.column,
    );
    final height = math.max(1, start.height + dh);
    if (width == proposal.width && height == proposal.height) {
      return;
    }
    grid._apply(
      Resize(dw: width - proposal.width, dh: height - proposal.height),
      Origin.pointer,
    );
  }

  void _onEnd(ArrangementIntent intent) {
    if (_start == null) {
      return;
    }
    _start = null;
    final scope = _scope;
    if (scope.grid._controller.state.grabbed == scope.id) {
      scope.grid._apply(intent, Origin.pointer);
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (details) {
        _origin = details.globalPosition;
        _onStart();
      },
      onPanUpdate: (details) => _onUpdate(details.globalPosition - _origin),
      onPanEnd: (_) => _onEnd(const Drop()),
      onPanCancel: () => _onEnd(const Cancel()),
      child: widget.child,
    ),
  );
}
