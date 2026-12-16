import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/project_switcher.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> openSwitcher(WidgetTester tester) async {
  await tester.pumpWidget(const SwitcherApp());
  await press(tester, LogicalKeyboardKey.tab);
  await press(tester, LogicalKeyboardKey.enter);
  expect(find.byType(EditableText), findsOneWidget);
}

void main() {
  testWidgets(
    'Arrow skips Moss, Enter commits, Escape keeps selection and returns focus',
    (tester) async {
      await openSwitcher(tester);
      final picker = tester
          .widget<KataPicker>(find.byType(KataPicker))
          .controller;

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(picker.state.active, 'reed');
      final editor = tester.widget<EditableText>(find.byType(EditableText));
      expect(editor.focusNode.hasFocus, isTrue);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Reed'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.enter);
      await tester.enterText(find.byType(EditableText), 'FER');
      await tester.pumpAndSettle();
      expect(find.text('Fern'), findsOneWidget);
      expect(find.text('Moss'), findsNothing);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Reed'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.enter);
      expect(picker.state.active, 'reed');
      expect(find.text('Moss'), findsOneWidget);
    },
  );

  testWidgets('disabled and empty filters, then pointer selection', (
    tester,
  ) async {
    await openSwitcher(tester);
    final input = find.byType(EditableText);

    await tester.enterText(input, 'mos');
    await tester.pumpAndSettle();
    expect(find.text('Archived'), findsOneWidget);
    await tester.tap(find.text('Moss'));
    await press(tester, LogicalKeyboardKey.enter);
    expect(input, findsOneWidget);

    await tester.enterText(input, 'zz');
    await tester.pumpAndSettle();
    expect(find.text('No matching projects'), findsOneWidget);

    await tester.enterText(input, 'fer');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fern'));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(find.text('Fern'), findsOneWidget);
  });

  testWidgets('disabled and selected semantics, semantic activation', (
    tester,
  ) async {
    await openSwitcher(tester);

    final archived = tester.getSemantics(find.bySemanticsLabel('Moss'));
    expect(
      archived,
      matchesSemantics(
        label: 'Moss',
        hasEnabledState: true,
        hasSelectedState: true,
        textDirection: TextDirection.ltr,
      ),
    );

    final row = tester.getSemantics(find.bySemanticsLabel('Reed'));
    row.owner!.performAction(row.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Reed'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(
      tester.getSemantics(find.text('Current')).flagsCollection.isSelected,
      Tristate.isTrue,
    );
  });

  testWidgets('unmount while searching closes event stream', (tester) async {
    await openSwitcher(tester);
    final picker = tester
        .widget<KataPicker>(find.byType(KataPicker))
        .controller;
    var closed = false;
    picker.transitions.listen((_) {}, onDone: () => closed = true);
    await tester.enterText(find.byType(EditableText), 're');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
