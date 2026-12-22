import 'dart:convert';

import 'package:kata/kata.dart';
import 'package:kata/recording.dart';
import 'package:test/test.dart';

void main() {
  Arrangement board({int columns = 4}) {
    final board = Arrangement.grid(
      columns: columns,
      tiles: const [
        ArrangementTile(
          id: 'weather',
          label: 'Weather',
          placement: GridPlacement(column: 0, row: 0),
        ),
      ],
    );
    addTearDown(board.dispose);
    return board;
  }

  SelectionController tasks() {
    final tasks = SelectionController(const [
      Choice('call', 'Call'),
      Choice('pay', 'Pay'),
    ]);
    addTearDown(tasks.dispose);
    return tasks;
  }

  Commands registry() {
    final commands = Commands(const [Command('board.edit', 'Edit board')]);
    addTearDown(commands.dispose);
    return commands;
  }

  test('should replay a saved session, including agent and host changes', () {
    final original = (board: board(), tasks: tasks());
    var now = Duration.zero;
    final recorder = KataRecorder({
      'board': original.board,
      'tasks': original.tasks,
    }, clock: () => now);

    original.board.apply(const Grab('weather'), origin: Origin.keyboard);
    now = const Duration(milliseconds: 1500);
    original.board.apply(const Nudge(dx: -1), origin: Origin.keyboard);
    original.tasks.grant(
        visible: ['call', 'pay'],
        writable: ['call', 'pay'],
        intents: {Select, UpdateMembership},
      )
      ..apply(const Select('call'), revision: 0)
      ..apply(UpdateMembership({'pay': true}), revision: 1);
    original.tasks.replaceItems(const [Choice('pay', 'Pay')]);

    final saved = jsonEncode(kataRecordingFormat.encode(recorder.stop()));
    final recording = kataRecordingFormat.decode(jsonDecode(saved)).body;
    expect(jsonEncode(kataRecordingFormat.encode(recording)), saved);
    expect(recording.steps[1].elapsed, const Duration(milliseconds: 1500));
    expect(recording.steps[1].result, ResultCode.unchanged);
    expect(recording.steps.last.isHostChange, isTrue);

    final fresh = tasks();
    final report = replay(recording, {
      'board': board(),
      'tasks': fresh,
    }, onHostChange: (_) => fresh.replaceItems(const [Choice('pay', 'Pay')]));
    expect(report.divergences, isEmpty);
    expect(report.isMatch, isTrue);
    expect(report.steps[2].actual!.origin, Origin.agent);
    expect(fresh.state.selected, {'pay'});

    final withoutHost = replay(recording, {'board': board(), 'tasks': tasks()});
    expect(withoutHost.skipped.single.expected.isHostChange, isTrue);
    expect(withoutHost.isMatch, isFalse);
  });

  test('should report where a replay stops behaving the same', () {
    final original = board();
    final recorder = KataRecorder({'board': original});
    original
      ..apply(const Grab('weather'))
      ..apply(const Nudge(dx: 3))
      ..apply(const Drop());

    final replayer = KataReplayer(recorder.stop(), {
      'board': board(columns: 2),
    });
    expect(replayer.step()!.status, ReplayStatus.matched);
    expect(replayer.next!.intent, const Nudge(dx: 3));

    final diverged = replayer.step()!;
    expect(diverged.expected.result, ResultCode.changed);
    expect(diverged.actual!.result, ResultCode.unchanged);

    replayer.step();
    expect(replayer.step(), isNull);
    expect(replayer.report.divergences, [diverged]);
  });

  test('should run a command once when its palette commit is replayed', () {
    const share = [Command('board.share', 'Share board')];
    final original = registry();
    final palette = original.palette();
    final recorder = KataRecorder({'commands': original, 'palette': palette});
    palette
      ..apply(const OpenPicker())
      ..apply(const Commit());
    original.replaceCommands(share);

    final recording = recorder.stop();
    final [_, commit, replacement] = recording.steps;
    expect(commit.intent, const Commit('board.edit'));
    expect(commit.effects.single.intent, const RunCommand('board.edit'));
    expect(replacement.controller, 'commands');
    expect(replacement.effects.single.controller, 'palette');

    final fresh = registry();
    final runs = <String>[];
    fresh.transitions.listen((event) {
      if (event.intent case RunCommand(:final id)) {
        runs.add(id);
      }
    });
    final report = replay(recording, {
      'commands': fresh,
      'palette': fresh.palette(),
    }, onHostChange: (_) => fresh.replaceCommands(share));
    expect(report.isMatch, isTrue);
    expect(runs, ['board.edit']);
  });

  test('should repeat an agent grab that a person takes over', () {
    final original = board();
    final recorder = KataRecorder({'board': original});
    final grant = original.grant(visible: ['weather'], writable: ['weather']);
    void agent(ArrangementIntent intent) =>
        grant.apply(intent, revision: original.revision);
    agent(const Grab('weather'));
    agent(const Nudge(dy: 1));
    original.apply(const Nudge(dy: 1), origin: Origin.pointer);
    agent(const Cancel());
    original.apply(const Drop(), origin: Origin.pointer);

    final fresh = board();
    expect(replay(recorder.stop(), {'board': fresh}).isMatch, isTrue);
    expect(fresh.state.tiles, original.state.tiles);
    expect(fresh.state.announcement, original.state.announcement);
  });

  test('should repeat what agents did and nothing they were refused', () {
    ({Commands commands, Arrangement board, Grant grant}) connected() {
      final commands = registry();
      final arrangement = board();
      final grant = arrangement.grant(
        visible: ['weather'],
        writable: ['weather'],
      );
      // This command stops the agent.
      commands.transitions.listen((_) => grant.revoke());
      return (commands: commands, board: arrangement, grant: grant);
    }

    final original = connected();
    final recorder = KataRecorder({
      'commands': original.commands,
      'board': original.board,
    });
    final blind = original.board.grant(visible: const []);
    original.grant
      ..apply(const Nudge(dy: 1, id: 'weather'), revision: 0)
      ..apply(const Grab('weather'), revision: 1);
    expect(
      blind.apply(const Cancel(), revision: 2),
      ResultCode.unavailable,
      reason: 'it cannot see what is held',
    );
    original.grant.apply(const Grab(' '), revision: 2);
    original.commands.apply(const RunCommand('board.edit'));

    final saved = jsonEncode(kataRecordingFormat.encode(recorder.stop()));
    final fresh = connected();
    final report = replay(kataRecordingFormat.decode(jsonDecode(saved)).body, {
      'commands': fresh.commands,
      'board': fresh.board,
    });
    expect(report.isMatch, isTrue, reason: '${report.divergences}');
    expect(fresh.board.state.grabbed, isNull);
    expect(fresh.board.state.tiles, original.board.state.tiles);
  });

  test('should keep a run as its own step without its palette', () {
    final commands = registry();
    final recorder = KataRecorder({'commands': commands});
    commands.palette()
      ..apply(const OpenPicker())
      ..apply(const Commit());

    final step = recorder.stop().steps.single;
    expect(step.intent, const RunCommand('board.edit'));
  });

  test('should refuse to replay a recording that dropped steps', () {
    final original = tasks();
    final recorder = KataRecorder({'tasks': original}, maxSteps: 2);
    for (final id in ['call', 'pay', 'call']) {
      original.apply(Toggle(id));
    }

    final recording = recorder.stop();
    expect(recording.steps.map((step) => step.intent), const [
      Toggle('pay'),
      Toggle('call'),
    ]);
    expect(recording.dropped, 1);
    expect(recording.isComplete, isFalse);
    expect(() => replay(recording, {'tasks': tasks()}), throwsArgumentError);
  });
}
