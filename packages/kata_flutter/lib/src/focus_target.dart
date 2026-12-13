part of '../kata_flutter.dart';

/// A single action for a focus region. The builder draws presentation only.
/// Select, Enter, Space, pointer and accessibility share one activation.
/// Leave arrow handling to the enclosing region.
class KataFocusTarget extends StatelessWidget {
  const KataFocusTarget({
    super.key,
    required this.label,
    required this.onActivate,
    required this.builder,
    this.hint,
  });

  final String label;
  final String? hint;

  /// Null disables the action and removes its traversal stop.
  final VoidCallback? onActivate;
  final Widget Function(BuildContext context, {required bool focused}) builder;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: onActivate != null,
      includeSemantics: false,
      onKeyEvent: _handleKey,
      child: Builder(builder: _buildTarget),
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.select &&
        event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && node.canRequestFocus) {
      onActivate?.call();
    }
    return KeyEventResult.handled;
  }

  Widget _buildTarget(BuildContext context) {
    final node = Focus.of(context);
    final enabled = node.canRequestFocus && onActivate != null;
    void activate() {
      if (!node.canRequestFocus) {
        return;
      }
      node.requestFocus();
      onActivate?.call();
    }

    return Semantics(
      button: true,
      label: label,
      hint: enabled ? hint : null,
      enabled: enabled,
      focusable: enabled,
      focused: node.hasPrimaryFocus,
      excludeSemantics: true,
      onTap: enabled ? activate : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? activate : null,
        child: builder(context, focused: node.hasPrimaryFocus),
      ),
    );
  }
}
