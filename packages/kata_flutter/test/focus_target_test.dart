import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('pointer, Select and semantic tap share one action', (
    tester,
  ) async {
    var calls = 0;
    Widget target(String title, VoidCallback? activate) {
      return KataFocusTarget(
        label: title,
        onActivate: activate,
        builder: (_, {required focused}) =>
            Text(focused ? '$title active' : title),
      );
    }

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [target('One', () => calls++), target('Disabled', null)],
        ),
      ),
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.text('One active'), findsOneWidget);
    expect(calls, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(calls, 2);
    final node = tester.getSemantics(find.bySemanticsLabel('One'));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(calls, 3);
    await tester.tap(find.text('Disabled'));
    await tester.pumpAndSettle();
    expect(find.text('One active'), findsOneWidget);
    expect(calls, 3);
  });
}
