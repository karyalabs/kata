import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';

part 'src/picker.dart';

/// The host draws the item. Kata owns gestures and accessibility for this slot.
typedef ChoiceBuilder =
    Widget Function(
      BuildContext context,
      Choice item, {
      required bool active,
      required bool selected,
    });

/// A vertical, non-virtualized multi-select with one keyboard stop.
///
/// The caller owns the controller. Row content must be presentational.
class KataList extends StatefulWidget {
  const KataList({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.autofocus = false,
  });

  final SelectionController controller;
  final ChoiceBuilder itemBuilder;
  final bool autofocus;

  @override
  State<KataList> createState() => _KataListState();
}

class _KataListState extends State<KataList> {
  final _focus = FocusNode(debugLabel: 'KataList');
  late StreamSubscription<Transition> _subscription;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _subscription = widget.controller.events.listen((event) {
      if (event.outcome == Outcome.changed) setState(() {});
    });
  }

  @override
  void didUpdateWidget(KataList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      _listen();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _activate(String id, Origin origin, {bool extend = false}) {
    _focus.requestFocus();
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
    return CallbackShortcuts(
      bindings: {
        for (final (key, delta) in const [
          (LogicalKeyboardKey.arrowDown, 1),
          (LogicalKeyboardKey.arrowUp, -1),
          (LogicalKeyboardKey.home, -1),
          (LogicalKeyboardKey.end, 1),
        ])
          for (final shift in [false, true])
            SingleActivator(key, shift: shift): () {
              final edge =
                  key == LogicalKeyboardKey.home ||
                  key == LogicalKeyboardKey.end;
              controller.move(
                edge ? delta * state.items.length : delta,
                extend: shift,
                origin: Origin.keyboard,
              );
            },
        if (active != null)
          const SingleActivator(
            LogicalKeyboardKey.space,
            includeRepeats: false,
          ): () =>
              _activate(active, Origin.keyboard),
      },
      child: Focus(
        focusNode: _focus,
        autofocus: widget.autofocus,
        canRequestFocus: active != null,
        includeSemantics: false,
        onFocusChange: (_) => setState(() {}),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in state.items)
              Semantics(
                key: ValueKey(item.id),
                container: true,
                excludeSemantics: true,
                label: item.label,
                enabled: item.enabled,
                focusable: item.enabled,
                focused: _focus.hasFocus && active == item.id,
                selected: state.selected.contains(item.id),
                onTap: item.enabled
                    ? () => _activate(item.id, Origin.accessibility)
                    : null,
                child: MouseRegion(
                  cursor: item.enabled
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.forbidden,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: item.enabled
                        ? () => _activate(
                            item.id,
                            Origin.pointer,
                            extend: HardwareKeyboard.instance.isShiftPressed,
                          )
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
    );
  }
}
