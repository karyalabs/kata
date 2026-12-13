import 'dart:async';

import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';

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

/// A collection with one keyboard stop.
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
    this.typeahead = false,
  }) : itemExtent = null;

  /// Build only the viewport and cache of a bounded, scrollable list.
  ///
  /// Give the list finite width and height. Every item, including disabled
  /// choices and any spacing, occupies [itemExtent] logical pixels. The
  /// controller still holds the full collection.
  const KataList.lazy({
    super.key,
    required this.controller,
    required this.itemBuilder,
    required double itemExtent,
    this.axis = Axis.vertical,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
    this.typeahead = false,
  }) : assert(itemExtent > 0 && itemExtent < double.infinity),
       itemExtent = itemExtent;

  /// Null for the eager constructor, where the host supplies scrolling.
  final double? itemExtent;
  final SelectionController controller;
  final ChoiceBuilder itemBuilder;
  final bool autofocus;

  /// Type a label prefix to move the active row. Space still activates it.
  /// Leave disabled when the host owns printable-key shortcuts.
  final bool typeahead;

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

class _KataListState extends State<KataList> {
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;

  final _defaultFocus = FocusNode(debugLabel: 'KataList');
  final _rows = <String, GlobalKey>{};
  final _scroll = ScrollController(keepScrollOffset: false);
  final _indices = <String, int>{};
  double? _viewport;
  bool _revealPending = false;
  late StreamSubscription<Transition> _subscription;
  ListTypeahead? _typeahead;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _indexRows() {
    _indices.clear();
    _rows.clear();
    if (widget.itemExtent != null) {
      for (final (index, item) in widget.controller.state.items.indexed) {
        _indices[item.id] = index;
      }
    }
  }

  void _listen() {
    _indexRows();
    _subscription = widget.controller.events.listen((event) {
      if (event.outcome != Outcome.changed) {
        return;
      }
      final replaced = !identical(event.before.items, event.after.items);
      if (replaced && widget.itemExtent != null) {
        _indexRows();
      } else if (replaced) {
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
      final extent = widget.itemExtent;
      if (extent != null) {
        final index = _indices[id];
        if (index != null && _scroll.hasClients) {
          _revealIndex(index, extent);
          _revealInParent(context);
        }
        return;
      }

      final row = _rows[id]?.currentContext;
      if (row == null) {
        return;
      }

      _revealInParent(row);
    });
  }

  // Scroll offsets follow logical item order even for a horizontal RTL rail.
  void _revealIndex(int index, double extent) {
    final position = _scroll.position;
    final start = index * extent;
    final end = start + extent;
    final viewport = position.viewportDimension;
    if (start < position.pixels || extent > viewport) {
      _scroll.jumpTo(start);
    } else if (end > position.pixels + viewport) {
      _scroll.jumpTo(end - viewport);
    }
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
        oldWidget.typeahead != widget.typeahead) {
      _typeahead = null;
    }
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      _listen();
    } else if (oldWidget.itemExtent != widget.itemExtent) {
      _indexRows();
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
    _scroll.dispose();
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
    final search = _typeahead ??= ListTypeahead(widget.controller);
    return search.handle(character, timestamp: event.timeStamp)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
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

    Widget buildRow(BuildContext context, Choice item) {
      return Semantics(
        key: widget.itemExtent == null
            ? _rows.putIfAbsent(item.id, GlobalKey.new)
            : ValueKey(item.id),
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
      );
    }

    final list = CallbackShortcuts(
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
              final outcome = controller.move(
                edge ? delta * controller.state.items.length : delta,
                extend: shift && !opensItem,
                origin: Origin.keyboard,
              );
              // A touch scroll may have hidden the cursor at a logical edge.
              if (widget.itemExtent != null && outcome != Outcome.changed) {
                _revealActive();
              }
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

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        // Metrics can change during a drag. Only a resize should move focus
        // back into view without an explicit navigation request.
        final viewport = notification.metrics.viewportDimension;
        if (notification.depth == 0 && _viewport != viewport) {
          _viewport = viewport;
          if (_focus.hasFocus) {
            _revealActive();
          }
        }
        return false;
      },
      child: ListView.builder(
        controller: _scroll,
        scrollDirection: widget.axis,
        padding: EdgeInsets.zero,
        itemExtent: extent,
        itemCount: state.items.length,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? _indices[key.value] : null,
        itemBuilder: (context, index) => buildRow(context, state.items[index]),
      ),
    );
  }
}
