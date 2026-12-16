import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late SelectionController controller;

  setUp(() {
    controller = SelectionController([
      for (var i = 0; i < 100; i++) Choice('$i', 'Row $i', enabled: i != 1),
    ]);
  });
  tearDown(() => controller.dispose());

  Future<void> mount(
    WidgetTester tester, {
    ValueChanged<String>? onActivate,
    VoidCallback? onParentShortcut,
  }) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyA, control: true):
                ?onParentShortcut,
          },
          child: KataList.lazy(
            itemExtent: 48,
            controller: controller,
            autofocus: true,
            onActivate: onActivate,
            itemBuilder: (_, item, {required active, required selected}) =>
                Text(item.label),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final modifier in [
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.metaLeft,
  ]) {
    testWidgets('${modifier.keyLabel}+A selects unmounted rows only once', (
      tester,
    ) async {
      await mount(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.text('Row 99'), findsNothing);
      final events = <SelectionTransition>[];
      final subscription = controller.transitions.listen(events.add);
      addTearDown(subscription.cancel);

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();

      expect(events.single.intent, const SelectAll());
      expect(events.single.origin, Origin.keyboard);
      expect(controller.state.selected, hasLength(99));
      expect(controller.state.selected, contains('99'));
      expect(controller.state.selected, isNot(contains('1')));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Row 2')),
        isSemantics(isFocused: true, isSelected: true),
      );
    });
  }

  testWidgets('action lists leave Control+A to the parent', (tester) async {
    var calls = 0;
    await mount(
      tester,
      onActivate: (_) => fail('Unexpected activation'),
      onParentShortcut: () => calls++,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(controller.state.selected, isEmpty);
  });
}
