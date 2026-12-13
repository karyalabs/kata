import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/main.dart';

const _keys = {
  'a': LogicalKeyboardKey.keyA,
  'm': LogicalKeyboardKey.keyM,
  'Meta': LogicalKeyboardKey.metaLeft,
  'Control': LogicalKeyboardKey.controlLeft,
  'Shift': LogicalKeyboardKey.shiftLeft,
  'Enter': LogicalKeyboardKey.enter,
  'NumpadEnter': LogicalKeyboardKey.numpadEnter,
  'Space': LogicalKeyboardKey.space,
  'ArrowDown': LogicalKeyboardKey.arrowDown,
  'ArrowUp': LogicalKeyboardKey.arrowUp,
  'Home': LogicalKeyboardKey.home,
  'End': LogicalKeyboardKey.end,
};

Future<void> _press(
  WidgetTester tester,
  String shortcut, {
  required bool repeat,
}) async {
  final keys = shortcut.split('+').map((name) => _keys[name]!).toList();
  for (final key in keys) {
    final character = key.keyLabel.length == 1
        ? key.keyLabel.toLowerCase()
        : null;
    await tester.sendKeyDownEvent(key, character: character);
  }
  if (repeat) {
    await tester.sendKeyRepeatEvent(keys.last);
  }
  for (final key in keys.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pumpAndSettle();
}

void main() {
  final fixture = File('test/fixtures/list_keyboard.json');
  final scenarios = jsonDecode(fixture.readAsStringSync()) as List<Object?>;
  for (final scenario in scenarios.cast<Map<String, Object?>>()) {
    testWidgets(scenario['name']! as String, (tester) async {
      await tester.pumpWidget(const Lab());
      await tester.pumpAndSettle();
      final list = tester.widget<KataList>(find.byType(KataList));
      final steps = scenario['steps']! as List<Object?>;
      for (final step in steps.cast<Map<String, Object?>>()) {
        final key = step['key']! as String;
        await _press(tester, key, repeat: step['repeat'] == true);

        final state = list.controller.state;
        expect(state.active, step['active'], reason: key);
        expect(state.anchor, step['anchor'], reason: key);
        expect(state.revision, step['revision'], reason: key);
        expect(state.selected.toList(), step['selected'], reason: key);
        final active = state.items.singleWhere((row) => row.id == state.active);
        final row = find.descendant(
          of: find.byType(KataList),
          matching: find.text(active.label),
        );
        expect(
          Focus.of(tester.element(row)).hasPrimaryFocus,
          isTrue,
          reason: key,
        );
      }
    });
  }
}
