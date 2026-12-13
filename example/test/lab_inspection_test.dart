import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/inspection.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/lab_inspection.dart';
import 'package:kata_lab/main.dart';

void main() {
  testWidgets('lab controls report keyboard focus and redacted activity', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const LabInspection(child: Lab()));
    await tester.pumpAndSettle();
    final scope = tester.widget<KataInspectionScope>(
      find.byType(KataInspectionScope),
    );
    final inspector = scope.inspector;
    final ids = inspector.targets;
    Iterable<InspectionSnapshot> snapshots() =>
        inspector.targets.map((id) => inspector.read(id)!);
    InspectionSnapshot focused() =>
        snapshots().singleWhere((item) => item.hasFocus == true);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(
      snapshots().map((item) => item.kind),
      unorderedEquals(['selection', 'single', 'command', 'multiple']),
    );
    expect(focused().kind, 'selection');
    await press(LogicalKeyboardKey.space);
    await press(LogicalKeyboardKey.arrowDown);
    final selection = focused();
    expect(selection.selected, [1]);
    expect(selection.active, 2);
    expect(selection.history.map((entry) => entry.action), [
      'toggle',
      'highlight',
    ]);
    expect(find.text('[atlas]'), findsOneWidget);

    await press(LogicalKeyboardKey.tab);
    expect(snapshots().every((item) => item.hasFocus == false), isTrue);
    expect(inspector.read(selection.target)!.revision, selection.revision);

    await tester.tap(find.text('Choose a project'));
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText);
    await tester.enterText(editor, 'private text');
    await tester.pumpAndSettle();
    expect(focused().kind, 'single');
    expect(focused().active, isNull);
    expect(focused().visible, isEmpty);
    expect(focused().history.last.action, 'search');
    final encoded = jsonEncode(snapshots().toList()).toLowerCase();
    expect(encoded, isNot(contains('private')));
    expect(encoded, isNot(contains('atlas')));
    expect(encoded, isNot(contains('orbit')));

    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.enter);
    expect(focused().kind, 'command');
    expect(focused().isOpen, isTrue);
    await press(LogicalKeyboardKey.tab);
    expect(
      Focus.of(tester.element(find.text('Close'))).hasPrimaryFocus,
      isTrue,
    );
    expect(focused().kind, 'command');
    await press(LogicalKeyboardKey.escape);
    expect(focused().kind, 'command');
    expect(focused().isOpen, isFalse);

    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.enter);
    expect(focused().kind, 'multiple');
    expect(focused().selected, [1]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      Focus.of(tester.element(find.text('Atlas  ×'))).hasPrimaryFocus,
      isTrue,
    );
    expect(focused().kind, 'multiple');
    expect(inspector.targets, ids);

    await tester.pumpWidget(const SizedBox());
    expect(inspector.targets, isEmpty);
    await tester.pumpWidget(const LabInspection(child: Lab()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
