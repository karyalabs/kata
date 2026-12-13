import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    bool spatial = false,
    bool bubbleAtEdge = true,
    bool rtl = false,
    bool wrap = false,
    bool single = false,
  }) async {
    final axis = rtl ? Axis.horizontal : Axis.vertical;
    Widget layout(BuildContext context, List<Widget> children) => Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );

    KataFocusGroup field(String name, {bool enabled = true}) => KataFocusGroup(
      id: name,
      enabled: enabled,
      child: Focus(child: Text(name)),
    );

    final fields = [
      field('City'),
      field('County', enabled: false),
      if (!single) field('Postcode'),
    ];
    final address = spatial
        ? KataFocusRegion.spatial(
            groups: fields,
            builder: layout,
            bubbleAtEdge: bubbleAtEdge,
          )
        : KataFocusRegion(
            groups: fields,
            builder: layout,
            axis: axis,
            wrap: wrap,
            bubbleAtEdge: bubbleAtEdge,
          );

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: KataFocusRegion(
            axis: axis,
            autofocus: true,
            builder: layout,
            groups: [
              field('Name'),
              KataFocusGroup(id: 'address', child: address),
              field('Save'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> move(
    WidgetTester tester,
    LogicalKeyboardKey key,
    String destination,
  ) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    final field = tester.element(find.text(destination));
    expect(
      Focus.of(field, createDependency: false).hasPrimaryFocus,
      isTrue,
      reason: 'Expected focus on $destination after ${key.keyLabel}',
    );
  }

  const down = LogicalKeyboardKey.arrowDown;
  const up = LogicalKeyboardKey.arrowUp;

  for (final spatial in [false, true]) {
    final mode = spatial ? 'spatial' : 'ordered';

    testWidgets(
      '$mode edges let the parent leave and re-enter the last field',
      (tester) async {
        await mount(tester, spatial: spatial);
        await move(tester, down, 'City');
        await move(tester, down, 'Postcode');
        await move(tester, down, 'Save');
        await move(tester, up, 'Postcode');
        await move(tester, up, 'City');
        await move(tester, up, 'Name');
      },
    );

    testWidgets('$mode edges hold focus when bubbling is disabled', (
      tester,
    ) async {
      await mount(tester, spatial: spatial, bubbleAtEdge: false);
      await move(tester, down, 'City');
      await move(tester, up, 'City');
      await move(tester, down, 'Postcode');
      await move(tester, down, 'Postcode');
    });

    testWidgets('$mode traversal can leave a single eligible field', (
      tester,
    ) async {
      await mount(tester, spatial: spatial, single: true);
      await move(tester, down, 'City');
      await move(tester, down, 'Save');
      await move(tester, up, 'City');
      await move(tester, up, 'Name');
    });
  }

  testWidgets('horizontal RTL keeps the same physical arrow at the boundary', (
    tester,
  ) async {
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    await mount(tester, rtl: true);
    await move(tester, left, 'City');
    await move(tester, left, 'Postcode');
    await move(tester, left, 'Save');
    await move(tester, right, 'Postcode');
  });

  testWidgets('a wrapped local move takes precedence over bubbling', (
    tester,
  ) async {
    await mount(tester, wrap: true);
    await move(tester, down, 'City');
    await move(tester, up, 'Postcode');
    await move(tester, down, 'City');
  });

  testWidgets('held arrows cross one boundary per repeat and ignore key up', (
    tester,
  ) async {
    await mount(tester);
    await tester.sendKeyDownEvent(down);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(down);
    await tester.pumpAndSettle();
    final postcode = tester.element(find.text('Postcode'));
    expect(Focus.of(postcode, createDependency: false).hasPrimaryFocus, isTrue);

    await tester.sendKeyRepeatEvent(down);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(down);
    await tester.pumpAndSettle();
    final save = tester.element(find.text('Save'));
    expect(Focus.of(save, createDependency: false).hasPrimaryFocus, isTrue);
  });

  testWidgets('only an unhandled arrow reaches the ancestor shortcut', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => CallbackShortcuts(
          bindings: {
            const SingleActivator(down): () => calls.add('edge'),
            const SingleActivator(down, shift: true): () => calls.add('shift'),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                calls.add('cross-axis'),
          },
          child: KataFocusRegion(
            autofocus: true,
            bubbleAtEdge: true,
            groups: [
              for (final name in ['First', 'Last'])
                KataFocusGroup(
                  id: name,
                  child: Focus(child: Text(name)),
                ),
            ],
            builder: (_, children) => Column(children: children),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await move(tester, down, 'First');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await move(tester, LogicalKeyboardKey.arrowLeft, 'First');
    await move(tester, down, 'Last');
    expect(calls, ['shift', 'cross-axis']);
    await move(tester, down, 'Last');
    expect(calls, ['shift', 'cross-axis', 'edge']);
  });
}
