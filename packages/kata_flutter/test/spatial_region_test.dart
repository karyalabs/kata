import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late SpatialDecision<String> decision;

  Future<void> mount(
    WidgetTester tester, {
    bool rtl = false,
    bool shift = false,
    bool disabled = false,
    bool hidden = false,
    bool hideFirst = false,
  }) async {
    final rects = {
      'upper': const Rect.fromLTWH(0, 0, 80, 40),
      'tall': const Rect.fromLTWH(100, 0, 80, 100),
      'lower': const Rect.fromLTWH(0, 60, 80, 40),
      'far': const Rect.fromLTWH(200, 0, 80, 40),
    };
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: KataFocusRegion.spatial(
            autofocus: true,
            onDecision: (value) => decision = value,
            groups: [
              for (final id in rects.keys)
                KataFocusGroup(
                  id: id,
                  enabled: !(disabled && id == 'tall'),
                  child: Offstage(
                    offstage:
                        (hidden && id == 'tall') ||
                        (hideFirst && id == 'upper'),
                    child: Transform.translate(
                      offset: Offset(shift && id == 'tall' ? 220 : 0, 0),
                      child: Focus(child: SizedBox.expand(child: Text(id))),
                    ),
                  ),
                ),
            ],
            builder: (_, children) => Stack(
              children: [
                for (final (index, rect) in rects.values.indexed)
                  Positioned.fromRect(rect: rect, child: children[index]),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> move(
    WidgetTester tester,
    LogicalKeyboardKey key,
    String id,
  ) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text(id))).hasPrimaryFocus, isTrue);
    expect(decision.destination, id);
  }

  testWidgets(
    'physical arrows follow geometry in RTL and reverse to the lower card',
    (tester) async {
      await mount(tester, rtl: true);
      await move(tester, LogicalKeyboardKey.arrowDown, 'lower');
      await move(tester, LogicalKeyboardKey.arrowRight, 'tall');
      await move(tester, LogicalKeyboardKey.arrowLeft, 'lower');
      expect(decision.retraced, isTrue);
      await move(tester, LogicalKeyboardKey.arrowLeft, 'lower');
      expect(decision.retraced, isFalse);
    },
  );

  testWidgets('measures transformed destinations again after layout', (
    tester,
  ) async {
    await mount(tester);
    await move(tester, LogicalKeyboardKey.arrowRight, 'tall');
    await mount(tester, shift: true);
    await move(tester, LogicalKeyboardKey.arrowLeft, 'far');
    expect(decision.retraced, isFalse);
  });

  testWidgets('disabled and offstage targets cannot intercept travel', (
    tester,
  ) async {
    await mount(tester, disabled: true);
    await move(tester, LogicalKeyboardKey.arrowRight, 'far');
    expect(decision.candidates['tall']!.relation, SpatialRelation.unavailable);
    await mount(tester, hidden: true);
    await move(tester, LogicalKeyboardKey.arrowLeft, 'upper');
    expect(decision.candidates['tall']!.relation, SpatialRelation.unavailable);
  });

  testWidgets('autofocus ignores an offstage first group', (tester) async {
    await mount(tester, hideFirst: true);
    expect(Focus.of(tester.element(find.text('tall'))).hasPrimaryFocus, isTrue);
  });

  testWidgets('scrolls a mounted target into view after movement', (
    tester,
  ) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Center(
          child: SizedBox(
            width: 120,
            child: KataFocusRegion.spatial(
              autofocus: true,
              onDecision: (value) => decision = value,
              groups: [
                for (final id in ['a', 'b'])
                  KataFocusGroup(
                    id: id,
                    child: Focus(child: SizedBox(width: 120, child: Text(id))),
                  ),
              ],
              builder: (_, children) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: children),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('b').hitTestable(), findsNothing);
    await move(tester, LogicalKeyboardKey.arrowRight, 'b');
    expect(find.text('b').hitTestable(), findsOneWidget);
  });

  testWidgets('autofocus waits for the first nonempty Android viewport', (
    tester,
  ) async {
    tester.view.physicalSize = Size.zero;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => KataFocusRegion.spatial(
          autofocus: true,
          groups: const [
            KataFocusGroup(
              id: 'a',
              child: Focus(child: SizedBox.expand(child: Text('a'))),
            ),
          ],
          builder: (_, children) => children.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1920, 1080);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('a'))).hasPrimaryFocus, isTrue);
  });
}
