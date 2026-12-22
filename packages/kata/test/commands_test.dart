import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  late Commands commands;
  late List<String> performed;
  setUp(() {
    commands = Commands([
      const Command('tile.refresh', 'Refresh tile', shortcut: 'Ctrl+R'),
      const Command('board.edit', 'Edit board'),
      const Command('board.share', 'Share board', enabled: false),
    ]);
    performed = [];
    commands.transitions.listen((event) {
      if (event.intent case RunCommand(:final id)
          when event.result.isAccepted) {
        performed.add(id);
      }
    });
    addTearDown(commands.dispose);
  });

  test('should run enabled commands and refuse the rest', () {
    expect(commands.apply(const RunCommand('board.edit')), ResultCode.changed);
    expect(commands.state.lastRun, 'board.edit');
    expect(commands.revision, 1);

    expect(
      commands.apply(const RunCommand('board.share')),
      ResultCode.disabled,
    );
    expect(commands.apply(const RunCommand('nope')), ResultCode.unknown);
    expect(performed, ['board.edit']);
  });

  test('should run a command committed in the palette', () {
    final palette = commands.palette();
    palette
      ..apply(const OpenPicker(), origin: Origin.keyboard)
      ..apply(const Search('edit'), origin: Origin.keyboard)
      ..apply(const Commit(), origin: Origin.keyboard);
    expect(performed, ['board.edit']);

    commands.replaceCommands([const Command('board.share', 'Share board')]);
    expect(palette.state.items.single.id, 'board.share');
    commands.dispose();
    expect(palette.isDisposed, isTrue);
  });

  test('should refuse a replacement from a palette observer whole', () {
    final palette = commands.palette();
    palette.transitions.listen((_) {
      expect(() => commands.replaceCommands(const []), throwsStateError);
    });
    palette.apply(const OpenPicker());
    expect(commands.state.commands, hasLength(3));
    expect(commands.revision, 0);
  });

  test('should let an agent run only allowed commands', () {
    final grant = commands.grant(allowed: ['tile.refresh']);
    expect(grant.view(), {
      'commands': [
        {'id': 'tile.refresh', 'label': 'Refresh tile', 'shortcut': 'Ctrl+R'},
      ],
    });
    expect(
      grant.apply(const RunCommand('board.edit'), revision: 0),
      ResultCode.denied,
    );
    expect(
      grant.apply(const RunCommand('tile.refresh'), revision: 0),
      ResultCode.changed,
    );
    expect(performed, ['tile.refresh']);
  });

  test('should run what an agent commits in a palette it was granted', () {
    final palette = commands.palette();
    final grant = palette.grant(
      visible: ['tile.refresh'],
      writable: ['tile.refresh'],
    );
    grant.apply(const OpenPicker(), revision: palette.revision);

    expect(
      grant.apply(const Commit('board.edit'), revision: palette.revision),
      ResultCode.denied,
    );
    expect(
      grant.apply(const Commit('tile.refresh'), revision: palette.revision),
      ResultCode.changed,
    );
    expect(performed, ['tile.refresh']);

    palette.dispose();
    expect(commands.replaceCommands(const []), ResultCode.changed);
  });
}
