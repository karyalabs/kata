part of '../kata_flutter.dart';

/// Supply these objects to a single-line [EditableText]. The binding owns
/// both objects and handles submission from the software keyboard.
typedef PickerInputBuilder =
    Widget Function(
      BuildContext context,
      TextEditingController text,
      FocusNode focus,
      VoidCallback onEditingComplete,
    );

/// Place the trigger and, while open, the editor and scrollable options.
/// Give [options] a bounded height for long collections.
final class PickerParts {
  const PickerParts._({
    required this.trigger,
    required this.input,
    required this.options,
  });

  final Widget trigger;
  final Widget? input;
  final Widget? options;

  bool get isOpen => input != null;
}

/// Connects a caller-owned [PickerController] to a Flutter text field.
///
/// The host chooses the layout and draws the trigger and rows. Their contents
/// must be presentational. Keep the trigger mounted to receive focus on Escape.
class KataPicker extends StatefulWidget {
  const KataPicker({
    super.key,
    required this.controller,
    required this.builder,
    required this.triggerBuilder,
    required this.label,
    required this.inputBuilder,
    required this.itemBuilder,
    this.dismissOnExit = true,
  });

  final PickerController controller;
  final Widget Function(BuildContext, PickerParts) builder;
  final Widget Function(BuildContext, {required bool focused}) triggerBuilder;
  final String label;
  final PickerInputBuilder inputBuilder;
  final ChoiceBuilder itemBuilder;

  /// Dismiss on Tab and outside taps for inline pickers. Set this to false
  /// when a surrounding dialog owns traversal and barrier dismissal.
  final bool dismissOnExit;

  @override
  State<KataPicker> createState() => _KataPickerState();
}

class _KataPickerState extends State<KataPicker> {
  final _trigger = FocusNode(debugLabel: 'KataPicker trigger');
  final _input = FocusNode(debugLabel: 'KataPicker input');
  final _text = TextEditingController();
  final _rows = <String, GlobalKey>{};
  late StreamSubscription<PickerTransition> _subscription;
  bool _syncing = false;
  bool _returnFocus = true;

  PickerController get _picker => widget.controller;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onEdit);
    _attach();
  }

  @override
  void didUpdateWidget(KataPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _picker) {
      _subscription.cancel();
      _rows.clear();
      _attach();
    }
  }

  void _attach() {
    _subscription = _picker.events.listen(_onTransition);
    _syncText();
    if (_picker.state.isOpen) {
      _revealActive(focusInput: true);
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _text.dispose();
    _trigger.dispose();
    _input.dispose();
    super.dispose();
  }

  bool get _composing => !_text.value.composing.isCollapsed;

  void _onEdit() {
    if (_syncing || _composing || !_picker.state.isOpen) {
      return;
    }
    if (_text.text != _picker.state.query.text) {
      _picker.search(_text.text, origin: Origin.keyboard);
    }
  }

  void _syncText() {
    final query = _picker.state.query.text;
    if (_text.text == query && !_composing) {
      return;
    }

    // Applying a snapshot must never dispatch another search.
    _syncing = true;
    try {
      _text.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    } finally {
      _syncing = false;
    }
  }

  void _onTransition(PickerTransition event) {
    if (event.outcome != Outcome.changed) {
      return;
    }
    if (!event.after.isOpen || event.before.query != event.after.query) {
      _syncText();
    }

    setState(() {});
    if (event.after.isOpen) {
      _revealActive(
        focusInput: !event.before.isOpen || event.action == PickerAction.commit,
      );
    } else if (event.before.isOpen && _returnFocus) {
      _trigger.requestFocus();
    }
  }

  void _revealActive({required bool focusInput}) {
    final owner = _picker;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || owner != _picker || !owner.state.isOpen) {
        return;
      }
      if (focusInput) {
        _input.requestFocus();
      }
      final row = _rows[owner.state.active]?.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(row, alignment: 0.5);
      }
    });
  }

  // Let the platform move focus to the next field or the tapped destination.
  void _leave(Origin origin) {
    _returnFocus = false;
    try {
      _picker.dismiss(origin: origin);
    } finally {
      _returnFocus = true;
    }
  }

  void _submit() {
    if (!_composing && _picker.state.isOpen) {
      _picker.commit(origin: Origin.keyboard);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_picker.state.isOpen) {
      return KeyEventResult.ignored;
    }

    // Let the platform IME handle candidate navigation and cancellation
    // without triggering a parent shortcut such as DismissIntent.
    if (_composing) {
      return KeyEventResult.skipRemainingHandlers;
    }

    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.tab) {
      if (widget.dismissOnExit) {
        _leave(Origin.keyboard);
      }
      return KeyEventResult.ignored;
    }
    if (keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      _picker.move(
        key == LogicalKeyboardKey.arrowDown ? 1 : -1,
        origin: Origin.keyboard,
      );
    } else if (key == LogicalKeyboardKey.escape) {
      _picker.dismiss(origin: Origin.keyboard);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        _submit();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _toggle(Origin origin) {
    if (_picker.state.isOpen) {
      _picker.dismiss(origin: origin);
    } else {
      _picker.open(origin: origin);
    }
  }

  Widget _buildTrigger() {
    return CallbackShortcuts(
      bindings: {
        for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space])
          SingleActivator(key, includeRepeats: false): () =>
              _toggle(Origin.keyboard),
      },
      child: Focus(
        focusNode: _trigger,
        // The editor replaces the trigger in traversal while open. Escape
        // and commit can still request focus on the trigger directly.
        skipTraversal: _picker.state.isOpen,
        onFocusChange: (_) => setState(() {}),
        child: Semantics(
          button: true,
          label: widget.label,
          expanded: _picker.state.isOpen,
          excludeSemantics: true,
          onTap: () => _toggle(Origin.accessibility),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggle(Origin.pointer),
            child: widget.triggerBuilder(context, focused: _trigger.hasFocus),
          ),
        ),
      ),
    );
  }

  Widget _buildInput() {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _onKey,
      child: Semantics(
        label: widget.label,
        child: widget.inputBuilder(context, _text, _input, _submit),
      ),
    );
  }

  Widget _buildOption(Choice item) {
    final selected = _picker.state.selected.contains(item.id);
    final active = _picker.state.active == item.id;

    void commit(Origin origin) {
      _picker.commit(target: item.id, origin: origin);
    }

    return Semantics(
      key: _rows.putIfAbsent(item.id, GlobalKey.new),
      container: true,
      excludeSemantics: true,
      label: item.label,
      selected: selected,
      enabled: item.enabled,
      onTap: item.enabled ? () => commit(Origin.accessibility) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: item.enabled ? () => commit(Origin.pointer) : null,
        child: widget.itemBuilder(
          context,
          item,
          active: active,
          selected: selected,
        ),
      ),
    );
  }

  Widget _buildOptions() {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _picker.state.visible.map(_buildOption).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = _picker.state.isOpen;
    final parts = PickerParts._(
      trigger: _buildTrigger(),
      input: open ? _buildInput() : null,
      options: open ? _buildOptions() : null,
    );

    // Keep the editor at the trigger's position even though Flutter attaches
    // its focus node after the controls that follow this picker.
    final child = FocusTraversalGroup(child: widget.builder(context, parts));
    if (!widget.dismissOnExit) {
      return child;
    }

    return TextFieldTapRegion(
      child: TapRegion(
        onTapOutside: open ? (_) => _leave(Origin.pointer) : null,
        child: child,
      ),
    );
  }
}
