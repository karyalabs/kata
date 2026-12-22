import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/light_lab.dart';

void main() {
  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => const LightLab(),
    ),
  );

  testWidgets('a drag, a scene and an agent play back the same', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester);

    final drag = await tester.startGesture(
      tester.getCenter(find.text('Dinner')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await drag.moveBy(const Offset(0, 60));
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Let the agent dim it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reading is yours, so denied.'), findsOneWidget);
    expect(find.text('Floor\noff'), findsOneWidget);

    await tester.tap(find.text('Play it back'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.textContaining('All matched.'), findsOneWidget);
    expect(find.text('Floor\noff'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Film')).dy,
      lessThan(tester.getTopLeft(find.text('Dinner')).dy),
    );
  });

  testWidgets('playback starts with nothing held and locks the room', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester);
    await tester.pump();

    // The number keys need no focus first.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(find.text('Film scene on.'), findsOneWidget);

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KataFreeCanvas)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await finger.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(find.textContaining('Ceiling lamp at'), findsOneWidget);
    await tester.tap(find.text('Play it back'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.tap(find.text('Morning'));
    await tester.pump(const Duration(seconds: 10));
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.textContaining('All matched.'), findsOneWidget);
    expect(find.text('Floor\n20%'), findsOneWidget);
    final plan = tester.widget<KataFreeCanvas>(find.byType(KataFreeCanvas));
    expect(plan.editable, isTrue);
    expect(plan.controller.state.grabbed, isNull);
  });

  testWidgets('the page fits a small phone at 200% text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester);
    expect(tester.takeException(), isNull);
  });
}
