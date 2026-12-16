import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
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

  Future<void> focusTag(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Atlas  ×'))).hasPrimaryFocus,
      isTrue,
    );
  }

  testWidgets('a stale removal action leaves the replacement tag focused', (
    tester,
  ) async {
    await filterOutSelectedTag(tester);
    await focusTag(tester);
    final old = tester.getSemantics(removeAtlas);
    final owner = old.owner!;
    final picker = tester
        .widget<KataPicker>(find.byType(KataPicker))
        .controller;
    picker.replaceItems(const [
      Choice('atlas', 'Replacement'),
      Choice('orbit', 'Orbit'),
    ]);
    await tester.pumpAndSettle();

    owner.performAction(old.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(picker.state.selected, {'atlas'});
    expect(
      Focus.of(tester.element(find.text('Replacement  ×'))).hasPrimaryFocus,
      isTrue,
    );

    final current = tester.getSemantics(
      find.bySemanticsLabel('Remove Replacement'),
    );
    expect(
      current,
      isSemantics(
        isButton: true,
        isFocusable: true,
        isFocused: true,
        hasTapAction: true,
      ),
    );
    owner.performAction(current.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expectFilteredEditor(tester);
  });

  testWidgets('form updates keep a surviving tag focused across reordering', (
    tester,
  ) async {
    await filterOutSelectedTag(tester);
    await focusTag(tester);
    final picker = tester
        .widget<KataPicker>(find.byType(KataPicker))
        .controller;

    picker.apply(SetSelection(['orbit', 'atlas']));
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Atlas  ×'))).hasPrimaryFocus,
      isTrue,
    );
    expect(find.bySemanticsLabel('Remove Orbit'), findsOneWidget);

    picker.apply(SetSelection(['orbit']));
    await tester.pumpAndSettle();
    expectFilteredEditor(tester);
    expect(find.bySemanticsLabel('Remove Orbit'), findsOneWidget);
  });

  testWidgets('refreshing away a focused tag restores the filtered editor', (
    tester,
  ) async {
    await filterOutSelectedTag(tester);
    await focusTag(tester);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => const TagPicker(
          colors: Palette(false),
          items: [Choice('orbit', 'Orbit')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectFilteredEditor(tester);
  });

  testWidgets(
    'external removal of a focused tag restores the filtered editor',
    (tester) async {
      await filterOutSelectedTag(tester);
      await focusTag(tester);
      final picker = tester.widget<KataPicker>(find.byType(KataPicker));
      picker.controller.apply(const RemoveTag('atlas'));
      await tester.pumpAndSettle();
      expectFilteredEditor(tester);
    },
  );

  testWidgets(
    'Shift+Tab and Delete remove a hidden choice without clearing search',
    (tester) async {
      await filterOutSelectedTag(tester);
      await focusTag(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expectFilteredEditor(tester);
    },
  );

  testWidgets('external removal leaves an unrelated field focused', (
    tester,
  ) async {
    final next = FocusNode();
    addTearDown(next.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Column(
          children: [
            const TagPicker(
              colors: Palette(false),
              items: [Choice('atlas', 'Atlas')],
            ),
            Focus(focusNode: next, child: const Text('Next')),
          ],
        ),
      ),
    );
    final picker = tester.widget<KataPicker>(find.byType(KataPicker));
    picker.controller.apply(const OpenPicker());
    await tester.pumpAndSettle();
    picker.controller.apply(const Commit());
    await tester.pumpAndSettle();
    expect(removeAtlas, findsOneWidget);
    next.requestFocus();
    await tester.pumpAndSettle();
    picker.controller.apply(const RemoveTag('atlas'));
    await tester.pumpAndSettle();
    expect(removeAtlas, findsNothing);
    expect(next.hasPrimaryFocus, isTrue);
  });

  testWidgets('pointer removal preserves the filtered editor', (tester) async {
    await filterOutSelectedTag(tester);
    await tester.tap(removeAtlas);
    await tester.pumpAndSettle();
    expectFilteredEditor(tester);
  });

  for (final key in [
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.select,
  ]) {
    testWidgets('${key.keyLabel} opens the picker and activates a tag once', (
      tester,
    ) async {
      await filterOutSelectedTag(tester);
      await focusTag(tester);
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expectFilteredEditor(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
        isTrue,
      );
    });
  }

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
