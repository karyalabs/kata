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
///   Lifting the last finger drops. A pointer the system cancels puts the
///   item back, and nothing more happens until every finger has lifted.
/// - **Keys.** Each enabled item is a focus stop in reading order: from the top,
///   then from the start edge. Space or Enter grabs the focused item. While
///   an item is grabbed, arrows move it by [keyStep], Shift and arrows by
///   one unit, plus and minus scale it by a tenth, Space or Enter drops and
///   Escape cancels. Other keys reach ancestors.
/// - **Screen readers.** Each item is one node, labelled by
///   [itemSemanticLabel]. While [editable] its content is not read; otherwise
///   it is read and its controls can be used. Actions pick up,
///   move, scale, drop and cancel. While nothing is grabbed, a move or
///   scale action is a whole change: it grabs, moves and drops, and one
///   sentence says where the item landed.
///
/// In a scroll view, a drag near the edge scrolls the page under the
/// finger, and a step by key or screen reader action scrolls the item into
/// view.
///
/// [FreeArrangementState.announcement] is announced for every accepted
/// result and every step refused at an edge or a size limit, whichever
/// input or agent caused it. A drag is the exception: it says when it grabs
/// and where it drops or goes back, not each move between. A refused grab
/// says nothing.
///
/// A grab made through this widget is cancelled when the widget unmounts or
/// [editable] turns off.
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
    this.onActivate,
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
  /// add what the item shows, since item content is not read while
  /// [editable]. Otherwise the content speaks for itself: there is no default
  /// label, and one given here is read before the content.
  final String Function(BuildContext context, FreeItem item)? itemSemanticLabel;

  /// Host actions for an item's semantics node, such as Remove, offered
  /// after the canvas's own.
  final Map<CustomSemanticsAction, VoidCallback> Function(
    BuildContext context,
    FreeItem item,
  )?
  itemSemanticActions;

  /// Opens or uses an enabled item: a tap, Enter, or a screen reader's double
  /// tap. Space still grabs, and while an item is grabbed Enter drops it.
  /// Works when not [editable] too, where Space also activates. Does nothing
  /// while a person holds an item.
  final ValueChanged<FreeItem>? onActivate;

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

// Fingers on an item. [placement] and [focal], the middle of the fingers on
// the canvas, are from when a finger last touched down or lifted. [scale] is
// how much further apart the fingers are since.
class _FreeDrag extends _Drag {
  _FreeDrag(
    super.id, {
    required super.pointer,
    required super.position,
    required this.placement,
  }) : focal = position;

  final FreePlacement placement;
  final Offset focal;
  double scale = 1;
}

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

class _KataFreeCanvasState extends State<KataFreeCanvas>
    with _GrabHost<KataFreeCanvas, _FreeDrag> {
  FreeArrangementState get _state => widget.controller.state;

  @override
  FreeArrangement controllerOf(KataFreeCanvas widget) => widget.controller;

  @override
  bool editableOf(KataFreeCanvas widget) => widget.editable;

  @override
  bool announceOf(KataFreeCanvas widget) => widget.announce;

  @override
  VoidCallback? activationOf(Item item) => switch (widget.onActivate) {
    final onActivate? => () => onActivate(item as FreeItem),
    null => null,
  };

  @override
  FreeArrangementIntent? stepFor(
    LogicalKeyboardKey key, {
    required bool shift,
  }) {
    if (_growKeys.contains(key)) {
      return const ScaleBy(1.1);
    }
    if (_shrinkKeys.contains(key)) {
      return const ScaleBy(1 / 1.1);
    }
    if (_arrowSteps[key] case (final dx, final dy)) {
      final step = shift ? 1.0 : widget.keyStep;
      return MoveBy(dx: dx * step, dy: dy * step);
    }
    return null;
  }

  @override
  Rect? placeOf(String id) => switch (_state.placementOf(id)) {
    FreePlacement(:final x, :final y, :final width, :final height) =>
      Rect.fromLTWH(x, y, width, height),
    null => null,
  };

  @override
  Rect boundsOf(_FreeDrag drag) =>
      Rect.fromLTWH(0, 0, _state.width, _state.height);

  void _onPickUp(String id, FocusNode focus, ScaleStartDetails details) {
    if (!pickUp(id)) {
      return;
    }
    // Escape needs focus to cancel. A finger has no Escape key, and a focus
    // indicator would only distract it.
    if (details.kind == PointerDeviceKind.mouse) {
      focus.requestFocus();
    }
    _hold(id, details.focalPoint);
  }

  // Another finger moves the middle of the fingers, so the drag counts on
  // from here.
  void _onRegrip(String id, ScaleStartDetails details) {
    if (drag?.id == id) {
      _hold(id, details.focalPoint);
    }
  }

  void _hold(String id, Offset pointer) => startDrag(
    _FreeDrag(
      id,
      pointer: pointer,
      position: toLocal(pointer),
      placement: _state.proposal!,
    ),
  );

  void _onDragUpdate(String id, ScaleUpdateDetails details) {
    if (drag case final drag? when drag.id == id) {
      drag.scale = details.scale;
      moveDrag(details.focalPoint);
    }
  }

  // Aims for where the fingers want the item, counted from the start, and
  // lets the arrangement stop it at the edges. The distance past an edge is
  // then never lost.
  @override
  void followDrag(_FreeDrag drag) {
    final _FreeDrag(placement: start, :focal, :scale, :position) = drag;

    final wanted = start.width * scale;
    final width = _state.proposal!.width;
    if (wanted > 0 && wanted != width) {
      apply(ScaleBy(wanted / width), Origin.pointer);
    }

    // The point between the fingers stays between them, so the center moves
    // away from it as the item grows. The item may have grown less than the
    // fingers asked for.
    final growth = _state.proposal!.width / start.width;
    final center =
        position + (Offset(start.centerX, start.centerY) - focal) * growth;
    apply(MoveTo(center.dx, center.dy), Origin.pointer);
  }

  void _endGesture(String id, FreeArrangementIntent intent) {
    if (drag?.id == id) {
      endDrag(intent);
    }
  }

  Map<CustomSemanticsAction, VoidCallback> _actionsFor(FreeItem item) {
    final labels = widget.labels;
    final distance = widget.actionStep;
    final id = item.id;
    return actionsFor(
      item,
      steps: {
        labels.moveLeft: MoveBy(dx: -distance, id: id),
        labels.moveRight: MoveBy(dx: distance, id: id),
        labels.moveUp: MoveBy(dy: -distance, id: id),
        labels.moveDown: MoveBy(dy: distance, id: id),
        labels.larger: ScaleBy(1.25, id: id),
        labels.smaller: ScaleBy(1 / 1.25, id: id),
      },
      pickUp: labels.pickUp,
      drop: labels.drop,
      cancel: labels.cancel,
    );
  }

  // None for an item nobody can drag, so touches on it reach a scroll view.
  Map<Type, GestureRecognizerFactory> _gesturesFor(
    FreeItem item,
    FocusNode focus,
  ) {
    if (!widget.editable || !item.enabled) {
      return const {};
    }
    final id = item.id;
    return {
      _FreeDragRecognizer:
          GestureRecognizerFactoryWithHandlers<_FreeDragRecognizer>(
            () => _FreeDragRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..immediate = widget.immediateDrag
              ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
              ..onPickUp = ((details) => _onPickUp(id, focus, details))
              ..onRegrip = ((details) => _onRegrip(id, details))
              ..onUpdate = ((details) => _onDragUpdate(id, details))
              ..onRelease = (() => _endGesture(id, const Drop()))
              ..onCancel = (() => _endGesture(id, const Cancel())),
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Reading order follows the committed layout, so a grabbed item keeps
    // its turn while it travels.
    final reading = [..._state.items]
      ..sort((a, b) {
        final pa = a.placement;
        final pb = b.placement;
        if (pa.y != pb.y) {
          return pa.y.compareTo(pb.y);
        }
        return rtl ? pb.right.compareTo(pa.right) : pa.x.compareTo(pb.x);
      });
    final turns = {for (final (turn, item) in reading.indexed) item.id: turn};

    return _GrabGroup(
      width: _state.width,
      height: _state.height,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final item in _state.items)
              Positioned.fromRect(
                key: ValueKey(item.id),
                rect: placeOf(item.id)!,
                child: _buildItem(context, item, turns[item.id]!),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, FreeItem item, int turn) => _GrabItem(
    host: this,
    item: item,
    turn: turn,
    label:
        widget.itemSemanticLabel?.call(context, item) ??
        (widget.editable ? item.label : null),
    actions: {
      ..._actionsFor(item),
      ...?widget.itemSemanticActions?.call(context, item),
    },
    builder: (context, focus) => RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: _gesturesFor(item, focus),
      child: widget.itemBuilder(
        context,
        item,
        focused: focus.hasPrimaryFocus,
        grabbed: _state.grabbed == item.id,
      ),
    ),
  );
}

/// Follows one finger after a long press, or two fingers at once.
///
/// [ScaleGestureRecognizer] starts as soon as one finger moves, which would
/// take the drag from a scroll view around the canvas. It also reports an
/// end whenever the number of fingers changes, and none when the last one
/// lifts without moving. This one decides itself when to start. It calls
/// [onPickUp] once for a gesture and [onRegrip] when the fingers change
/// after that, so a drag that was cancelled stays cancelled until the last
/// finger lifts. [onRelease] or [onCancel] says that the gesture is over.
class _FreeDragRecognizer extends ScaleGestureRecognizer {
  _FreeDragRecognizer({super.debugOwner})
    : super(
        dragStartBehavior: DragStartBehavior.start,
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      ) {
    onStart = (details) {
      final first = !_pickedUp;
      _pickedUp = true;
      (first ? onPickUp : onRegrip)?.call(details);
    };
  }

  /// Whether one finger starts by moving instead of by holding still.
  bool immediate = false;

  GestureScaleStartCallback? onPickUp;
  GestureScaleStartCallback? onRegrip;
  VoidCallback? onRelease;
  VoidCallback? onCancel;

  Timer? _hold;
  Offset _down = Offset.zero;
  bool _started = false;
  bool _pickedUp = false;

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
      final slop = immediate
          ? computeHitSlop(event.kind, gestureSettings)
          // A hand holding a mouse still moves more than a mouse's slop.
          : math.max(kTouchSlop, computeHitSlop(event.kind, gestureSettings));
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
    _pickedUp = false;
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
