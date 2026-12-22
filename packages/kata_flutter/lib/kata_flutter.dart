import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';

part 'src/announce.dart';
part 'src/arrangement_grid.dart';
part 'src/command_shortcuts.dart';
part 'src/debug_inspection.dart';
part 'src/edge_scroll.dart';
part 'src/focus_region.dart';
part 'src/focus_target.dart';
part 'src/free_canvas.dart';
part 'src/grab_host.dart';
part 'src/grouped_list.dart';
part 'src/indexed_viewport.dart';
part 'src/level_control.dart';
part 'src/picker.dart';

/// The host draws the item. Kata owns gestures and accessibility for this slot.
///
/// Reusing a [Choice] instance across reorders preserves its mounted content.
/// A replacement choice or controller gets a fresh tap target and subtree,
/// even when the choice ID stays the same.
typedef ChoiceBuilder = Widget Function(
  BuildContext context,
  Choice item, {
  required bool active,
  required bool selected,
});

/// A collection with one keyboard stop.
///
/// In selection mode, Control+A or Command+A selects all enabled choices,
/// including rows outside the viewport. Action-only lists leave these
/// shortcuts to their ancestors.
///
/// An accessibility focus action highlights an enabled row without changing
/// selection or invoking [onActivate]. A semantic tap still activates it.
///
/// The caller owns the controller. Row content must be presentational.
class KataList extends StatefulWidget {
  const KataList({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.itemSemanticLabel,
    this.axis = Axis.vertical,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
    this.typeahead = false,
    this.typeaheadNormalizer,
  }) : itemExtent = null;

  /// Build only the viewport and cache of a bounded, scrollable list.
  ///
  /// Give the list finite width and height. Every item, including disabled
  /// choices and any spacing, occupies [itemExtent] logical pixels. The
  /// controller still holds the full collection.
  ///
  /// Page Up and Page Down move by whole visible slots in reading order,
  /// with a minimum of one. In selection mode Shift extends the range.
  const KataList.lazy({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.itemSemanticLabel,
    required double itemExtent,
    this.axis = Axis.vertical,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
    this.typeahead = false,
    this.typeaheadNormalizer,
  }) : assert(itemExtent > 0 && itemExtent < double.infinity),
       itemExtent = itemExtent;

  /// Null for the eager constructor, where the host supplies scrolling.
  final double? itemExtent;
  final SelectionController controller;
  final ChoiceBuilder itemBuilder;

  /// Spoken label for a row. Defaults to [Choice.label]. Use the context
  /// to localize changing details without replacing choices or affecting
  /// typeahead. The binding supplies enabled, focused and selected flags.
  final String Function(BuildContext, Choice)? itemSemanticLabel;
  final bool autofocus;

  /// Type a label prefix to move the active row. Space still activates it.
  /// Leave disabled when the host owns printable-key shortcuts.
  final bool typeahead;

  /// Optional text normalization for [typeahead]. See [ListTypeahead.normalize].
  /// Changing the callback discards the pending prefix.
  final String Function(String text)? typeaheadNormalizer;

  /// Layout and arrow-key axis. Horizontal lists follow ambient text direction.
  /// The host handles movement on the other axis.
  final Axis axis;

  /// Open an item by ID instead of toggling selection. In this mode, items
  /// expose button semantics and Shift does not extend a selection.
  final ValueChanged<String>? onActivate;

  /// Caller-owned entry point for the entire list. Rows share this tab stop.
  final FocusNode? focusNode;

  @override
  State<KataList> createState() => _KataListState();
}

class _KataListState extends State<KataList> with _Inspected<KataList> {
  @override
  SelectionController controllerOf(KataList widget) => widget.controller;

  @override
  int watch(InteractionInspector inspector) => inspector.watchSelection(
    widget.controller,
    readFocus: () => _focus.hasFocus,
  );

  FocusNode get _focus => widget.focusNode ?? _defaultFocus;

  final _defaultFocus = FocusNode(debugLabel: 'KataList');
  final _rows = <String, GlobalKey>{};
  int _revision = 0;
  bool _revealPending = false;
  late StreamSubscription<SelectionTransition> _subscription;
  ListTypeahead? _typeahead;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = widget.controller.transitions.listen((event) {
      final reveal =
          _focus.hasFocus &&
          (event.origin == Origin.keyboard ||
              event.origin == Origin.accessibility);
      // Touch scrolling can evict the active row. Refresh the lazy viewport
      // even when a focus action leaves the controller revision unchanged.
      if (reveal && event.result == ResultCode.unchanged) {
        if (widget.itemExtent != null) {
          setState(() => _revision++);
        }
        _revealActive();
        return;
      }
      if (event.result != ResultCode.changed) {
        return;
      }

      final replaced = !identical(event.before.items, event.after.items);
      if (replaced && widget.itemExtent == null) {
        _rows.removeWhere((id, _) => event.after.indexOf(id) == null);
      }

      setState(() => _revision++);
      // Reordering can push an unchanged cursor outside the viewport.
      final moved = event.before.active != event.after.active;
      if (reveal || (_focus.hasFocus && (replaced || moved))) {
        _revealActive();
      }
    });
  }

  void _revealActive() {
    if (_revealPending) {
      return;
    }
    _revealPending = true;
    // A metrics notification can arrive after the layout frame has finished.
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealPending = false;
      if (!mounted || !_focus.hasFocus) {
        return;
      }

      final id = widget.controller.state.active;
      if (widget.itemExtent != null) {
        _revealInParent(context);
        return;
      }

      final row = _rows[id]?.currentContext;
      if (row == null) {
        return;
      }

      _revealInParent(row);
    });
  }

  void _revealInParent(BuildContext target) {
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ]) {
      Scrollable.ensureVisible(target, alignmentPolicy: policy);
    }
  }

  @override
  void didUpdateWidget(KataList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.typeahead != widget.typeahead ||
        oldWidget.typeaheadNormalizer != widget.typeaheadNormalizer) {
      _typeahead = null;
    }
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      // A new controller can start at the same index after a touch scroll
      // has moved that row out of view.
      _revision++;
      _listen();
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.itemExtent != widget.itemExtent) {
      _rows.clear();
    }
    final layoutChanged =
        oldWidget.itemExtent != widget.itemExtent ||
        oldWidget.axis != widget.axis;
    if (_focus.hasFocus &&
        (layoutChanged || oldWidget.controller != widget.controller)) {
      _revealActive();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _defaultFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onTypeahead(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || !_focus.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final character = event.character;
    if (character == null || event.logicalKey == LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    final search = _typeahead ??= ListTypeahead(
      widget.controller,
      normalize: widget.typeaheadNormalizer,
    );
    return search.handle(character, timestamp: event.timeStamp)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  void _activate(String id, Origin origin, {bool extend = false}) {
    _focus.requestFocus();
    final activate = widget.onActivate;
    if (activate != null) {
      widget.controller.apply(Highlight(id), origin: origin);
      activate(id);
      return;
    }

    widget.controller.apply(extend ? Extend(id) : Toggle(id), origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = controller.state;
    final active = state.active;
    final horizontal = widget.axis == Axis.horizontal;
    final rtl = horizontal && Directionality.of(context) == TextDirection.rtl;
    final opensItem = widget.onActivate != null;

    void activateCurrent({bool extend = false}) {
      // A remote can move and activate before the next build.
      final current = controller.state.active;
      if (current != null) {
        _activate(current, Origin.keyboard, extend: extend);
      }
    }

    // A queued action may outlive the row even when its ID is reused.
    bool isCurrent() =>
        mounted &&
        controller == widget.controller &&
        identical(state.items, controller.state.items);

    void focusRow(String id) {
      if (!isCurrent() || !_focus.canRequestFocus) {
        return;
      }
      _focus.requestFocus();
      _typeahead?.reset();
      controller.apply(Highlight(id), origin: Origin.accessibility);
    }

    void activateRow(String id, Origin origin) {
      if (!isCurrent()) {
        return;
      }
      _activate(
        id,
        origin,
        extend:
            origin == Origin.pointer &&
            HardwareKeyboard.instance.isShiftPressed,
      );
    }

    Widget buildRow(BuildContext context, Choice item) {
      // Keep viewport keys stable for reorders. A different choice or controller
      // needs a new recognizer and semantic node, even when the ID matches.
      final canFocus = item.enabled && _focus.canRequestFocus;
      final target = Semantics(
        key: ValueKey((controller, item)),
        container: true,
        excludeSemantics: true,
        label: widget.itemSemanticLabel?.call(context, item) ?? item.label,
        enabled: item.enabled,
        focusable: canFocus,
        onFocus: canFocus ? () => focusRow(item.id) : null,
        focused: canFocus ? _focus.hasFocus && active == item.id : null,
        button: opensItem,
        selected: opensItem ? null : state.selected.contains(item.id),
        onTap: item.enabled
            ? () => activateRow(item.id, Origin.accessibility)
            : null,
        child: MouseRegion(
          cursor: item.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: item.enabled
                ? () => activateRow(item.id, Origin.pointer)
                : null,
            child: widget.itemBuilder(
              context,
              item,
              active: _focus.hasFocus && active == item.id,
              selected: state.selected.contains(item.id),
            ),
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

    final list = CallbackShortcuts(
      bindings: {
        if (!opensItem && active != null)
          for (final shortcut in const [
            SingleActivator(
              LogicalKeyboardKey.keyA,
              control: true,
              includeRepeats: false,
            ),
            SingleActivator(
              LogicalKeyboardKey.keyA,
              meta: true,
              includeRepeats: false,
            ),
          ])
            shortcut: () =>
                controller.apply(const SelectAll(), origin: Origin.keyboard),
        if (widget.itemExtent case final extent?)
          for (final (key, direction) in const [
            (LogicalKeyboardKey.pageUp, -1),
            (LogicalKeyboardKey.pageDown, 1),
          ])
            for (final shift in [false, if (!opensItem) true])
              SingleActivator(key, shift: shift): () => controller.apply(
                MoveActive(
                  by: direction * _pageSize(context, widget.axis, extent),
                  extend: shift,
                  countDisabled: true,
                ),
                origin: Origin.keyboard,
              ),
        for (final (key, delta) in [
          if (horizontal) ...[
            (LogicalKeyboardKey.arrowRight, rtl ? -1 : 1),
            (LogicalKeyboardKey.arrowLeft, rtl ? 1 : -1),
          ] else ...[
            (LogicalKeyboardKey.arrowDown, 1),
            (LogicalKeyboardKey.arrowUp, -1),
          ],
          (LogicalKeyboardKey.home, -1),
          (LogicalKeyboardKey.end, 1),
        ])
          for (final shift in [false, true])
            SingleActivator(key, shift: shift): () {
              final edge =
                  key == LogicalKeyboardKey.home ||
                  key == LogicalKeyboardKey.end;
              controller.apply(
                MoveActive(
                  by: edge ? delta * controller.state.items.length : delta,
                  extend: shift && !opensItem,
                ),
                origin: Origin.keyboard,
              );
            },
        if (active != null) ...{
          for (final key in _activationKeys)
            SingleActivator(key, includeRepeats: false): activateCurrent,
          if (!opensItem)
            const SingleActivator(
              LogicalKeyboardKey.space,
              shift: true,
              includeRepeats: false,
            ): () =>
                activateCurrent(extend: true),
        },
      },
      child: ExcludeFocus(
        excluding: active == null,
        child: Focus.withExternalFocusNode(
          focusNode: _focus,
          autofocus: widget.autofocus,
          includeSemantics: false,
          onFocusChange: (focused) {
            setState(() {});
            if (!focused) {
              _typeahead?.reset();
            } else {
              _revealActive();
            }
          },
          child: _buildChoices(state, buildRow),
        ),
      ),
    );
    if (!widget.typeahead) {
      return list;
    }
    return Focus(
      canRequestFocus: false,
      includeSemantics: false,
      onKeyEvent: _onTypeahead,
      child: list,
    );
  }

  Widget _buildChoices(
    SelectionState state,
    Widget Function(BuildContext, Choice) buildRow,
  ) {
    final extent = widget.itemExtent;
    if (extent == null) {
      return Flex(
        direction: widget.axis,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: widget.axis == Axis.horizontal
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.stretch,
        children: [for (final item in state.items) buildRow(context, item)],
      );
    }

    return _IndexedViewport(
      axis: widget.axis,
      extent: extent,
      index: _focus.hasFocus ? state.indexOf(state.active) : null,
      revision: _revision,
      count: state.items.length,
      indexOf: state.indexOf,
      builder: (context, index) => buildRow(context, state.items[index]),
    );
  }
}
