part of '../kata_flutter.dart';

/// The host draws the control. Kata owns its gestures, keys and semantics.
///
/// [value] is what to show now: the proposal during a drag, and the
/// committed value otherwise. Use [LevelItem.fractionOf] to draw it.
/// [focused] is true while the control has keyboard focus, so the host can
/// draw a focus indicator. [grabbed] is true while a finger drags this
/// control, or an agent holds the value.
typedef LevelBuilder = Widget Function(
  BuildContext context,
  LevelItem item,
  double value, {
  required bool focused,
  required bool grabbed,
});

/// One adjustable value from a [Level]: a slider, a fader, a dial or any
/// shape that fills. The host draws it with [builder].
///
/// - **Touch and pointer.** Dragging along [axis] grabs the value and moves
///   it from where it was, so the value never jumps to the finger. Moving
///   by the control's own length spans the whole range. Up increases, and so
///   does moving toward the end of the reading direction. Releasing commits
///   one change. A pointer the system cancels restores the value. A level
///   holds one item at a time, so while a finger drags another of its items,
///   a second finger's drag commits each step as it goes.
/// - **Keys.** Arrows step by one, with left and right mirrored in a
///   right-to-left layout. Page Up and Page Down step by five, Home and End
///   go to the ends, and Escape cancels a drag. Keys pressed with a modifier
///   reach ancestors.
/// - **Screen readers.** The control is one slider node that increases and
///   decreases by one step. Its value is worded by [Level.textFor], and the
///   content is not read.
///
/// The screen reader reads the new value itself after its own steps and
/// after keys. [LevelState.announcement] is sent only for what it would
/// miss: where a drag ended, a step refused at an end and changes an agent
/// makes. Changes from app code, such as a running timer, are not
/// announced.
///
/// A drag is cancelled when the widget unmounts or [editable] turns off.
///
/// The caller owns the controller. Several controls can share one [Level],
/// one for each item. Builds an empty box while the level has no item with
/// this [id].
class KataLevelControl extends StatefulWidget {
  /// Builds a control for the item [id] of [controller].
  const KataLevelControl({
    super.key,
    required this.controller,
    required this.id,
    required this.builder,
    this.axis = Axis.vertical,
    this.itemSemanticLabel,
    this.itemSemanticActions,
    this.tapToSet = false,
    this.focusNode,
    this.autofocus = false,
    this.editable = true,
    this.announce = true,
  });

  /// The level that holds the value.
  final Level controller;

  /// Which of the level's items to show and change.
  final String id;

  /// Draws the control.
  final LevelBuilder builder;

  /// The direction a drag changes the value in.
  final Axis axis;

  /// The spoken label of the control. Defaults to [LevelItem.label]. The
  /// value is read after it.
  final String Function(BuildContext context, LevelItem item)?
  itemSemanticLabel;

  /// Host actions for the control's semantics node, such as Reset.
  final Map<CustomSemanticsAction, VoidCallback> Function(
    BuildContext context,
    LevelItem item,
  )?
  itemSemanticActions;

  /// Whether a tap sets the value at that point along [axis]. Off by
  /// default, so a stray touch changes nothing.
  final bool tapToSet;

  /// A focus node the caller owns, to move focus here from elsewhere.
  final FocusNode? focusNode;

  /// Whether to take focus when nothing else in the scope has it.
  final bool autofocus;

  /// When false, the control is laid out, focusable and read, but keys,
  /// gestures and screen reader steps do not change the value. Changes from
  /// elsewhere, such as an agent, still show and are still announced.
  final bool editable;

  /// Whether to send announcements to the platform's screen reader. Turn it
  /// off when the host announces instead, or on all but one of several
  /// controls that show the same item.
  final bool announce;

  @override
  State<KataLevelControl> createState() => _KataLevelControlState();
}

// Scrolling a page with a trackpad must not change the value under it.
final _dragDevices = {...PointerDeviceKind.values}
  ..remove(PointerDeviceKind.trackpad);

class _KataLevelControlState extends State<KataLevelControl> {
  final _defaultFocus = FocusNode(debugLabel: 'KataLevelControl');
  bool _focused = false;
  late StreamSubscription<Transition<LevelState, LevelIntent>> _subscription;

  // The value when the drag began, or null when this control is not being
  // dragged, and how far the pointer has moved toward a higher value since.
  double? _dragStart;
  double _travel = 0;

  // What a step of this drag said, when another item holds the grab. No drop
  // will then say where the drag ended.
  String? _lastWords;

  Level get _level => widget.controller;
  LevelItem? get _item => _level.state[widget.id];
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  void initState() {
    super.initState();
    _subscription = _level.transitions.listen(_onTransition);
  }

  @override
  void didUpdateWidget(KataLevelControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new axis replaces the drag recognizer, which then never ends.
    if (oldWidget.controller != widget.controller ||
        oldWidget.id != widget.id ||
        oldWidget.axis != widget.axis ||
        !widget.editable) {
      _abandonDrag(oldWidget);
    }
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      _subscription = _level.transitions.listen(_onTransition);
    }
  }

  @override
  void dispose() {
    _abandonDrag(widget);
    _subscription.cancel();
    _defaultFocus.dispose();
    super.dispose();
  }

  // Cancels a drag this widget can no longer finish. Waits for the end of
  // the frame because other observers of the level may rebuild.
  void _abandonDrag(KataLevelControl dragged) {
    final start = _dragStart;
    if (start == null) {
      return;
    }
    _dragStart = null;

    final KataLevelControl(controller: level, :id) = dragged;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!level.isDisposed) {
        _restore(level, id, start, Origin.pointer);
      }
    });
  }

  // Undoes a drag, which holds the grab or, as a second finger, has set the
  // value directly.
  static void _restore(Level level, String id, double start, Origin origin) {
    level.apply(
      level.state.grabbed == id ? const Cancel() : SetLevel(id, start),
      origin: origin,
    );
  }

  void _onTransition(Transition<LevelState, LevelIntent> event) {
    if (!mounted || identical(event.before, event.after)) {
      return;
    }
    setState(() {});

    final id = widget.id;
    // The end of an agent's grab does not stop a finger: a second finger's
    // value may be what ended it.
    final before = event.before;
    final lost =
        before.grabbed == id &&
        before.grabbedBy != Origin.agent &&
        event.after.grabbed != id;
    if (lost || !(_item?.enabled ?? false)) {
      _dragStart = null;
    }
    if (event.intent case SetLevel(id: final set)
        when set == id && _dragStart != null && event.after.grabbed != id) {
      _lastWords = event.after.announcement;
    }
    if (_shouldAnnounce(event)) {
      _speak(event.after.announcement);
    }
  }

  // A screen reader reads a slider's new value itself after its own
  // increase or decrease, and when keys change the slider that has focus.
  // Announcing those too would say the value twice. A step refused at an
  // end leaves the value as it was, so nothing is read and the reason must
  // be announced.
  //
  // A drag changes the value every frame, so it speaks once, where it ends.
  // A tap is a drag that ends at once. An agent acts while the person may
  // be anywhere, so all it does speaks. The app changes values for reasons
  // of its own, such as a timer that ticks every second, and stays silent,
  // except when it takes away the item a person holds.
  bool _shouldAnnounce(Transition<LevelState, LevelIntent> event) {
    final intent = event.intent;
    final concerns = switch (intent) {
      Grab(:final id) || SetLevel(:final id) || StepLevel(:final id) => id,
      Drop() || Cancel() || null => event.before.grabbed,
    };
    if (concerns != widget.id) {
      return false;
    }

    return switch (event.origin) {
      Origin.agent => true,
      Origin.accessibility ||
      Origin.keyboard => event.result == ResultCode.unchanged,
      Origin.pointer =>
        intent is Drop ||
            intent is Cancel ||
            ((intent is SetLevel || intent is StepLevel) && _dragStart == null),
      Origin.app => intent == null && event.after.grabbed == null,
    };
  }

  void _speak(String message) {
    if (widget.announce) {
      _announce(context, message);
    }
  }

  ResultCode _apply(LevelIntent intent, Origin origin) =>
      _level.apply(intent, origin: origin);

  void _onDragStart(DragStartDetails details) {
    // The grab is denied while another finger holds another item. This drag
    // then sets its values directly, so two faders can move together.
    final result = _apply(Grab(widget.id), Origin.pointer);
    if (result == ResultCode.unknown || result == ResultCode.disabled) {
      return;
    }
    setState(() {
      _dragStart = _level.state.valueOf(widget.id);
      _travel = 0;
      _lastWords = null;
    });
    // Escape needs focus to cancel. A finger has no Escape key, and a focus
    // indicator would only distract it.
    if (details.kind == PointerDeviceKind.mouse) {
      _focus.requestFocus();
    }
  }

  // Always counted from the start of the drag, so a finger that went past
  // an end has to come back before the value moves again.
  void _onDragUpdate(DragUpdateDetails details) {
    final start = _dragStart;
    final item = _item;
    final size = context.size!;
    final length = widget.axis == Axis.vertical ? size.height : size.width;
    if (start == null || item == null || length <= 0) {
      return;
    }
    final increasesForward = widget.axis == Axis.horizontal && !_rtl;
    _travel += increasesForward
        ? details.primaryDelta!
        : -details.primaryDelta!;

    final value = item.nearest(
      start + _travel / length * (item.max - item.min),
    );
    if (value != _level.state.valueOf(item.id)) {
      _apply(SetLevel(item.id, value), Origin.pointer);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (_dragStart == null) {
      return;
    }
    setState(() => _dragStart = null);
    if (_level.state.grabbed == widget.id) {
      _apply(const Drop(), Origin.pointer);
    } else if (_lastWords case final words?) {
      _speak(words);
    }
  }

  void _cancelDrag(Origin origin) {
    final start = _dragStart;
    if (start == null) {
      return;
    }
    setState(() => _dragStart = null);
    _restore(_level, widget.id, start, origin);
  }

  void _onTapUp(TapUpDetails details) {
    // To activate a node without a tap action, a screen reader touches its
    // center. That would set the value to the middle.
    final item = _item;
    if (item == null ||
        !widget.tapToSet ||
        (MediaQuery.maybeAccessibleNavigationOf(context) ?? false)) {
      return;
    }
    final size = context.size!;
    final along = switch (widget.axis) {
      Axis.vertical => 1 - details.localPosition.dy / size.height,
      Axis.horizontal when _rtl => 1 - details.localPosition.dx / size.width,
      Axis.horizontal => details.localPosition.dx / size.width,
    };
    _apply(
      SetLevel(item.id, item.min + along * (item.max - item.min)),
      Origin.pointer,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final item = _item;
    final keyboard = HardwareKeyboard.instance;
    if (item == null ||
        !item.enabled ||
        !widget.editable ||
        event is KeyUpEvent ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    // An Escape held down after it cancelled must not also close a dialog.
    if (key == LogicalKeyboardKey.escape &&
        (_dragStart != null || event is KeyRepeatEvent)) {
      _cancelDrag(Origin.keyboard);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end) {
      final end = key == LogicalKeyboardKey.home ? item.min : item.max;
      _apply(SetLevel(item.id, end), Origin.keyboard);
      return KeyEventResult.handled;
    }

    final by = switch (key) {
      LogicalKeyboardKey.arrowUp => 1,
      LogicalKeyboardKey.arrowDown => -1,
      LogicalKeyboardKey.arrowRight => _rtl ? -1 : 1,
      LogicalKeyboardKey.arrowLeft => _rtl ? 1 : -1,
      LogicalKeyboardKey.pageUp => 5,
      LogicalKeyboardKey.pageDown => -5,
      _ => null,
    };
    if (by == null) {
      return KeyEventResult.ignored;
    }
    // A key held down at an end would repeat that it is at the end.
    final value = _level.state.valueOf(item.id)!;
    final atEnd = item.stepped(value, by) == value;
    if (!atEnd || event is KeyDownEvent) {
      _apply(StepLevel(item.id, by), Origin.keyboard);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    if (item == null) {
      return const SizedBox.shrink();
    }

    final value = _level.state.valueOf(item.id)!;
    final enabled = item.enabled;
    final live = enabled && widget.editable;
    final vertical = widget.axis == Axis.vertical;
    void step(int by) => _apply(StepLevel(item.id, by), Origin.accessibility);

    return Semantics(
      container: true,
      excludeSemantics: true,
      slider: true,
      enabled: enabled,
      label: widget.itemSemanticLabel?.call(context, item) ?? item.label,
      value: _level.textFor(item, value),
      increasedValue: live
          ? _level.textFor(item, item.stepped(value, 1))
          : null,
      decreasedValue: live
          ? _level.textFor(item, item.stepped(value, -1))
          : null,
      // Offered at the ends too, so the refusal can say why.
      onIncrease: live ? () => step(1) : null,
      onDecrease: live ? () => step(-1) : null,
      customSemanticsActions: widget.itemSemanticActions?.call(context, item),
      focusable: enabled,
      focused: enabled ? _focused : null,
      onFocus: enabled ? _focus.requestFocus : null,
      child: Focus(
        focusNode: _focus,
        autofocus: widget.autofocus,
        canRequestFocus: enabled,
        includeSemantics: false,
        onKeyEvent: _onKey,
        onFocusChange: (focused) => setState(() => _focused = focused),
        // The drag recognizer reports a cancelled pointer as a normal end.
        // The listener hears of it first.
        child: Listener(
          onPointerCancel: (_) => _cancelDrag(Origin.pointer),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            supportedDevices: _dragDevices,
            // Always taken. With no other gesture to wait for, a drag would
            // begin on touch, and a tap would grab and drop for nothing.
            onTapUp: live ? _onTapUp : null,
            onVerticalDragStart: live && vertical ? _onDragStart : null,
            onVerticalDragUpdate: live && vertical ? _onDragUpdate : null,
            onVerticalDragEnd: live && vertical ? _onDragEnd : null,
            onHorizontalDragStart: live && !vertical ? _onDragStart : null,
            onHorizontalDragUpdate: live && !vertical ? _onDragUpdate : null,
            onHorizontalDragEnd: live && !vertical ? _onDragEnd : null,
            child: widget.builder(
              context,
              item,
              value,
              focused: _focused,
              grabbed: _dragStart != null || _level.state.grabbed == item.id,
            ),
          ),
        ),
      ),
    );
  }
}
