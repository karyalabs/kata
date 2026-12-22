part of '../kata_flutter.dart';

/// Runs [Commands] from the keyboard while focus is inside [child].
///
/// A page often starts with nothing focused, and then its keys reach no one.
/// Set [autofocus] on the shortcuts of a whole page so they work at once.
///
/// A [Command.shortcut] is only display text, so the host binds keys
/// explicitly: [bindings] maps a command ID to the activator that runs it,
/// with [Origin.keyboard]. Give each activator to one command. A disabled,
/// unknown or disposed command lets the key reach ancestors, as if it were
/// not bound.
///
/// Shortcuts can be nested, each with its own registry: the innermost one
/// that binds a key and can run its command does.
///
/// ```dart
/// KataCommandShortcuts(
///   commands: commands,
///   bindings: {
///     'tile.refresh': SingleActivator(LogicalKeyboardKey.keyR, control: true),
///   },
///   paletteActivator: SingleActivator(LogicalKeyboardKey.keyK, meta: true),
///   onOpenPalette: showPalette,
///   child: board,
/// )
/// ```
class KataCommandShortcuts extends StatelessWidget {
  /// Binds [bindings] for [commands] around [child].
  const KataCommandShortcuts({
    super.key,
    required this.commands,
    required this.bindings,
    this.paletteActivator,
    this.onOpenPalette,
    this.autofocus = false,
    required this.child,
  }) : assert(
         (paletteActivator == null) == (onOpenPalette == null),
         'Pass paletteActivator and onOpenPalette together.',
       );

  /// The registry whose commands run.
  final Commands commands;

  /// Command ID to the keys that run it.
  final Map<String, ShortcutActivator> bindings;

  /// Keys that call [onOpenPalette], for example to show a picker built on
  /// [Commands.palette].
  final ShortcutActivator? paletteActivator;

  /// Opens the host's command palette.
  final VoidCallback? onOpenPalette;

  /// Whether the shortcuts take focus when nothing else in their scope has
  /// it. They are never a focus stop of their own.
  final bool autofocus;

  /// The subtree in which the shortcuts apply.
  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: {
      for (final MapEntry(key: id, value: activator) in bindings.entries)
        activator: _RunCommandIntent(commands, id),
      if ((paletteActivator, onOpenPalette) case (final keys?, final open?))
        keys: _OpenPaletteIntent(open),
    },
    child: Actions(
      actions: {
        _RunCommandIntent: _RunCommandAction(),
        _OpenPaletteIntent: CallbackAction<_OpenPaletteIntent>(
          onInvoke: (intent) => intent.open(),
        ),
      },
      child: autofocus ? _LastAutofocus(child: child) : child,
    ),
  );
}

/// Takes focus if nothing inside asked for it.
class _LastAutofocus extends StatefulWidget {
  const _LastAutofocus({required this.child});

  final Widget child;

  @override
  State<_LastAutofocus> createState() => _LastAutofocusState();
}

class _LastAutofocusState extends State<_LastAutofocus> {
  final _node = FocusNode(debugLabel: 'Kata shortcuts', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    // The first to ask gets it, and a text field asks after its first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (mounted) {
          FocusScope.of(context).autofocus(_node);
        }
      });
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, includeSemantics: false, child: widget.child);
}

// The intents carry all their action needs. The innermost Actions widget
// answers every intent of a type, also one from shortcuts further out, so an
// action with its own registry would run the wrong command.
class _RunCommandIntent extends Intent {
  const _RunCommandIntent(this.commands, this.id);

  final Commands commands;
  final String id;
}

class _OpenPaletteIntent extends Intent {
  const _OpenPaletteIntent(this.open);

  final VoidCallback open;
}

class _RunCommandAction extends Action<_RunCommandIntent> {
  // A disabled action leaves the key event unhandled, so it propagates.
  @override
  bool isEnabled(_RunCommandIntent intent) {
    final _RunCommandIntent(:commands, :id) = intent;
    return !commands.isDisposed && (commands.state[id]?.enabled ?? false);
  }

  @override
  ResultCode invoke(_RunCommandIntent intent) =>
      intent.commands.apply(RunCommand(intent.id), origin: Origin.keyboard);
}
