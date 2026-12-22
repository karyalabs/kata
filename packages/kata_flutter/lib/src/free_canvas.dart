part of '../kata_flutter.dart';

/// The host draws an item at the size of its placement. Kata owns its
/// position, gestures, keys and semantics.
///
/// [focused] is true while the item itself has keyboard focus, so the host
/// can draw a focus indicator. [grabbed] is true while the item is picked
/// up; it is then drawn at its proposal.
typedef FreeItemBuilder = Widget Function(
  BuildContext context,
  FreeItem item, {
  required bool focused,
  required bool grabbed,
});

/// Spoken names for the actions a screen reader offers on each item. Pass
/// translated labels to [KataFreeCanvas.labels].
final class FreeCanvasActionLabels {
  /// English defaults.
  const FreeCanvasActionLabels({
    this.pickUp = 'Pick up',
    this.drop = 'Drop',
    this.cancel = 'Cancel move',
    this.moveLeft = 'Move left',
    this.moveRight = 'Move right',
    this.moveUp = 'Move up',
    this.moveDown = 'Move down',
    this.larger = 'Larger',
    this.smaller = 'Smaller',
  });

  /// Grabs the item.
  final String pickUp;

  /// Commits the grabbed item's proposal.
  final String drop;

  /// Returns the grabbed item to its committed place.
  final String cancel;

  /// Moves the item toward the left of the screen.
  final String moveLeft;

  /// Moves the item toward the right of the screen.
  final String moveRight;

  /// Moves the item up.
  final String moveUp;

  /// Moves the item down.
  final String moveDown;

  /// Scales the item up by a quarter.
  final String larger;

  /// Scales the item down, undoing [larger].
  final String smaller;
}

/// Shows a [FreeArrangement]'s items where they are placed, and turns
/// touch, keys and screen reader actions into its intents.
///
/// The canvas is as large as the arrangement, one logical pixel for each
/// unit, and items are painted in the arrangement's order. To show it at
/// another size, put it in a [FittedBox]; drags still follow the finger.
/// Positions are physical, so the canvas does not mirror in a right-to-left
/// layout.
///
/// - **Touch and pointer.** Long press, then drag, moves an item, so the
///   canvas can sit in a scroll view. With [immediateDrag] a drag moves it
///   at once. Two fingers on an item scale and move it without waiting. A
///   finger that goes past an edge finds the item again where it left it.
///   Lifting the last finger drops, and a pointer the system cancels puts
///   the item back.
/// - **Keys.** Each item is a focus stop in reading order: from the top,
///   then from the start edge. Space or Enter grabs the focused item. While
///   an item is grabbed, arrows move it by [keyStep], Shift and arrows by
///   one unit, plus and minus scale it by a tenth, Space or Enter drops and
///   Escape cancels. Other keys reach ancestors.
/// - **Screen readers.** Each item is one node, labelled by
///   [itemSemanticLabel], and its content is not read. Actions pick up,
///   move, scale, drop and cancel. While nothing is grabbed, a move or
///   scale action is a whole change: it grabs, moves and drops, and one
///   sentence says where the item landed.
///
/// [FreeArrangementState.announcement] is announced for every result and
/// every refusal, whichever input or agent caused it. A drag is the
/// exception: it says when it grabs and where it drops, not each move
/// between.
///
/// The caller owns the controller. Item content should be presentational
/// while [editable], since a long press inside it starts a drag.
class KataFreeCanvas extends StatefulWidget {
  /// Builds a canvas for [controller].
  const KataFreeCanvas({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.itemSemanticLabel,
    this.itemSemanticActions,
    this.labels = const FreeCanvasActionLabels(),
    this.keyStep = 8,
    this.actionStep = 40,
    this.immediateDrag = false,
    this.editable = true,
    this.announce = true,
  }) : assert(keyStep > 0 && keyStep < double.infinity),
       assert(actionStep > 0 && actionStep < double.infinity);

  /// The arrangement to show and change.
  final FreeArrangement controller;

  /// Draws each item.
  final FreeItemBuilder itemBuilder;

  /// The spoken label of an item. Defaults to [FreeItem.label]. Use it to
  /// add what the item shows, since item content is not read.
  final String Function(BuildContext context, FreeItem item)? itemSemanticLabel;

  /// Host actions for an item's semantics node, such as Remove, offered
  /// after the canvas's own.
  final Map<CustomSemanticsAction, VoidCallback> Function(
    BuildContext context,
    FreeItem item,
  )?
  itemSemanticActions;

  /// Names of the canvas's own actions. English by default.
  final FreeCanvasActionLabels labels;

  /// How far one arrow key moves the grabbed item, in canvas units.
  final double keyStep;

  /// How far one screen reader action moves an item, in canvas units.
  /// Larger than [keyStep], because each action takes several gestures.
  final double actionStep;

  /// Whether a drag moves an item at once instead of after a long press.
  /// A scroll view around the canvas then cannot be scrolled from an item.
  final bool immediateDrag;

  /// When false, items are laid out and focusable, but keys, gestures and
  /// screen reader actions do not change them. Changes from elsewhere, such
  /// as an agent, still show and are still announced.
  final bool editable;

  /// Whether to send [FreeArrangementState.announcement] to the platform's
  /// screen reader. Turn it off only when the host announces instead.
  final bool announce;

  @override
  State<KataFreeCanvas> createState() => _KataFreeCanvasState();
}

// The item under the fingers, where it was and where their middle was, on
// the canvas, when they last touched down or lifted.
typedef _FreeDrag = ({String id, FreePlacement placement, Offset focal});

final _growKeys = {
  LogicalKeyboardKey.add,
  LogicalKeyboardKey.numpadAdd,
  // The key that types a plus with Shift on many layouts.
  LogicalKeyboardKey.equal,
};

final _shrinkKeys = {
  LogicalKeyboardKey.minus,
  LogicalKeyboardKey.numpadSubtract,
};

class _KataFreeCanvasState extends State<KataFreeCanvas> {
  late StreamSubscription<
    Transition<FreeArrangementState, FreeArrangementIntent>
  >
  _subscription;
  _FreeDrag? _drag;

  // Set while a one-step action runs its grab, step and drop, so only the
  // outcome is spoken.
  bool _quiet = false;

  FreeArrangement get _controller => widget.controller;

  // An agent's grab does not count: a person can grab over it.
  String? get _heldByPerson {
    final state = _controller.state;
    return state.grabbedBy == Origin.agent ? null : state.grabbed;
  }

  @override
  void initState() {
    super.initState();
    _subscription = _controller.transitions.listen(_onTransition);
  }

  @override
  void didUpdateWidget(KataFreeCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final replaced = oldWidget.controller != widget.controller;
    if (replaced || !widget.editable) {
      _abandonDrag(oldWidget.controller);
    }
    if (replaced) {
      _subscription.cancel();
      _subscription = _controller.transitions.listen(_onTransition);
    }
  }

  @override
  void dispose() {
    _abandonDrag(_controller);
    _subscription.cancel();
    super.dispose();
  }

  // Cancels a drag this widget can no longer finish. Waits for the end of
  // the frame because other observers of the arrangement may rebuild.
  void _abandonDrag(FreeArrangement arrangement) {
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

  void _onTransition(
    Transition<FreeArrangementState, FreeArrangementIntent> event,
  ) {
    // A refusal at an edge writes a new state with a new announcement. The
    // same state means nothing happened that is worth saying.
    if (!mounted || identical(event.before, event.after)) {
      return;
    }
    setState(() {});
    if (_drag?.id != event.after.grabbed) {
      _drag = null;
    }
    if (_shouldAnnounce(event)) {
      _speak(event.after.announcement);
    }
  }

  bool _shouldAnnounce(
    Transition<FreeArrangementState, FreeArrangementIntent> event,
  ) => switch (event.intent) {
    _ when _quiet => false,
    // New host data speaks only when it takes away the grabbed item.
    null => event.before.announcement != event.after.announcement,
    // A drag moves on every frame. Its grab and drop say enough.
    MoveBy() || ScaleBy() => event.origin != Origin.pointer,
    Grab() || Drop() || Cancel() => true,
  };

  void _speak(String message) {
    if (widget.announce && mounted) {
      _announce(context, message);
    }
  }

  ResultCode _apply(FreeArrangementIntent intent, Origin origin) =>
      _controller.apply(intent, origin: origin);

  // Global positions go through the canvas and not the item, because the
  // item moves during the drag.
  Offset _onCanvas(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  // Runs when the fingers win the gesture, and again each time one of them
  // touches down or lifts, since that moves their middle.
  void _onDragStart(String id, FocusNode node, ScaleStartDetails details) {
    if (_drag?.id != id) {
      // Unchanged means a person already picked this item up with a key or
      // an action, and now takes it with a finger.
      final result = _apply(Grab(id), Origin.pointer);
      if (result != ResultCode.changed && result != ResultCode.unchanged) {
        return;
      }
      // Escape needs focus to cancel. A finger has no Escape key, and a focus
      // indicator would only distract it.
      if (details.kind == PointerDeviceKind.mouse) {
        node.requestFocus();
      }
    }
    _drag = (
      id: id,
      placement: _controller.state.proposal!,
      focal: _onCanvas(details.focalPoint),
    );
  }

  // Aims for where the fingers want the item, counted from the start, and
  // lets the arrangement stop it at the edges. The distance past an edge is
  // then never lost.
  void _onDragUpdate(String id, ScaleUpdateDetails details) {
    final drag = _drag;
    if (drag == null || drag.id != id) {
      return;
    }
    final (id: _, placement: start, :focal) = drag;

    final wanted = start.width * details.scale;
    final width = _controller.state.proposal!.width;
    if (wanted > 0 && wanted != width) {
      _apply(ScaleBy(wanted / width), Origin.pointer);
    }

    // The point between the fingers stays between them, so the center moves
    // away from it as the item grows. The item may have grown less than the
    // fingers asked for.
    final now = _controller.state.proposal!;
    final scale = now.width / start.width;
    final center =
        _onCanvas(details.focalPoint) +
        (Offset(start.centerX, start.centerY) - focal) * scale;
    final move = center - Offset(now.centerX, now.centerY);
    // Rounding must not turn a still finger into a move.
    if (move.distance > 1e-6) {
      _apply(MoveBy(dx: move.dx, dy: move.dy), Origin.pointer);
    }
  }

  void _endDrag(String id, FreeArrangementIntent intent) {
    if (_drag?.id == id) {
      _drag = null;
      _apply(intent, Origin.pointer);
    }
  }

  KeyEventResult _onKey(String id, FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (!widget.editable ||
        event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final held = _heldByPerson;
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // A control inside the item keeps its own keys.
      if (held == null && !node.hasPrimaryFocus) {
        return KeyEventResult.ignored;
      }
      // A key held down must not toggle between grab and drop.
      if (event is! KeyRepeatEvent) {
        _apply(held == null ? Grab(id) : const Drop(), Origin.keyboard);
      }
      return KeyEventResult.handled;
    }

    if (held == null) {
      return KeyEventResult.ignored;
    }
    final FreeArrangementIntent intent;
    if (key == LogicalKeyboardKey.escape) {
      intent = const Cancel();
    } else if (_growKeys.contains(key)) {
      intent = const ScaleBy(1.1);
    } else if (_shrinkKeys.contains(key)) {
      intent = const ScaleBy(1 / 1.1);
    } else if (_arrowSteps[key] case (final dx, final dy)) {
      final step = keyboard.isShiftPressed ? 1.0 : widget.keyStep;
      intent = MoveBy(dx: dx * step, dy: dy * step);
    } else {
      return KeyEventResult.ignored;
    }
    _apply(intent, Origin.keyboard);
    return KeyEventResult.handled;
  }

  // While nothing is grabbed, a step is a whole change, so a screen reader
  // user moves an item with one action and hears one sentence: where it
  // landed, or why it could not move.
  void _step(String id, FreeArrangementIntent step) {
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

  Map<CustomSemanticsAction, VoidCallback> _actionsFor(FreeItem item) {
    final id = item.id;
    final held = _heldByPerson;
    if (!widget.editable || !item.enabled || (held != null && held != id)) {
      return const {};
    }

    final labels = widget.labels;
    final distance = widget.actionStep;
    final steps = <String, FreeArrangementIntent>{
      labels.moveLeft: MoveBy(dx: -distance),
      labels.moveRight: MoveBy(dx: distance),
      labels.moveUp: MoveBy(dy: -distance),
      labels.moveDown: MoveBy(dy: distance),
      labels.larger: const ScaleBy(1.25),
      labels.smaller: const ScaleBy(1 / 1.25),
    };
    final grabs = <String, FreeArrangementIntent>{
      if (held == null)
        labels.pickUp: Grab(id)
      else ...{
        labels.drop: const Drop(),
        labels.cancel: const Cancel(),
      },
    };
    return {
      for (final MapEntry(key: label, value: step) in steps.entries)
        CustomSemanticsAction(label: label): () => _step(id, step),
      for (final MapEntry(key: label, value: intent) in grabs.entries)
        CustomSemanticsAction(label: label): () =>
            _apply(intent, Origin.accessibility),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Reading order follows the committed layout, so a grabbed item keeps
    // its turn while it travels.
    final reading = [...state.items]
      ..sort((a, b) {
        final pa = a.placement;
        final pb = b.placement;
        if (pa.y != pb.y) {
          return pa.y.compareTo(pb.y);
        }
        return rtl ? pb.right.compareTo(pa.right) : pa.x.compareTo(pb.x);
      });
    final turns = {for (final (turn, item) in reading.indexed) item.id: turn};

    return SizedBox(
      width: state.width,
      height: state.height,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final item in state.items)
              if (state.placementOf(item.id) case final placement?)
                Positioned(
                  key: ValueKey(item.id),
                  left: placement.x,
                  top: placement.y,
                  width: placement.width,
                  height: placement.height,
                  child: _FreeCanvasItem(
                    canvas: this,
                    item: item,
                    turn: turns[item.id]!.toDouble(),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// One item. It owns the focus node, and the canvas owns the rest.
class _FreeCanvasItem extends StatefulWidget {
  const _FreeCanvasItem({
    required this.canvas,
    required this.item,
    required this.turn,
  });

  final _KataFreeCanvasState canvas;
  final FreeItem item;

  // This item's place in the reading order.
  final double turn;

  @override
  State<_FreeCanvasItem> createState() => _FreeCanvasItemState();
}

class _FreeCanvasItemState extends State<_FreeCanvasItem> {
  final _focus = FocusNode(debugLabel: 'KataFreeCanvas item');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // None for an item nobody can drag, so touches on it reach a scroll view.
  Map<Type, GestureRecognizerFactory> _gestures() {
    final _FreeCanvasItem(:canvas, item: FreeItem(:id, :enabled)) = widget;
    if (!canvas.widget.editable || !enabled) {
      return const {};
    }
    return {
      _FreeDragRecognizer:
          GestureRecognizerFactoryWithHandlers<_FreeDragRecognizer>(
            () => _FreeDragRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..immediate = canvas.widget.immediateDrag
              ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
              ..onStart = ((details) =>
                  canvas._onDragStart(id, _focus, details))
              ..onUpdate = ((details) => canvas._onDragUpdate(id, details))
              ..onRelease = (() => canvas._endDrag(id, const Drop()))
              ..onCancel = (() => canvas._endDrag(id, const Cancel())),
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final _FreeCanvasItem(:canvas, :item, :turn) = widget;
    final KataFreeCanvas(
      :itemBuilder,
      :itemSemanticLabel,
      :itemSemanticActions,
    ) = canvas.widget;

    return FocusTraversalOrder(
      order: NumericFocusOrder(turn),
      child: Semantics(
        sortKey: OrdinalSortKey(turn),
        container: true,
        excludeSemantics: true,
        label: itemSemanticLabel?.call(context, item) ?? item.label,
        focusable: _focus.canRequestFocus,
        focused: _focus.hasFocus,
        onFocus: _focus.requestFocus,
        customSemanticsActions: {
          ...canvas._actionsFor(item),
          ...?itemSemanticActions?.call(context, item),
        },
        child: Focus(
          focusNode: _focus,
          includeSemantics: false,
          onKeyEvent: (node, event) => canvas._onKey(item.id, node, event),
          onFocusChange: (_) => setState(() {}),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: _gestures(),
            child: itemBuilder(
              context,
              item,
              focused: _focus.hasPrimaryFocus,
              grabbed: canvas._controller.state.grabbed == item.id,
            ),
          ),
        ),
      ),
    );
  }
}

/// Follows one finger after a long press, or two fingers at once.
///
/// [ScaleGestureRecognizer] starts as soon as one finger moves, which would
/// take the drag from a scroll view around the canvas. It also reports an
/// end whenever the number of fingers changes, and none when the last one
/// lifts without moving. This one decides itself when to start, and calls
/// [onRelease] or [onCancel] once when the gesture is over.
class _FreeDragRecognizer extends ScaleGestureRecognizer {
  _FreeDragRecognizer({super.debugOwner})
    : super(
        dragStartBehavior: DragStartBehavior.start,
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      );

  /// Whether one finger starts by moving instead of by holding still.
  bool immediate = false;

  VoidCallback? onRelease;
  VoidCallback? onCancel;

  Timer? _hold;
  Offset _down = Offset.zero;
  bool _started = false;

  // A pointer won before the gesture was ready to start, which happens when
  // no other recognizer wants it.
  int? _wonEarly;

  // Scrolling a page with a trackpad must not drag the item under it.
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) {
      onCancel?.call();
    }
    if (event is PointerMoveEvent && !_started) {
      final slop = computeHitSlop(event.kind, gestureSettings);
      if ((event.position - _down).distance > slop) {
        immediate ? _start() : _hold?.cancel();
      }
    }
    super.handleEvent(event);
    if (event is PointerDownEvent) {
      if (pointerCount > 1) {
        // Two fingers on one item can only mean a pinch.
        _start();
      } else {
        _down = event.position;
        _hold = immediate ? null : Timer(kLongPressTimeout, _start);
      }
    }
  }

  void _start() {
    _hold?.cancel();
    _started = true;
    super.resolve(GestureDisposition.accepted);
    if (_wonEarly case final pointer?) {
      super.acceptGesture(pointer);
    }
  }

  // The superclass asks to win once a finger has moved far enough.
  @override
  void resolve(GestureDisposition disposition) {
    if (_started || disposition == GestureDisposition.rejected) {
      super.resolve(disposition);
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (_started) {
      super.acceptGesture(pointer);
    } else {
      _wonEarly = pointer;
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    final started = _started;
    _reset();
    if (started) {
      onRelease?.call();
    }
  }

  void _reset() {
    _hold?.cancel();
    _started = false;
    _wonEarly = null;
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  @override
  String get debugDescription => 'free drag';
}
