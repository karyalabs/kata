part of '../kata.dart';

/// A named action, such as `tile.refresh`, that a person or agent can run.
///
/// [shortcut] is display text such as `Ctrl+R`; bindings decide which keys
/// trigger it. A disabled command stays listed but cannot run.
final class Command implements Item {
  const Command(
    this.id,
    this.label, {
    this.description,
    this.shortcut,
    this.enabled = true,
  });

  @override
  final String id;
  @override
  final String label;
  @override
  final String? description;
  final String? shortcut;
  @override
  final bool enabled;

  Choice get _choice =>
      Choice(id, label, enabled: enabled, description: description);

  JsonMap _toJson() => {
    'id': id,
    'label': label,
    'description': ?description,
    'shortcut': ?shortcut,
    if (!enabled) 'enabled': false,
  };

  @override
  bool operator ==(Object other) =>
      other is Command &&
      other.id == id &&
      other.label == label &&
      other.description == description &&
      other.shortcut == shortcut &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, label, description, shortcut, enabled);

  @override
  String toString() => 'Command($id)';
}

/// The registered commands and the last one that ran.
final class CommandsState {
  CommandsState._(Iterable<Command> commands, this.revision, this.lastRun)
    : commands = List.unmodifiable(commands),
      _byId = {for (final command in commands) command.id: command};

  /// In display order.
  final List<Command> commands;
  final Map<String, Command> _byId;
  final int revision;

  /// The ID of the most recent successful run, if any.
  final String? lastRun;

  /// The command with [id], or null if none is registered.
  Command? operator [](String id) => _byId[id];
}

/// A request to [Commands].
sealed class CommandsIntent extends KataIntent {
  const CommandsIntent();
}

/// Runs the command [id]. The host performs the effect when it sees an
/// accepted transition; kata only decides whether the command may run.
final class RunCommand extends CommandsIntent {
  const RunCommand(this.id);

  final String id;

  @override
  String get type => 'commands.run';

  @override
  JsonMap get _fields => {'id': id};
}

const _commandsIntentTypes = <Type, String>{RunCommand: 'commands.run'};

final _commandsIntentDecoders = <String, _IntentDecoder>{
  'commands.run': (body) => body.done(RunCommand(body.id())),
};

/// A registry of named actions with availability, a searchable palette and
/// agent grants.
///
/// Run a command with `apply(RunCommand(id))`. Each successful run advances
/// the revision and records [CommandsState.lastRun], so every run is one
/// accepted transition the host can act on:
///
/// ```dart
/// final commands = Commands([
///   const Command('tile.refresh', 'Refresh tile', shortcut: 'Ctrl+R'),
///   const Command('board.edit', 'Edit board'),
/// ]);
/// commands.transitions.listen((event) {
///   if (event.intent case RunCommand(:final id) when event.result.isAccepted) {
///     perform(id);
///   }
/// });
/// ```
final class Commands
    with _Transitions<CommandsState, CommandsIntent>
    implements Interaction<CommandsState, CommandsIntent> {
  /// Throws [ArgumentError] for blank or duplicate IDs.
  Commands(Iterable<Command> commands) {
    _state = CommandsState._(_validateCommands(commands), 0, null);
  }

  late CommandsState _state;
  final _palettes = <PickerController>[];

  @override
  CommandsState get state => _state;

  @override
  int get revision => _state.revision;

  /// Returns [ResultCode.unknown] for an unregistered ID and
  /// [ResultCode.disabled] for a disabled command.
  @override
  ResultCode apply(CommandsIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    _checkOrigin(origin);
    final before = _state;
    final result = switch (intent) {
      RunCommand(:final id) => _run(id),
    };
    return _emit(before, intent, origin, result);
  }

  ResultCode _run(String id) {
    final command = _state[id];
    if (command == null) {
      return ResultCode.unknown;
    }
    if (!command.enabled) {
      return ResultCode.disabled;
    }
    _state = CommandsState._(_state.commands, _state.revision + 1, id);
    return ResultCode.changed;
  }

  /// Replace the registry in one transition with no intent, for example to
  /// change availability. Identical commands keep the revision. Palettes
  /// are updated, and grants close.
  ///
  /// Throws [StateError] from an observer of this registry or of one of its
  /// palettes, before anything changes. To refresh availability as a palette
  /// opens, do so before applying [OpenPicker].
  ResultCode replaceCommands(Iterable<Command> commands) {
    _checkAllWritable();
    final before = _state;
    final next = _validateCommands(commands);
    if (_sameList(before.commands, next)) {
      return _emit(before, null, Origin.app, ResultCode.unchanged);
    }
    _state = CommandsState._(next, before.revision + 1, before.lastRun);
    final choices = [for (final command in next) command._choice];
    return _emit(
      before,
      null,
      Origin.app,
      ResultCode.changed,
      updateDependents: () {
        for (final palette in [..._palettes]) {
          if (!palette.isDisposed) {
            palette.replaceItems(choices);
          }
        }
      },
    );
  }

  /// A command-mode picker over these commands. Committing a result runs
  /// it with the commit's origin. The palette follows [replaceCommands] and
  /// is disposed with this registry.
  PickerController palette() {
    _checkWritable();
    final picker = PickerController([
      for (final command in _state.commands) command._choice,
    ], mode: PickerMode.command);
    _palettes.add(picker);
    picker.transitions.listen((event) {
      final id = event.committed;
      if (id == null || isDisposed) {
        return;
      }
      final run = RunCommand(id);
      if (event.origin == Origin.agent) {
        // The palette's grant has already allowed this commit.
        _applyAsAgent(run);
      } else {
        apply(run, origin: event.origin);
      }
    }, onDone: () => _palettes.remove(picker));
    return picker;
  }

  /// Lets an agent see and run only the [allowed] commands. See [Grant].
  Grant grant({required Iterable<String> allowed}) {
    final ids = allowed.toSet();
    return _ControllerGrant<CommandsState, CommandsIntent>(
      this,
      kind: 'commands',
      itemsKey: 'commands',
      items: (state) => state.commands,
      family: _commandsIntentTypes,
      intents: const {RunCommand},
      visible: ids,
      writable: ids,
      targets: (state, intent) => switch (intent) {
        RunCommand(:final id) => [id],
      },
      view: (state, visible) => {
        'commands': [
          for (final command in state.commands)
            if (visible.contains(command.id)) command._toJson(),
        ],
      },
    );
  }

  /// Disposes this registry and its palettes. Safe to call again.
  @override
  void dispose() {
    if (isDisposed) {
      return;
    }
    _checkAllWritable();
    for (final palette in [..._palettes]) {
      palette.dispose();
    }
    super.dispose();
  }

  // A change that reaches the palettes must not stop halfway.
  void _checkAllWritable() {
    _checkWritable();
    for (final palette in _palettes) {
      if (!palette.isDisposed) {
        palette._checkWritable();
      }
    }
  }
}

List<Command> _validateCommands(Iterable<Command> commands) {
  final seen = <String>{};
  final result = <Command>[];
  for (final command in commands) {
    if (command.id.trim().isEmpty) {
      throw ArgumentError.value(command.id, 'commands', 'Blank command ID');
    }
    if (!seen.add(command.id)) {
      throw ArgumentError.value(command.id, 'commands', 'Duplicate ID');
    }
    result.add(command);
  }
  return result;
}

bool _sameList<T>(List<T> a, List<T> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) {
      return false;
    }
  }
  return true;
}
