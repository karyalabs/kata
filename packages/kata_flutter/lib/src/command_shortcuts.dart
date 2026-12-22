part of '../kata_flutter.dart';

/// Runs [Commands] from the keyboard while focus is inside [child].
///
/// A [Command.shortcut] is only display text, so the host binds keys
/// explicitly: [bindings] maps a command ID to the activator that runs it,
/// with [Origin.keyboard]. Give each activator to one command. A disabled,
/// unknown or disposed command lets the key reach ancestors, as if it were
/// not bound.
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

  /// The subtree in which the shortcuts apply.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final openPalette = onOpenPalette;
    return Shortcuts(
      shortcuts: {
        for (final MapEntry(key: id, value: activator) in bindings.entries)
          activator: _RunCommandIntent(id),
        ?paletteActivator: const _OpenPaletteIntent(),
      },
      child: Actions(
        actions: {
          _RunCommandIntent: _RunCommandAction(commands),
          if (openPalette != null)
            _OpenPaletteIntent: CallbackAction<_OpenPaletteIntent>(
              onInvoke: (_) => openPalette(),
            ),
        },
        child: child,
      ),
    );
  }
}

class _RunCommandIntent extends Intent {
  const _RunCommandIntent(this.id);

  final String id;
}

class _OpenPaletteIntent extends Intent {
  const _OpenPaletteIntent();
}

class _RunCommandAction extends Action<_RunCommandIntent> {
  _RunCommandAction(this.commands);

  final Commands commands;

  // A disabled action leaves the key event unhandled, so it propagates.
  @override
  bool isEnabled(_RunCommandIntent intent) =>
      !commands.isDisposed && (commands.state[intent.id]?.enabled ?? false);

  @override
  ResultCode invoke(_RunCommandIntent intent) =>
      commands.apply(RunCommand(intent.id), origin: Origin.keyboard);
}
