part of '../kata_flutter.dart';

/// Supply these objects to a single-line [EditableText]. The binding owns
/// both objects and handles submission from the software keyboard.
typedef PickerInputBuilder = Widget Function(
  BuildContext context,
  TextEditingController text,
  FocusNode focus,
  VoidCallback onEditingComplete,
);

/// The host draws the tag and localizes its removal action. The binding
/// supplies focus, keyboard shortcuts, pointer and semantics activation.
final class PickerTags {
  const PickerTags({required this.builder, required this.removalLabel});

  final Widget Function(BuildContext, Choice, {required bool focused}) builder;
  final String Function(Choice) removalLabel;
}

/// Place the trigger and, while open, the editor and scrollable options.
/// Give [options] a bounded height for long collections.
final class PickerParts {
  const PickerParts._({
    required this.trigger,
    required this.input,
    required this.options,
    required this.tags,
    required this.state,
  });

  final Widget trigger;
  final Widget? input;
  final Widget? options;

  /// The immutable snapshot used to build these parts. Use it to localize
  /// result counts and active choice feedback without moving editor focus.
  final PickerState state;

  /// True when the open popup contains matches, including disabled choices.
  bool get hasResults => state.visible.isNotEmpty;

  /// Removal buttons in selection order, including filtered-out choices.
  /// Place them outside the conditional that hides the options on close.
  final List<Widget> tags;

  bool get isOpen => input != null;
}

/// Connects a caller-owned [PickerController] to a Flutter text field.
///
/// The host chooses the layout and draws the trigger and rows. Their contents
/// must be presentational. Keep the trigger mounted to receive focus on Escape.
///
/// The highlighted choice is not announced as arrow keys move it, because
/// the words are the host's. Keep one live region mounted in [builder]:
///
/// ```dart
/// Semantics(
///   liveRegion: true,
///   label: parts.state.activeChoice?.label ?? 'No matches',
///   child: const SizedBox.square(dimension: 1),
/// )
/// ```
///
/// Page Up and Page Down move through results while editing. A page uses
/// the options viewport and [itemExtent], or the active row's height when
/// rows have variable heights.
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
    this.triggerFocusNode,
    this.tags,
    this.itemExtent,
  }) : assert(
         itemExtent == null || (itemExtent > 0 && itemExtent < double.infinity),
       );

  /// Build results lazily in a bounded viewport when set. Every option,
  /// including disabled rows and spacing, occupies this many logical pixels.
  /// Leave null for variable-height rows or a popup that sizes to its content.
  final double? itemExtent;

  /// Caller-owned focus target for the closed picker and for focus restoration.
  final FocusNode? triggerFocusNode;

  /// Expose removal buttons through [PickerParts.tags] in multi-select mode.
  final PickerTags? tags;

  /// The picker to show. The caller owns it.
  final PickerController controller;

  /// Lays out the [PickerParts]: always the trigger, and while the picker is
  /// open its input and options.
  final Widget Function(BuildContext, PickerParts) builder;

  /// Draws the closed picker, which opens it. Its content is not read;
  /// [label] is.
  final Widget Function(BuildContext, {required bool focused}) triggerBuilder;

  /// What a screen reader calls both the trigger and the text field, such as
  /// `Add things`. Add the current choice if the trigger shows it.
  final String label;

  /// Builds the text field for searching.
  final PickerInputBuilder inputBuilder;

  /// Draws one choice.
  final ChoiceBuilder itemBuilder;

  /// Dismiss when focus or a tap leaves the inline picker. Set this to false
  /// when a surrounding dialog owns traversal and barrier dismissal.
  final bool dismissOnExit;

  @override
  State<KataPicker> createState() => _KataPickerState();
}

class _KataPickerState extends State<KataPicker> with _Inspected<KataPicker> {
  FocusNode? _group;

  @override
  PickerController controllerOf(KataPicker widget) => widget.controller;

  @override
  int watch(InteractionInspector inspector) =>
      inspector.watchPicker(_picker, readFocus: () => _group?.hasFocus);

  FocusNode get _trigger => widget.triggerFocusNode ?? _defaultTrigger;

  final _defaultTrigger = FocusNode(debugLabel: 'KataPicker trigger');
  final _input = FocusNode(debugLabel: 'KataPicker input');
  final _text = TextEditingController();
  final _options = GlobalKey();
  final _rows = <String, GlobalKey>{};
  int _viewportRevision = 0;
  late StreamSubscription<PickerTransition> _subscription;
  String? _focusedTag;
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
      _focusedTag = null;
      _rows.clear();
      _attach();
    } else if (oldWidget.itemExtent != widget.itemExtent) {
      _rows.clear();
      if (_picker.state.isOpen && widget.itemExtent == null) {
        _revealActive(focusInput: false);
      }
    }
  }

  void _attach() {
    _viewportRevision++;
    _subscription = _picker.transitions.listen(_onTransition);
    _syncText();
    if (_picker.state.isOpen) {
      _revealActive(focusInput: true);
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _text.dispose();
    _defaultTrigger.dispose();
    _input.dispose();
    super.dispose();
  }

  bool get _composing => !_text.value.composing.isCollapsed;

  void _onEdit() {
    if (_syncing || _composing || !_picker.state.isOpen) {
      return;
    }
    if (_text.text != _picker.state.query.text) {
      try {
        _picker.apply(Search(_text.text), origin: Origin.keyboard);
      } catch (_) {
        // A failed matcher leaves the previous results active. Keep the
        // editor aligned with the query that Enter would commit against.
        _syncText();
        rethrow;
      }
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
    if (event.result != ResultCode.changed) {
      return;
    }
    if (!event.after.isOpen || event.before.query != event.after.query) {
      _syncText();
    }

    if (event.intent == null && _rows.isNotEmpty) {
      final ids = event.after.items.map((item) => item.id).toSet();
      _rows.removeWhere((id, _) => !ids.contains(id));
    }

    // A host can remove a tag through the controller without activating
    // its button. Recover focus only if that button is about to disappear.
    if (_focusedTag != null && !event.after.selected.contains(_focusedTag)) {
      _focusedTag = null;
      _focusAfterRemoval();
    }

    setState(() => _viewportRevision++);
    if (event.after.isOpen) {
      _revealActive(focusInput: !event.before.isOpen || event.intent is Commit);
    } else if (event.before.isOpen && _returnFocus) {
      _trigger.requestFocus();
    }
  }

  void _revealActive({required bool focusInput}) {
    if (!focusInput && widget.itemExtent != null) {
      return;
    }
    final owner = _picker;
    final previousFocus = primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || owner != _picker || !owner.state.isOpen) {
        return;
      }
      // A modal may install a scope while the editor mounts. Yield only
      // when another control has actually taken focus in the meantime.
      final currentFocus = primaryFocus;
      if (focusInput &&
          (currentFocus == previousFocus ||
              currentFocus == null ||
              currentFocus is FocusScopeNode)) {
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
      _picker.apply(const DismissPicker(), origin: origin);
    } finally {
      _returnFocus = true;
    }
  }

  void _submit() {
    if (!_composing && _picker.state.isOpen) {
      _picker.apply(const Commit(), origin: Origin.keyboard);
    }
  }

  int _rowsPerPage() {
    final viewport = _options.currentContext;
    final extent =
        widget.itemExtent ??
        _rows[_picker.state.active]?.currentContext?.size?.height;
    // A result can change between frames, before its row has a layout.
    if (viewport == null || extent == null || extent <= 0) {
      return 1;
    }
    return _pageSize(viewport, Axis.vertical, extent);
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
    if (keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }

    final movement = switch (key) {
      LogicalKeyboardKey.arrowDown => _picker.apply(
        const MoveActive(by: 1),
        origin: Origin.keyboard,
      ),
      LogicalKeyboardKey.arrowUp => _picker.apply(
        const MoveActive(by: -1),
        origin: Origin.keyboard,
      ),
      LogicalKeyboardKey.pageDown => _picker.apply(
        MoveActive(by: _rowsPerPage(), countDisabled: true),
        origin: Origin.keyboard,
      ),
      LogicalKeyboardKey.pageUp => _picker.apply(
        MoveActive(by: -_rowsPerPage(), countDisabled: true),
        origin: Origin.keyboard,
      ),
      _ => null,
    };
    if (movement != null) {
      // A pointer may have scrolled the active boundary row out of view.
      if (movement == ResultCode.unchanged && _picker.state.active != null) {
        if (widget.itemExtent == null) {
          _revealActive(focusInput: false);
          // An unchanged cursor does not otherwise schedule a frame.
          WidgetsBinding.instance.ensureVisualUpdate();
        } else {
          setState(() => _viewportRevision++);
        }
      }
    } else if (key == LogicalKeyboardKey.escape) {
      _picker.apply(const DismissPicker(), origin: Origin.keyboard);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.select) {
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
      _picker.apply(const DismissPicker(), origin: origin);
    } else {
      _picker.apply(const OpenPicker(), origin: origin);
    }
  }

  Widget _buildTrigger() {
    return CallbackShortcuts(
      bindings: {
        for (final key in _activationKeys)
          SingleActivator(key, includeRepeats: false): () =>
              _toggle(Origin.keyboard),
      },
      child: ExcludeFocusTraversal(
        // The editor replaces the trigger in traversal while open. Escape
        // and commit can still request focus on the trigger directly.
        excluding: _picker.state.isOpen,
        child: Focus.withExternalFocusNode(
          focusNode: _trigger,
          onFocusChange: (_) => setState(() {}),
          child: Semantics(
            // Otherwise the open editor beside it becomes part of the button.
            container: true,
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
      ),
    );
  }

  Widget _buildInput() {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _onKey,
      child: Semantics(
        label: widget.label,
        // Flutter web disables bare EditableText inputs without this flag.
        enabled: true,
        child: widget.inputBuilder(context, _text, _input, _submit),
      ),
    );
  }

  Widget _buildOption(Choice item) {
    final snapshot = _picker.items;
    final selected = _picker.state.selected.contains(item.id);
    final active = _picker.state.active == item.id;

    void commit(Origin origin) {
      // A stale semantics callback can outlive a row that reused this ID.
      if (mounted && identical(snapshot, _picker.items)) {
        _picker.apply(Commit(item.id), origin: origin);
      }
    }

    // Moving an option preserves its target. Reusing its ID for a new
    // command must retire the old target before a queued tap arrives.
    final target = Semantics(
      key: ValueKey((_picker, item)),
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
    return KeyedSubtree(
      key: widget.itemExtent == null
          ? _rows.putIfAbsent(item.id, GlobalKey.new)
          : ValueKey(item.id),
      child: target,
    );
  }

  void _focusAfterRemoval() {
    final destination = _picker.state.isOpen ? _input : _trigger;
    destination.requestFocus();
  }

  List<Widget> _buildTags() {
    final snapshot = _picker.items;
    final tags = widget.tags;
    if (tags == null || _picker.mode != PickerMode.multiple) {
      return const [];
    }

    return List.unmodifiable([
      for (final item in _picker.selectedItems)
        _RemovalButton(
          key: ValueKey(item.id),
          actionKey: ValueKey((_picker, item)),
          label: tags.removalLabel(item),
          onFocusChange: (focused) {
            if (focused) {
              _focusedTag = item.id;
            } else if (_focusedTag == item.id) {
              _focusedTag = null;
            }
          },
          onRemove: (origin) {
            if (!mounted || !identical(snapshot, _picker.items)) {
              return;
            }
            if (_focusedTag != item.id) {
              _focusAfterRemoval();
            }
            _picker.apply(RemoveTag(item.id), origin: origin);
          },
          builder: (context, focused) =>
              tags.builder(context, item, focused: focused),
        ),
    ]);
  }

  Widget _buildOptions() {
    final extent = widget.itemExtent;
    if (extent != null) {
      final state = _picker.state;
      return _IndexedViewport(
        axis: Axis.vertical,
        extent: extent,
        index: state.activeIndex,
        revision: _viewportRevision,
        count: state.visible.length,
        indexOf: state.visibleIndexOf,
        builder: (context, index) => _buildOption(state.visible[index]),
      );
    }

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
      options: open
          ? KeyedSubtree(key: _options, child: _buildOptions())
          : null,
      tags: _buildTags(),
      state: _picker.state,
    );

    // Keep the editor at the trigger's position even though Flutter attaches
    // its focus node after the controls that follow this picker.
    final child = FocusTraversalGroup(
      // Borrow the traversal group's node so tags and modal controls count.
      onFocusNodeCreated: kDebugMode ? (node) => _group = node : null,
      child: widget.builder(context, parts),
    );
    if (!widget.dismissOnExit) {
      return child;
    }

    return TextFieldTapRegion(
      child: TapRegion(
        onTapOutside: open ? (_) => _leave(Origin.pointer) : null,
        child: Focus(
          canRequestFocus: false,
          onFocusChange: _handleGroupFocus,
          onKeyEvent: _dismissFromTag,
          child: child,
        ),
      ),
    );
  }

  // Moving between the editor and a tag preserves the current filter.
  void _handleGroupFocus(bool focused) {
    if (!focused && mounted && _picker.state.isOpen) {
      _leave(Origin.keyboard);
    }
  }

  KeyEventResult _dismissFromTag(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        !_input.hasFocus &&
        _picker.state.isOpen) {
      _picker.apply(const DismissPicker(), origin: Origin.keyboard);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

class _RemovalButton extends StatelessWidget {
  const _RemovalButton({
    required super.key,
    required this.actionKey,
    required this.label,
    required this.onFocusChange,
    required this.onRemove,
    required this.builder,
  });

  // Keep keyboard focus on a surviving tag while retiring its old tap target.
  final Key actionKey;
  final String label;
  final ValueChanged<bool> onFocusChange;
  final ValueChanged<Origin> onRemove;
  final Widget Function(BuildContext, bool) builder;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        for (final key in const [
          ..._activationKeys,
          LogicalKeyboardKey.delete,
          LogicalKeyboardKey.backspace,
        ])
          SingleActivator(key, includeRepeats: false): () =>
              onRemove(Origin.keyboard),
      },
      child: Focus(
        includeSemantics: false,
        onFocusChange: onFocusChange,
        child: Builder(builder: _buildTarget),
      ),
    );
  }

  Widget _buildTarget(BuildContext context) {
    final node = Focus.of(context);
    return Semantics(
      key: actionKey,
      container: true,
      button: true,
      label: label,
      focusable: node.canRequestFocus,
      focused: node.hasPrimaryFocus,
      // Match Flutter Focus while keeping one semantic node for the tag.
      onFocus:
          defaultTargetPlatform != TargetPlatform.iOS && node.canRequestFocus
          ? node.requestFocus
          : null,
      excludeSemantics: true,
      onTap: () => onRemove(Origin.accessibility),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onRemove(Origin.pointer),
        child: builder(context, node.hasPrimaryFocus),
      ),
    );
  }
}
