import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart';
import 'package:kata_lab/tag_picker.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Measure the same words and line breaks as the lab.
    final font = FontLoader('Geist')
      ..addFont(rootBundle.load('assets/Geist.ttf'));
    await font.load();
  });

  Future<void> showLab(WidgetTester tester, double scale) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
  }

  void expectBelow(WidgetTester tester, Finder label, Finder detail) {
    expect(
      tester.getTopLeft(detail).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(label).dy),
    );
  }

  testWidgets('the project prompt and action share a line when they fit', (
    tester,
  ) async {
    await showLab(tester, 1);
    final title = tester.getRect(find.text('Choose a project'));
    final action = tester.getRect(find.text('Search'));
    expect(title.right, lessThan(action.left));
    expect(title.center.dy, action.center.dy);
  });

  for (final scale in [2.0, 2.5]) {
    testWidgets('search action fits below the project prompt at ${scale}x', (
      tester,
    ) async {
      await showLab(tester, scale);
      final title = find.text('Choose a project');
      final action = find.text('Search');
      await tester.ensureVisible(title);
      expectBelow(tester, title, action);

      await tester.tap(action);
      await tester.pumpAndSettle();
      final editor = tester.widget<EditableText>(find.byType(EditableText));
      expect(editor.focusNode.hasPrimaryFocus, isTrue);
    });

    testWidgets('filtered command and availability fit together at ${scale}x', (
      tester,
    ) async {
      await showLab(tester, scale);
      final trigger = find.text('Open commands');
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();

      final close = find.text('Close');
      expectBelow(tester, find.text('Run a command'), close);
      await tester.enterText(find.byType(EditableText), 'export');
      await tester.pumpAndSettle();
      final command = find.text('Export events');
      final status = find.text('Unavailable');
      expectBelow(tester, command, status);
      expect(command.hitTestable(), findsOneWidget);
      expect(status.hitTestable(), findsOneWidget);

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);
    });
  }

  testWidgets('selected tag name stays on one line at 2.5x', (tester) async {
    await showLab(tester, 2.5);
    final trigger = find.text('Edit tags');
    await tester.ensureVisible(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    Finder inTags(String text) =>
        find.descendant(of: find.byType(TagPicker), matching: find.text(text));
    final project = inTags('Atlas');
    final status = inTags('Selected');
    expect(tester.getSize(project).height, tester.getSize(status).height);
    expectBelow(tester, project, status);
    expect(find.bySemanticsLabel('Remove Atlas'), findsOneWidget);
  });
}
