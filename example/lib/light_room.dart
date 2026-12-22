import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:kata/recording.dart';

/// Where each scene puts each lamp, in percent.
const _scenes = <String, Map<String, double>>{
  'dinner': {'ceiling': 45, 'reading': 15, 'floor': 70},
  'film': {'ceiling': 0, 'reading': 0, 'floor': 20},
  'morning': {'ceiling': 90, 'reading': 60, 'floor': 40},
};

/// A room with three lamps, built from five small Kata controllers.
///
/// Nothing here knows about Flutter. A finger, a key, a screen reader, the
/// scripted agent and a replay all send the same intents.
class LightRoom {
  LightRoom() {
    _recorder = KataRecorder(_controllers);
    scenes.transitions.listen((event) {
      final lamps = _scenes[event.after.lastRun];
      if (event.result == ResultCode.changed && lamps != null) {
        lamps.forEach((id, value) => light.apply(SetLevel(id, value)));
      }
    });
  }

  /// Where the lamps stand and how far each one reaches.
  final plan = FreeArrangement(
    width: 360,
    height: 240,
    minExtent: 72,
    items: const [
      FreeItem(
        id: 'ceiling',
        label: 'Ceiling lamp',
        placement: FreePlacement(x: 104, y: 20, width: 150, height: 150),
      ),
      FreeItem(
        id: 'reading',
        label: 'Reading lamp',
        placement: FreePlacement(x: 16, y: 122, width: 96, height: 96),
      ),
      FreeItem(
        id: 'floor',
        label: 'Floor lamp',
        placement: FreePlacement(x: 236, y: 116, width: 112, height: 112),
      ),
    ],
  );

  /// How bright each lamp is.
  final light = Level([
    for (final (id, label, value) in [
      ('ceiling', 'Ceiling lamp', 60.0),
      ('reading', 'Reading lamp', 80.0),
      ('floor', 'Floor lamp', 35.0),
    ])
      LevelItem(
        id: id,
        label: label,
        value: value,
        max: 100,
        step: 5,
        unit: '%',
      ),
  ], describe: (item, value) => value == 0 ? 'off' : item.textFor(value));

  final scenes = Commands(const [
    Command('dinner', 'Dinner', shortcut: '1'),
    Command('film', 'Film', shortcut: '2'),
    Command('morning', 'Morning', shortcut: '3'),
  ]);

  /// The order the scenes are listed in.
  late final order = Arrangement.list(scenes.state.commands);

  late final _controllers = <String, Interaction<Object?, KataIntent>>{
    'plan': plan,
    'light': light,
    'scenes': scenes,
    'order': order,
  };

  late final KataRecorder _recorder;

  /// Everything that has happened in this room.
  KataRecording get recording => _recorder.recording;

  /// Puts back whatever is still held, so a recording taken now does not end
  /// with an item in the air.
  void letGo() {
    if (plan.state.grabbed != null) {
      plan.apply(const Cancel());
    }
    if (light.state.grabbed != null) {
      light.apply(const Cancel());
    }
    if (order.state.grabbed != null) {
      order.apply(const Cancel());
    }
  }

  /// Repeats [recording], made in another room, in this new one.
  KataReplayer replayer(KataRecording recording) =>
      KataReplayer(recording, _controllers);

  /// What a model would do when asked to "make it a bit cosier", as a fixed
  /// script. It reads the same JSON a model would and may dim two lamps. The
  /// reading lamp is yours: it can see that one, not change it.
  ///
  /// Returns what happened, for the person to read.
  String askAgent() {
    final session = AgentSession(
      grants: {
        'light': light.grant(
          visible: [for (final lamp in light.state.items) lamp.id],
          writable: const ['ceiling', 'floor'],
        ),
      },
    );
    try {
      String dim(String id) {
        final item = light.state[id]!;
        final result = session.apply({
          'format': 'kata.agent',
          'version': 1,
          'revision': light.revision,
          'body': {
            'session': session.id,
            'grant': 'light',
            'intent': {'type': 'level.step', 'id': id, 'by': -4},
          },
        });
        final name = item.label.split(' ').first;
        return switch (result.code) {
          ResultCode.denied => '$name is yours, so denied.',
          ResultCode.unavailable => 'You are holding $name, so it waited.',
          _ => '$name ${light.textFor(item, light.state.valueOf(id)!)}.',
        };
      }

      return 'Agent: ${['ceiling', 'floor', 'reading'].map(dim).join(' ')}';
    } finally {
      session.revoke();
    }
  }

  void dispose() {
    _recorder.stop();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
  }
}
