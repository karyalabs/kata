import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  test('every intent family round-trips through kata.intent', () {
    final intents = <KataIntent>[
      const MoveFocus(FocusDirection.left),
      const FocusOn('weather'),
      const Blur(),
      const Highlight('a'),
      const Select('a'),
      const Deselect('a'),
      const Toggle('a'),
      const Extend('a'),
      const MoveActive(by: -3, extend: true, countDisabled: true),
      const ClearSelection(),
      const SelectAll(),
      SetSelection(['a', 'b']),
      UpdateMembership({'a': true, 'b': false}),
      const OpenPicker(),
      const DismissPicker(),
      const Search('orb'),
      const Commit(),
      const Commit('a'),
      const RemoveTag('a'),
      const MoveGroup(by: 2, countEmpty: true),
      const HighlightChoice(groupId: 'draft', itemId: 'a'),
      const RunCommand('tile.refresh'),
      const Grab('weather'),
      const Nudge(dx: 1, dy: -1),
      const Nudge(dy: 1, id: 'weather'),
      const Resize(dw: 2),
      const Resize(dh: 1, id: 'weather'),
      const Drop(),
      const Cancel(),
      const MoveBy(dx: 12.5, dy: -4),
      const MoveBy(dx: 1, id: 'moon'),
      const MoveTo(200, 40.5),
      const MoveTo(200, 40, width: 80, id: 'moon'),
      const ScaleBy(1.25),
      const ScaleBy(0.5, id: 'moon'),
      const SetLevel('sleep', 7.5),
      const StepLevel('sleep', -2),
    ];
    for (final intent in intents) {
      final json = kataIntentFormat.encode(intent);
      expect(json['format'], 'kata.intent');
      expect(kataIntentFormat.decode(json).body, intent);

      final fields = {...intent.toJson()}..remove('type');
      expect(KataIntent.schemas[intent.type]!.validate(fields), isEmpty);
    }
    expect(KataIntent.schemas.keys.toSet(), {
      for (final intent in intents) intent.type,
    });
  });

  test('a whole number may be written as a double', () {
    expect(
      KataIntent.fromJson({'type': 'arrangement.nudge', 'dx': 1.0}),
      const Nudge(dx: 1),
    );
  });

  test('decoding rejects unknown types, extra fields and blank IDs', () {
    for (final body in [
      {'type': 'selection.teleport', 'id': 'a'},
      {'type': 'selection.toggle', 'id': 'a', 'extra': 1},
      {'type': 'selection.toggle', 'id': ' '},
      {'type': 'focus.move', 'direction': 'sideways'},
      {'type': 'picker.commit', 'id': null},
      {'type': 'arrangement.nudge', 'dx': 1.5},
    ]) {
      expect(() => KataIntent.fromJson(body), throwsA(isA<DecodeException>()));
    }
  });
}
