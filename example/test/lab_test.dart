import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';

void main() {
  testWidgets('replacing the agent rejects the original queued message', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();

    expect(find.text('Unselected · read only'), findsOneWidget);
    expect(find.text('Unselected · can select'), findsOneWidget);
    await tester.tap(find.text('Queue Orbit request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New agent session'));
    await tester.pumpAndSettle();
    expect(find.text('Agent view · session 2'), findsOneWidget);

    await tester.tap(find.text('Apply · select Orbit'));
    await tester.pumpAndSettle();
    expect(find.textContaining('previous session'), findsOneWidget);
    expect(find.text('Revision 0'), findsOneWidget);
  });

  testWidgets('Tab from an open dropdown reaches the following palette', (
    tester,
  ) async {
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Choose a project'));
    await tester.tap(find.text('Choose a project'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    final opener = tester.element(find.text('Open commands'));
    expect(Focus.of(opener).hasPrimaryFocus, isTrue);
  });

  testWidgets(
    'Tab follows the list, agent controls and picker in reading order',
    (tester) async {
      await tester.pumpWidget(const Lab());
      await tester.pumpAndSettle();

      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.tab);
      await press(LogicalKeyboardKey.enter);
      expect(find.text('Apply · select Orbit'), findsOneWidget);

      await press(LogicalKeyboardKey.tab);
      final newSession = tester.element(find.text('New agent session'));
      expect(Focus.of(newSession).hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.tab);
      await press(LogicalKeyboardKey.enter);
      expect(find.byType(EditableText), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(LogicalKeyboardKey.tab);
      await press(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await press(LogicalKeyboardKey.enter);
      expect(find.textContaining('[orbit]'), findsOneWidget);
    },
  );

  testWidgets(
    'dropdown keeps the chosen project after cancelling a new search',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 1450));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const Lab());
      await tester.pumpAndSettle();

      final editor = find.byType(EditableText);
      await tester.tap(find.text('Choose a project'));
      await tester.pumpAndSettle();
      await tester.enterText(editor, 'unknown');
      await tester.pump();
      expect(find.text('No matching projects'), findsOneWidget);

      await tester.enterText(editor, 'orb');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.textContaining('keyboard / picker.commit'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Project picker, Orbit'));
      await tester.pumpAndSettle();
      await tester.enterText(editor, 'atlas');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Project picker, Orbit'), findsOneWidget);
      expect(editor, findsNothing);
    },
  );

  testWidgets('Space selects the first row and switching themes preserves it', (
    tester,
  ) async {
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('[atlas]'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Use dark theme'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Use light theme'), findsOneWidget);
    expect(find.textContaining('[atlas]'), findsOneWidget);
  });

  testWidgets('a person can invalidate a pending agent edit and retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Queue Orbit request');
    await tap('Atlas');
    await tap('Apply · select Orbit');
    expect(find.textContaining('Rejected.'), findsOneWidget);
    expect(find.textContaining('[atlas]'), findsOneWidget);
    await tap('Queue Orbit request');
    await tap('Apply · select Orbit');
    expect(find.textContaining('[atlas, orbit]'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(340, 680));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
