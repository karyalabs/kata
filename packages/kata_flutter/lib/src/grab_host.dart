part of '../kata_flutter.dart';

/// Who holds what, read the same way from both arrangements' states.
({String? id, Origin? by, String announcement}) _grabIn(Object? state) =>
    switch (state) {
      ArrangementState(:final grabbed, :final grabbedBy, :final announcement) ||
      FreeArrangementState(
        :final grabbed,
        :final grabbedBy,
        :final announcement,
      ) => (id: grabbed, by: grabbedBy, announcement: announcement),
      _ => throw ArgumentError.value(state, 'state', 'Expected an arrangement'),
    };

/// A drag in progress. Each host adds where its item started.
class _Drag {
  _Drag(this.id, {required this.pointer, required this.position});

  final String id;

  /// Where the pointer is on the screen.
  Offset pointer;

  /// Where the pointer is in the host's coordinates.
  Offset position;
}

/// What [KataArrangementGrid] and [KataFreeCanvas] have in common: a person
/// picks up one item with a finger, a key or a screen reader action, moves
/// it, and drops or cancels.
///
/// Every input goes through [apply], so one set of rules decides what is
/// announced, when the page scrolls, and that a grab ends when this widget
/// can no longer finish it.
mixin _GrabHost<W extends StatefulWidget, D extends _Drag> on State<W> {
  Interaction<Object?, KataIntent> controllerOf(W widget);
  bool editableOf(W widget);
  bool announceOf(W widget);

  /// What a tap on [item] does, or null.
  VoidCallback? activationOf(Item item);

  /// The change [key] makes to the held item, or null for other keys.
  KataIntent? stepFor(LogicalKeyboardKey key, {required bool shift});

  /// Where [id] is or will be drawn, in this widget's coordinates.
  Rect? placeOf(String id);

  /// The area [drag] can move in, in this widget's coordinates.
  Rect boundsOf(D drag);

  /// Aims for [drag]'s position.
  void followDrag(D drag);

  /// The drag in progress. Only one item is held at a time, so a second
  /// finger elsewhere starts nothing.
  D? drag;
  _EdgeScroll? _edgeScroll;

  // The item a person holds through this widget, by any input.
  String? _held;

  // Set while a key that is held down repeats its step.
  bool _repeating = false;

  String? _toReveal;

  late StreamSubscription<Transition<Object?, KataIntent>> _subscription;

  Interaction<Object?, KataIntent> get _controller => controllerOf(widget);

  RenderBox get _box => context.findRenderObject()! as RenderBox;

  /// Positions go through this widget and not the item, because the item
  /// moves during the drag, and not the screen, because an ancestor may
  /// scale or scroll this widget.
  Offset toLocal(Offset global) => _box.globalToLocal(global);

  /// An agent's grab does not count: a person can grab over it.
  String? get heldByPerson {
    final (:id, :by, announcement: _) = _grabIn(_controller.state);
    return by == Origin.agent ? null : id;
  }

  @override
  void initState() {
    super.initState();
    _subscription = _controller.transitions.listen(_onTransition);
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    final replaced = controllerOf(oldWidget) != _controller;
    if (replaced || !editableOf(widget)) {
      _abandon(controllerOf(oldWidget));
    }
    if (replaced) {
      _subscription.cancel();
      _subscription = _controller.transitions.listen(_onTransition);
    }
  }

  // A new place in the tree has other scrollables. The next move finds them.
  @override
  void deactivate() {
    _edgeScroll?.stop();
    _edgeScroll = null;
    super.deactivate();
  }

  @override
  void dispose() {
    _abandon(_controller);
    _subscription.cancel();
    super.dispose();
  }

  // Cancels a grab this widget can no longer finish. Waits for the end of
  // the frame because other observers of the controller may rebuild.
  void _abandon(Interaction<Object?, KataIntent> controller) {
    _stopDrag();
    final id = _held;
    _held = null;
    if (id == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (controller.isDisposed) {
        return;
      }
      final grab = _grabIn(controller.state);
      if (grab.id == id && grab.by != Origin.agent) {
        controller.apply(const Cancel(), origin: grab.by!);
      }
    });
  }

  void _onTransition(Transition<Object?, KataIntent> event) {
    // A refusal at an edge writes a new state with a new announcement. The
    // same state means nothing happened that is worth saying.
    if (!mounted || identical(event.before, event.after)) {
      return;
    }
    setState(() {});
    final (id: grabbed, by: _, :announcement) = _grabIn(event.after);
    if (_held != grabbed) {
      _held = null;
    }
    if (drag?.id != grabbed) {
      _stopDrag();
    }
    if (_shouldAnnounce(event)) {
      _speak(announcement);
    }
  }

  bool _shouldAnnounce(Transition<Object?, KataIntent> event) {
    final newWords =
        _grabIn(event.before).announcement != _grabIn(event.after).announcement;
    return switch (event.intent) {
      // New host data speaks only when it takes away the grabbed item.
      null => newWords,
      Grab() || Drop() || Cancel() => true,
      // A drag moves many times a second. Its grab and drop say enough.
      // A button that moves an item in one step holds nothing.
      _ when event.origin == Origin.pointer => _grabIn(event.after).id == null,
      // A key held down at an edge says once that it is there.
      _ => newWords || !_repeating,
    };
  }

  void _speak(String message) {
    if (announceOf(widget) && mounted) {
      _announce(context, message);
    }
  }

  /// Sends a person's [intent]. It is [about] the held item unless it names
  /// another.
  ResultCode apply(KataIntent intent, Origin origin, {String? about}) {
    final before = _grabIn(_controller.state).id;
    final result = _controller.apply(intent, origin: origin);
    if (result != ResultCode.changed && result != ResultCode.unchanged) {
      return result;
    }

    _held = heldByPerson;
    final item = about ?? _held ?? before;
    // A finger is already where it wants the item.
    if (origin != Origin.pointer && item != null) {
      _reveal(item);
    }
    return result;
  }

  // Waits for layout, since a step can make this widget taller.
  void _reveal(String id) {
    if (_toReveal == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final place = mounted ? placeOf(_toReveal!) : null;
        _toReveal = null;
        if (place == null) {
          return;
        }
        final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        _box.showOnScreen(
          rect: place,
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      });
    }
    _toReveal = id;
  }

  /// Grabs [id] for a finger. Taking over what a person already picked up
  /// with a key or an action counts too.
  bool pickUp(String id) {
    if (drag != null) {
      return false;
    }
    final result = apply(Grab(id), Origin.pointer);
    return result == ResultCode.changed || result == ResultCode.unchanged;
  }

  void startDrag(D drag) {
    this.drag = drag;
    _watchScrolling();
  }

  _EdgeScroll _watchScrolling() =>
      _edgeScroll ??= _EdgeScroll(context, onScroll: _onScroll);

  void moveDrag(Offset pointer) {
    if (drag case final drag?) {
      drag.pointer = pointer;
      _follow(drag, toLocal(pointer));
    }
  }

  /// Ends the drag with a [Drop] or a [Cancel].
  void endDrag(KataIntent intent) {
    _stopDrag();
    apply(intent, Origin.pointer);
  }

  void _stopDrag() {
    drag = null;
    _edgeScroll?.stop();
    _edgeScroll = null;
  }

  void _follow(D drag, Offset position) {
    drag.position = position;
    followDrag(drag);
    // Following can end the drag, when an observer takes the item away.
    if (this.drag == drag) {
      _watchScrolling().update(drag.pointer, _onScreen(_box, boundsOf(drag)));
    }
  }

  // The finger stays while the page moves under it. Until the next layout a
  // sliver list has not moved its children, so the distance is counted here
  // and measured again after the frame.
  void _onScroll(Offset distance) {
    if (drag case final drag?) {
      final moved = toLocal(drag.pointer + distance) - toLocal(drag.pointer);
      _follow(drag, drag.position + moved);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (drag case final drag? when mounted) {
        moveDrag(drag.pointer);
      }
    });
  }

  KeyEventResult onKey(Item item, FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final repeats = event is KeyRepeatEvent;
    final held = heldByPerson;
    final editable = editableOf(widget);
    if (_activationKeys.contains(key)) {
      final activate = activationOf(item);
      final opens =
          held == null &&
          activate != null &&
          (key != LogicalKeyboardKey.space || !editable);
      // A control inside the item keeps its own keys.
      if ((held == null && !node.hasPrimaryFocus) || (!editable && !opens)) {
        return KeyEventResult.ignored;
      }
      // A key held down must not toggle between grab and drop.
      if (!repeats) {
        opens
            ? activate()
            : apply(
                held == null ? Grab(item.id) : const Drop(),
                Origin.keyboard,
              );
      }
      return KeyEventResult.handled;
    }
    if (!editable) {
      return KeyEventResult.ignored;
    }
    // An Escape held down after it cancelled must not also close a dialog.
    if (key == LogicalKeyboardKey.escape && repeats) {
      return KeyEventResult.handled;
    }

    if (held == null) {
      return KeyEventResult.ignored;
    }
    final intent = key == LogicalKeyboardKey.escape
        ? const Cancel()
        : stepFor(key, shift: keyboard.isShiftPressed);
    if (intent == null) {
      return KeyEventResult.ignored;
    }
    _repeating = repeats;
    apply(intent, Origin.keyboard);
    _repeating = false;
    return KeyEventResult.handled;
  }

  /// The screen reader actions for [item]: each of [steps] by its label,
  /// then pick up, or drop and cancel. None while another item is held.
  ///
  /// The steps name their item. While nothing is grabbed, a step is then a
  /// whole change: a screen reader user moves an item with one action and
  /// hears one sentence, where it landed or why it could not move.
  Map<CustomSemanticsAction, VoidCallback> actionsFor(
    Item item, {
    required Map<String, KataIntent> steps,
    required String pickUp,
    required String drop,
    required String cancel,
  }) {
    final id = item.id;
    final held = heldByPerson;
    if (!editableOf(widget) || !item.enabled || (held != null && held != id)) {
      return const {};
    }

    final intents = <String, KataIntent>{
      ...steps,
      if (held == null) pickUp: Grab(id),
      if (held != null) ...{drop: const Drop(), cancel: const Cancel()},
    };
    return {
      for (final MapEntry(key: label, value: intent) in intents.entries)
        CustomSemanticsAction(label: label): () =>
            apply(intent, Origin.accessibility, about: id),
    };
  }
}

/// A [_GrabHost]'s area. Its items have an order of their own, so without a
/// node around them a screen reader would mix them with what is beside it.
class _GrabGroup extends StatelessWidget {
  const _GrabGroup({
    required this.width,
    required this.height,
    required this.child,
  });

  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: SizedBox(width: width, height: height, child: child),
  );
}

/// One item of a [_GrabHost]: a focus stop and a semantics node. Its content
/// is not read while the host is editable. A disabled item is neither
/// focusable nor movable.
class _GrabItem extends StatefulWidget {
  const _GrabItem({
    required this.host,
    required this.item,
    required this.turn,
    required this.label,
    required this.actions,
    required this.builder,
  });

  final _GrabHost<StatefulWidget, _Drag> host;
  final Item item;

  /// This item's place in the reading order.
  final int turn;

  /// Null when the content says it all.
  final String? label;
  final Map<CustomSemanticsAction, VoidCallback> actions;
  final Widget Function(BuildContext context, FocusNode focus) builder;

  @override
  State<_GrabItem> createState() => _GrabItemState();
}

class _GrabItemState extends State<_GrabItem> {
  final _focus = FocusNode(debugLabel: 'Kata item');

  @override
  void initState() {
    super.initState();
    _focus.canRequestFocus = widget.item.enabled;
  }

  @override
  void didUpdateWidget(_GrabItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    _focus.canRequestFocus = widget.item.enabled;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _GrabItem(:host, :item, :label, :actions) = widget;
    final turn = widget.turn.toDouble();
    final canFocus = _focus.canRequestFocus;
    final editable = host.editableOf(host.widget);
    // A tap must not open something behind an item that is held.
    final activate = item.enabled && host.heldByPerson == null
        ? host.activationOf(item)
        : null;
    return FocusTraversalOrder(
      order: NumericFocusOrder(turn),
      child: Semantics(
        sortKey: OrdinalSortKey(turn),
        container: true,
        excludeSemantics: editable,
        button: activate == null ? null : true,
        onTap: activate,
        label: label,
        enabled: item.enabled,
        focusable: canFocus,
        // Controls inside report their own focus when they are read.
        focused: canFocus
            ? (editable ? _focus.hasFocus : _focus.hasPrimaryFocus)
            : null,
        onFocus: canFocus ? _focus.requestFocus : null,
        customSemanticsActions: actions,
        child: Focus(
          focusNode: _focus,
          includeSemantics: false,
          onKeyEvent: (node, event) => host.onKey(item, node, event),
          onFocusChange: (_) => setState(() {}),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: activate,
            child: widget.builder(context, _focus),
          ),
        ),
      ),
    );
  }
}
