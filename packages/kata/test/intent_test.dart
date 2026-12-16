import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  test('focus and selection intents round-trip through kata.intent', () {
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
