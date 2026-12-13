import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  late Map<String, FocusNode> nodes;
  setUp(() {
    nodes = {
      for (final id in ['a', 'b', 'c', 'd', 'outside'])
        id: FocusNode(debugLabel: id),
    };
    addTearDown(() {
      for (final node in nodes.values) {
        node.dispose();
      }
    });
  });

  Widget stop(String id) => Focus(focusNode: nodes[id], child: Text(id));

  Future<void> mount(
    WidgetTester tester,
    List<String> ids, {
    Set<String> disabled = const {},
    bool rtl = false,
    bool wrap = false,
    bool autofocus = true,
  }) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Column(
            children: [
              KataFocusRegion(
                axis: rtl ? Axis.horizontal : Axis.vertical,
                autofocus: autofocus,
                wrap: wrap,
                groups: [
                  for (final id in ids)
                    KataFocusGroup(
                      id: id,
                      enabled: !disabled.contains(id),
                      child: id == 'pair'
                          ? Row(children: [stop('a'), stop('b')])
                          : stop(id),
                    ),
                ],
                builder: (_, children) => Column(children: children),
              ),
              stop('outside'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  void expectFocus(String id) {
    expect(FocusManager.instance.primaryFocus, same(nodes[id]));
  }

  testWidgets('skips disabled groups and stops at edges without trapping Tab', (
    tester,
  ) async {
    await mount(tester, ['a', 'b', 'c'], disabled: {'b'});
    expectFocus('a');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus('c');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus('c');
    await press(tester, LogicalKeyboardKey.tab);
    expectFocus('outside');
  });

  testWidgets('horizontal RTL reverses arrows and honors wrapping', (
    tester,
  ) async {
    await mount(tester, ['a', 'b', 'c'], rtl: true, wrap: true);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectFocus('c');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expectFocus('a');
  });

  testWidgets('restores the last focused child of a group', (tester) async {
    await mount(tester, ['pair', 'c']);
    nodes['b']!.requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus('c');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expectFocus('b');
  });

  testWidgets(
    'reorder preserves focus and removal prefers a surviving neighbor',
    (tester) async {
      await mount(tester, ['a', 'b', 'c']);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await mount(tester, ['c', 'b', 'a']);
      expectFocus('b');
      await mount(tester, ['d', 'c', 'a']);
      expectFocus('a');
      await mount(tester, ['d', 'c', 'a'], disabled: {'a'});
      expectFocus('c');
    },
  );

  testWidgets('skips a mounted group whose child cannot receive focus', (
    tester,
  ) async {
    nodes['b']!.canRequestFocus = false;
    await mount(tester, ['a', 'b', 'c']);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus('c');
  });

  testWidgets('a disjoint replacement focuses the new first group', (
    tester,
  ) async {
    await mount(tester, ['a', 'b']);
    await mount(tester, ['c', 'd']);
    expectFocus('c');
  });

  testWidgets('refresh while outside never steals focus', (tester) async {
    await mount(tester, ['a', 'b']);
    nodes['outside']!.requestFocus();
    await tester.pumpAndSettle();
    await mount(tester, ['b']);
    expectFocus('outside');
  });

  testWidgets('empty regions do not trap focus or autofocus on repopulation', (
    tester,
  ) async {
    await mount(tester, []);
    nodes['outside']!.requestFocus();
    await tester.pumpAndSettle();
    await mount(tester, ['a']);
    expectFocus('outside');
  });
}
