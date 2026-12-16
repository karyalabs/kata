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
    ];
    for (final intent in intents) {
      final json = kataIntentFormat.encode(intent);
      expect(json['format'], 'kata.intent');
      expect(kataIntentFormat.decode(json).body, intent);
    }
  });

  test('decoding rejects unknown types, extra fields and blank IDs', () {
    for (final body in [
      {'type': 'selection.teleport', 'id': 'a'},
      {'type': 'selection.toggle', 'id': 'a', 'extra': 1},
      {'type': 'selection.toggle', 'id': ' '},
      {'type': 'focus.move', 'direction': 'sideways'},
    ]) {
      expect(() => KataIntent.fromJson(body), throwsA(isA<DecodeException>()));
    }
  });
}
