import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/tag_picker.dart';

void main() {
  final editor = find.byType(EditableText);
  late final removeAtlas = find.bySemanticsLabel('Remove Atlas');

  Future<void> filterOutSelectedTag(WidgetTester tester) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => const TagPicker(
          colors: Palette(false),
          items: [Choice('atlas', 'Atlas'), Choice('orbit', 'Orbit')],
        ),
      ),
    );
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(editor, 'orb');
    await tester.pumpAndSettle();
    expect(find.text('Atlas'), findsNothing);
    expect(removeAtlas, findsOneWidget);
  }

  void expectFilteredEditor(WidgetTester tester) {
    final field = tester.widget<EditableText>(editor);
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    expect(field.controller.text, 'orb');
    expect(find.text('Orbit'), findsOneWidget);
    expect(removeAtlas, findsNothing);
  }

  testWidgets(
    'Shift+Tab and Delete remove a hidden choice without clearing search',
    (tester) async {
      await filterOutSelectedTag(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.text('Atlas  ×'))).hasPrimaryFocus,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expectFilteredEditor(tester);
    },
  );

  testWidgets('pointer removal preserves the filtered editor', (tester) async {
    await filterOutSelectedTag(tester);
    await tester.tap(removeAtlas);
    await tester.pumpAndSettle();
    expectFilteredEditor(tester);
  });

  testWidgets('semantic removal preserves other tags after dismissal', (
    tester,
  ) async {
    await filterOutSelectedTag(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor, findsNothing);

    final node = tester.getSemantics(removeAtlas);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(removeAtlas, findsNothing);
    expect(find.bySemanticsLabel('Remove Orbit'), findsOneWidget);
    expect(editor, findsNothing);
    expect(
      Focus.of(tester.element(find.text('Edit tags'))).hasPrimaryFocus,
      isTrue,
    );
  });
}
