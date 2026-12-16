import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/command_palette.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/project_picker.dart';
import 'package:kata_lab/tag_picker.dart';

const _projects = [
  Choice('atlas', 'Atlas'),
  Choice('lumen', 'Lumen', enabled: false),
  Choice('orbit', 'Orbit'),
];
const _colors = Palette(false);

/// Run the same interaction script against the actual hosts in the lab.
enum _Example {
  dropdown('Choose a project'),
  palette('Open commands'),
  tags('Edit tags');

  const _Example(this.trigger);
  final String trigger;

  Widget build(List<String> commands) => switch (this) {
    dropdown => const ProjectPicker(colors: _colors, items: _projects),
    tags => const TagPicker(colors: _colors, items: _projects),
    palette => CommandPalette(
      colors: _colors,
      onToggleTheme: () => commands.add('theme'),
      onClearEvents: () => commands.add('clear'),
    ),
  };
}

Future<void> _press(WidgetTester tester, String key) async {
  if (key == 'Shift+Tab') {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
  } else {
    await tester.sendKeyEvent(switch (key) {
      'Tab' => LogicalKeyboardKey.tab,
      'Enter' => LogicalKeyboardKey.enter,
      'Select' => LogicalKeyboardKey.select,
      'Escape' => LogicalKeyboardKey.escape,
      'Delete' => LogicalKeyboardKey.delete,
      'ArrowDown' => LogicalKeyboardKey.arrowDown,
      _ => throw ArgumentError.value(key, 'key'),
    });
  }
  await tester.pumpAndSettle();
}

void _traversalContract() {
  final fixture = File('test/fixtures/picker_traversal.json');
  final scenarios = jsonDecode(fixture.readAsStringSync()) as List<Object?>;
  for (final scenario in scenarios.cast<Map<String, Object?>>()) {
    final example = _Example.values.byName(scenario['host']! as String);
    final steps = scenario['steps']! as List<Object?>;
    testWidgets(scenario['name']! as String, (tester) async {
      final commands = <String>[];
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          builder: (_, _) => Overlay.wrap(
            child: Column(
              children: [
                const Focus(child: Text('Before')),
                example.build(commands),
                const Focus(child: Text('After')),
              ],
            ),
          ),
        ),
      );

      FocusNode focusOf(String label) =>
          Focus.of(tester.element(find.text(label)));
      final trigger = focusOf(example.trigger);
      trigger.requestFocus();
      await tester.pumpAndSettle();
      expect(trigger.hasPrimaryFocus, isTrue);

      final editor = find.byType(EditableText);
      for (final step in steps.cast<Map<String, Object?>>()) {
        final key = step['key'] as String?;
        final open = step['open']! as bool;
        if (key != null) {
          await _press(tester, key);
        } else {
          await tester.enterText(editor, step['input']! as String);
          await tester.pumpAndSettle();
        }
        if (step['selection'] case final String label) {
          final picker = tester.widget<KataPicker>(find.byType(KataPicker));
          expect(picker.controller.selectedItems.map((item) => item.label), [
            label,
          ]);
        }
        expect(
          editor,
          open ? findsOneWidget : findsNothing,
          reason: 'Editor visibility after $key',
        );
        final destination = switch (step['focus']) {
          'before' => focusOf('Before'),
          'trigger' => trigger,
          'editor' => tester.widget<EditableText>(editor).focusNode,
          'close' => focusOf('Close'),
          'tag' => focusOf('Atlas  ×'),
          'after' => focusOf('After'),
          final role => throw ArgumentError.value(role, 'focus'),
        };
        expect(
          destination.hasPrimaryFocus,
          isTrue,
          reason: 'Expected focus on ${step['focus']} after $key',
        );
      }
      expect(commands, isEmpty);
    });
  }
}

void main() {
  group('Keyboard traversal', _traversalContract);
  for (final example in _Example.values) {
    group(example.name, () {
      late PickerController picker;
      late List<String> commands;
      final editor = find.byType(EditableText);

      Future<void> open(WidgetTester tester) async {
        commands = [];
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xffffffff),
            builder: (_, _) => Overlay.wrap(child: example.build(commands)),
          ),
        );
        picker = tester.widget<KataPicker>(find.byType(KataPicker)).controller;
        await tester.tap(find.text(example.trigger));
        await tester.pumpAndSettle();
        expect(picker.state.isOpen, isTrue);
        expect(
          tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
          isTrue,
        );
      }

      testWidgets('filtering to a disabled option cannot activate it', (
        tester,
      ) async {
        await open(tester);
        final disabled = picker.items.singleWhere((choice) => !choice.enabled);
        await tester.enterText(editor, disabled.label.toUpperCase());
        await tester.pumpAndSettle();
        expect(picker.state.visible, [disabled]);
        expect(picker.state.active, isNull);

        final semantics = tester.getSemantics(
          find.bySemanticsLabel(disabled.label),
        );
        expect(
          semantics.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(picker.state.isOpen, isTrue);
        expect(picker.state.selected, isEmpty);
        expect(commands, isEmpty);
      });

      testWidgets(
        'navigation skips the disabled row and Escape restores focus',
        (tester) async {
          await open(tester);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(picker.state.active, picker.items.last.id);
          expect(
            tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
            isTrue,
          );

          await tester.enterText(editor, 'no match');
          await tester.pumpAndSettle();
          expect(picker.state.visible, isEmpty);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(picker.state.isOpen, isFalse);
          expect(picker.state.query.text, isEmpty);
          expect(commands, isEmpty);
          expect(
            Focus.of(tester.element(find.text(example.trigger)))
                .hasPrimaryFocus,
            isTrue,
          );
        },
      );

      testWidgets(
        'live results follow the cursor while the editor keeps focus',
        (tester) async {
          await open(tester);
          final focus = tester.widget<EditableText>(editor).focusNode;

          expect(
            tester.getSemantics(editor),
            isSemantics(hasEnabledState: true, isEnabled: true),
          );

          int status(String label) {
            final node = tester.getSemantics(find.bySemanticsLabel(label));
            expect(node, isSemantics(isLiveRegion: true));
            expect(focus.hasPrimaryFocus, isTrue);
            return node.id;
          }

          final id = status('${picker.items.first.label}, 1 of 3');
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          final last = picker.items.last.label;
          expect(status('$last, 3 of 3'), id);

          if (example == _Example.tags) {
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(status('$last, 3 of 3, selected'), id);
          }

          await tester.enterText(editor, picker.items[1].label);
          await tester.pumpAndSettle();
          expect(status('1 match, unavailable'), id);

          await tester.enterText(editor, 'no match');
          await tester.pumpAndSettle();
          final empty = example == _Example.palette
              ? 'No matching commands'
              : 'No matching projects';
          expect(status(empty), id);
          expect(commands, isEmpty);

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel(empty), findsNothing);
        },
      );

      testWidgets(
        'semantic activation follows the commitment policy exactly once',
        (tester) async {
          await open(tester);
          final target = picker.items.last;
          final events = <PickerTransition>[];
          final subscription = picker.transitions.listen(events.add);
          addTearDown(subscription.cancel);

          final node = tester.getSemantics(find.bySemanticsLabel(target.label));
          node.owner!.performAction(node.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(events.single.origin, Origin.accessibility);
          expect(events.single.intent, Commit(target.id));
          expect(picker.state.isOpen, example == _Example.tags);
          if (example == _Example.palette) {
            expect(commands, [target.id]);
            expect(picker.state.selected, isEmpty);
          } else {
            expect(picker.state.selected, {target.id});
          }
        },
      );

      testWidgets('inspection follows the live editor through unmount', (
        tester,
      ) async {
        await open(tester);
        final focus = tester.widget<EditableText>(editor).focusNode;
        final inspector = InteractionInspector();
        addTearDown(inspector.dispose);
        final id = inspector.watchPicker(
          picker,
          readFocus: () => focus.hasPrimaryFocus,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final snapshot = inspector.read(id)!;
        expect(snapshot.kind, picker.mode.name);
        expect(snapshot.revision, picker.state.revision);
        expect(snapshot.hasFocus, isTrue);
        expect(snapshot.active, picker.items.length);
        expect(snapshot.history.last.origin, Origin.keyboard);
        expect(
          snapshot.actions
              .singleWhere((action) => action.name == 'commit')
              .targets,
          [1, 3],
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(inspector.targets, isEmpty);
      });

      testWidgets('unmounting an open example closes its event stream', (
        tester,
      ) async {
        await open(tester);
        var closed = false;
        picker.transitions.listen((_) {}, onDone: () => closed = true);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(closed, isTrue);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
