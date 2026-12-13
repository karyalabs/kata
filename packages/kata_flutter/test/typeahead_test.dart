import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late SelectionController controller;

  setUp(() {
    controller = SelectionController([
      const Choice('a', 'Atlas'),
      for (var i = 0; i < 50; i++) Choice('p$i', 'Project $i'),
      const Choice('m', 'Mesa'),
    ]);
    addTearDown(controller.dispose);
  });

  Widget host({required bool enabled}) => Directionality(
    textDirection: TextDirection.ltr,
    child: KataList.lazy(
      controller: controller,
      itemExtent: 40,
      typeahead: enabled,
      autofocus: true,
      itemBuilder: (_, item, {required active, required selected}) =>
          Text(item.label),
    ),
  );

  testWidgets('printable keys are opt-in', (tester) async {
    await tester.pumpWidget(host(enabled: false));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM, character: 'm');
    expect(controller.state.active, 'a');
  });

  testWidgets('only a matching prefix reveals a hidden current row', (
    tester,
  ) async {
    await tester.pumpWidget(host(enabled: true));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ, character: 'z');
    await tester.pumpAndSettle();
    expect(find.text('Atlas').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.pumpAndSettle();
    expect(controller.state.revision, 0);
    expect(find.text('Atlas').hitTestable(), findsOneWidget);
  });

  testWidgets('typing reveals a distant match and Space still selects it', (
    tester,
  ) async {
    await tester.pumpWidget(host(enabled: true));
    await tester.pump();
    expect(find.text('Mesa'), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM, character: 'm');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(controller.state.active, 'a');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM, character: 'M');
    await tester.pumpAndSettle();
    expect(controller.state.active, 'm');
    expect(controller.state.selected, isEmpty);
    expect(find.text('Mesa').hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(controller.state.selected, {'m'});
  });
}
