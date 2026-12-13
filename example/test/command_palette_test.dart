import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/command_palette.dart';
import 'package:kata_lab/identity.dart';

void main() {
  final editor = find.byType(EditableText);
  late List<String> calls;

  Future<void> open(WidgetTester tester) async {
    calls = [];
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Overlay.wrap(
          child: CommandPalette(
            colors: const Palette(false),
            onToggleTheme: () => calls.add('theme'),
            onClearEvents: () => calls.add('clear'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open commands'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );
  }

  testWidgets(
    'Enter runs one filtered command and reopens without a selection',
    (tester) async {
      await open(tester);
      await tester.enterText(editor, 'clear');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls, ['clear']);
      expect(editor, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Toggle theme'), findsOneWidget);
      expect(find.text('Selected'), findsNothing);
      expect(calls, ['clear']);
    },
  );

  testWidgets('disabled commands ignore Enter and taps', (tester) async {
    await open(tester);
    await tester.enterText(editor, 'export');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export events'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(editor, findsOneWidget);
  });

  testWidgets('Tab stays in the dialog and Escape restores the opener', (
    tester,
  ) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Close'))).hasPrimaryFocus,
      isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(
      Focus.of(tester.element(find.text('Open commands'))).hasPrimaryFocus,
      isTrue,
    );
    expect(calls, isEmpty);
  });

  testWidgets('the modal barrier cancels without activating the background', (
    tester,
  ) async {
    await open(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(calls, isEmpty);
    expect(
      Focus.of(tester.element(find.text('Open commands'))).hasPrimaryFocus,
      isTrue,
    );
  });
}
