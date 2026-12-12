import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/lab_button.dart';
import 'package:kata_lab/picker_view.dart';

/// A modal host. Only the lab knows what a command ID is allowed to do.
class CommandPalette extends StatefulWidget {
  const CommandPalette({
    super.key,
    required this.colors,
    required this.onToggleTheme,
    required this.onClearEvents,
  });

  final Palette colors;
  final VoidCallback onToggleTheme;
  final VoidCallback onClearEvents;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  final _portal = OverlayPortalController();
  final _picker = PickerController(const [
    Choice('theme', 'Toggle theme'),
    Choice('export', 'Export events', enabled: false),
    Choice('clear', 'Clear recent events'),
  ], mode: PickerMode.command);

  @override
  void initState() {
    super.initState();
    _picker.events.listen(_handleTransition);
  }

  void _handleTransition(PickerTransition event) {
    if (event.before.isOpen != event.after.isOpen) {
      if (event.after.isOpen) {
        _portal.show();
      } else {
        _portal.hide();
      }
    }

    switch (event.command) {
      case 'theme':
        widget.onToggleTheme();
      case 'clear':
        widget.onClearEvents();
    }
  }

  @override
  void dispose() {
    _picker.dispose();
    super.dispose();
  }

  Widget _dialog(BuildContext context, PickerParts parts) {
    return BlockSemantics(
      child: Stack(
        children: [
          ModalBarrier(
            color: const Color(0x88000000),
            semanticsLabel: 'Dismiss commands',
            onDismiss: () => _picker.dismiss(origin: Origin.pointer),
          ),
          SafeArea(
            child: Padding(
              padding:
                  MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16),
              child: Center(child: _panel(parts)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(PickerParts parts) {
    final colors = widget.colors;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Command palette',
      child: FocusScope(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                _picker.dismiss(origin: Origin.keyboard),
          },
          child: TextFieldTapRegion(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border.all(color: colors.rule),
              ),
              child: _contents(parts),
            ),
          ),
        ),
      ),
    );
  }

  Widget _contents(PickerParts parts) {
    final colors = widget.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text('Run a command', style: heading(22))),
              LabButton(
                colors: colors,
                label: 'Close commands',
                onTap: _picker.dismiss,
                child: const Text('Close'),
              ),
            ],
          ),
        ),
        ColoredBox(color: colors.panel, child: parts.input!),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: _picker.state.visible.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No matching commands'),
                  )
                : parts.options!,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = PickerView(widget.colors, disabledLabel: 'Unavailable');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Command palette', style: heading(28)),
        const SizedBox(height: 8),
        Text(
          'Run a local action once. Tab stays inside the dialog. Escape cancels.',
          style: view.muted,
        ),
        const SizedBox(height: 16),
        KataPicker(
          controller: _picker,
          label: 'Lab commands',
          dismissOnExit: false,
          triggerBuilder: (_, {required focused}) =>
              view.trigger('Open commands', 'Run', focused: focused),
          inputBuilder: view.input,
          itemBuilder: view.row,
          builder: (_, parts) => OverlayPortal(
            controller: _portal,
            overlayChildBuilder: (context) => _dialog(context, parts),
            child: parts.trigger,
          ),
        ),
      ],
    );
  }
}
