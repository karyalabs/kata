import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata_lab/identity.dart';

class LabButton extends StatefulWidget {
  const LabButton({
    required this.colors,
    required this.label,
    required this.onTap,
    required this.child,
    this.filled = false,
  });
  final Palette colors;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool filled;
  @override
  State<LabButton> createState() => _LabButtonState();
}

class _LabButtonState extends State<LabButton> {
  bool focused = false;
  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return CallbackShortcuts(
      bindings: {
        for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space])
          SingleActivator(key, includeRepeats: false): widget.onTap,
      },
      child: Focus(
        onFocusChange: (value) => setState(() => focused = value),
        child: Semantics(
          button: true,
          label: widget.label,
          excludeSemantics: true,
          onTap: widget.onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  border: Border.all(
                    width: 2,
                    color: focused ? colors.action : const Color(0),
                  ),
                ),
                child: ColoredBox(
                  color: widget.filled ? colors.ink : const Color(0),
                  child: Padding(
                    padding: EdgeInsets.all(widget.filled ? 12 : 4),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          color: widget.filled ? colors.paper : colors.ink,
                        ),
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
