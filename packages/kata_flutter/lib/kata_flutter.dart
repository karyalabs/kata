import 'dart:async';

import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';

part 'src/focus_region.dart';
part 'src/focus_target.dart';
part 'src/picker.dart';

/// The host draws the item. Kata owns gestures and accessibility for this slot.
typedef ChoiceBuilder =
    Widget Function(
      BuildContext context,
      Choice item, {
      required bool active,
      required bool selected,
    });

/// A non-virtualized list with one keyboard stop.
///
/// The caller owns the controller. Row content must be presentational.
class KataList extends StatefulWidget {
  const KataList({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.axis = Axis.vertical,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
  });

  final SelectionController controller;
  final ChoiceBuilder itemBuilder;
  final bool autofocus;

  /// Layout and arrow-key axis. Horizontal lists follow ambient text direction.
  /// The host supplies scrolling and handles movement on the other axis.
  final Axis axis;

  /// Open an item by ID instead of toggling selection. In this mode, items
  /// expose button semantics and Shift does not extend a selection.
  final ValueChanged<String>? onActivate;

  /// Caller-owned entry point for the entire list. Rows share this tab stop.
  final FocusNode? focusNode;

  @override
  State<KataList> createState() => _KataListState();
}

class _KataListState extends State<KataList> {
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;

  final _defaultFocus = FocusNode(debugLabel: 'KataList');
  final _rows = <String, GlobalKey>{};
  late StreamSubscription<Transition> _subscription;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = widget.controller.events.listen((event) {
      if (event.outcome != Outcome.changed) {
        return;
      }
      final replaced = !identical(event.before.items, event.after.items);
      if (replaced) {
        final current = event.after.items.map((item) => item.id).toSet();
        _rows.removeWhere((id, _) => !current.contains(id));
      }

      setState(() {});
      // Reordering can push an unchanged cursor outside the viewport.
      if (_focus.hasFocus &&
          (replaced || event.before.active != event.after.active)) {
        _revealActive();
      }
    });
  }

  void _revealActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focus.hasFocus) {
        return;
      }

      final row = _rows[widget.controller.state.active]?.currentContext;
      if (row == null) {
        return;
      }

      // Reveal only the clipped edge, preserving the host scroll position
      // when the active row is already visible.
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        Scrollable.ensureVisible(row, alignmentPolicy: policy);
      }
    });
  }

  @override
  void didUpdateWidget(KataList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      _rows.clear();
      _listen();
      if (_focus.hasFocus) {
        _revealActive();
      }
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _defaultFocus.dispose();
    super.dispose();
  }

  void _activate(String id, Origin origin, {bool extend = false}) {
    _focus.requestFocus();
    final activate = widget.onActivate;
    if (activate != null) {
      widget.controller.dispatch(
        SelectionAction.highlight,
        target: id,
        origin: origin,
      );
      activate(id);
      return;
    }

    widget.controller.dispatch(
      extend ? SelectionAction.extend : SelectionAction.toggle,
      target: id,
      origin: origin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = controller.state;
    final active = state.active;
    final horizontal = widget.axis == Axis.horizontal;
    final rtl = horizontal && Directionality.of(context) == TextDirection.rtl;
    final opensItem = widget.onActivate != null;

    void activateRow(String id, Origin origin) {
      // A pointer or semantic tap can arrive after replacement but before
      // Flutter has rebuilt the old tile, even when the ID was reused.
      if (!identical(state.items, controller.state.items)) {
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

    return CallbackShortcuts(
      bindings: {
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
              controller.move(
                edge ? delta * controller.state.items.length : delta,
                extend: shift && !opensItem,
                origin: Origin.keyboard,
              );
            },
        if (active != null)
          for (final key in const [
            LogicalKeyboardKey.space,
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.select,
          ])
            SingleActivator(key, includeRepeats: false): () {
              // A remote can move and activate before the next build.
              final current = controller.state.active;
              if (current != null) {
                _activate(current, Origin.keyboard);
              }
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
            if (focused) {
              _revealActive();
            }
          },
          child: Flex(
            direction: widget.axis,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: horizontal
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.stretch,
            children: [
              for (final item in state.items)
                Semantics(
                  key: _rows.putIfAbsent(item.id, GlobalKey.new),
                  container: true,
                  excludeSemantics: true,
                  label: item.label,
                  enabled: item.enabled,
                  focusable: item.enabled,
                  focused: _focus.hasFocus && active == item.id,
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
                ),
            ],
          ),
        ),
      ),
    );
  }
}
