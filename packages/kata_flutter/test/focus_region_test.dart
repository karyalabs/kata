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

  Future<void> mountFields(
    WidgetTester tester, {
    Set<String> hidden = const {},
    Set<String> removed = const {},
    Set<String> disabled = const {},
    bool spatial = false,
  }) async {
    Widget field(String id) => Offstage(
      key: ValueKey(id),
      offstage: hidden.contains(id),
      child: Focus(
        focusNode: nodes[id],
        canRequestFocus: !disabled.contains(id),
        child: Text(id),
      ),
    );

    final groups = [
      KataFocusGroup(id: 'first', child: field('a')),
      KataFocusGroup(
        id: 'pair',
        child: Column(
          children: [
            for (final id in ['b', 'c'])
              if (!removed.contains(id)) field(id),
          ],
        ),
      ),
      KataFocusGroup(id: 'last', child: field('d')),
    ];
    Widget layout(BuildContext context, List<Widget> children) =>
        Column(children: children);

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Column(
          children: [
            if (spatial)
              KataFocusRegion.spatial(
                groups: groups,
                autofocus: true,
                builder: layout,
              )
            else
              KataFocusRegion(groups: groups, autofocus: true, builder: layout),
            stop('outside'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final spatial in [false, true]) {
    final mode = spatial ? 'spatial' : 'ordered';

    testWidgets('$mode releases focus when the last visible field is hidden', (
      tester,
    ) async {
      await mountFields(tester, spatial: spatial, hidden: {'b', 'c', 'd'});
      expectFocus('a');

      await mountFields(tester, spatial: spatial, hidden: {'a', 'b', 'c', 'd'});
      expect(nodes['a']!.hasFocus, isFalse);
      expect(nodes['outside']!.hasFocus, isFalse);
    });

    testWidgets('$mode respects a host focus request while hiding a group', (
      tester,
    ) async {
      await mountFields(tester, spatial: spatial);
      expectFocus('a');

      WidgetsBinding.instance.addPostFrameCallback((_) {
        nodes['outside']!.requestFocus();
      });
      await mountFields(tester, spatial: spatial, hidden: {'a'});
      expectFocus('outside');
    });

    testWidgets('$mode entry skips hidden fields and entire hidden groups', (
      tester,
    ) async {
      await mountFields(tester, hidden: {'a', 'b'}, spatial: spatial);
      expectFocus('c');
      await mountFields(tester, hidden: {'b', 'c'}, spatial: spatial);
      expectFocus('d');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expectFocus('a');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('d');
    });

    testWidgets('$mode re-entry skips a remembered offstage child', (
      tester,
    ) async {
      await mountFields(tester, hidden: {}, spatial: spatial);
      nodes['c']!.requestFocus();
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('d');
      await mountFields(tester, hidden: {'c'}, spatial: spatial);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expectFocus('b');
    });

    for (final (change, removed, disabled) in const [
      ('removed', {'b'}, <String>{}),
      ('disabled', <String>{}, {'b'}),
    ]) {
      testWidgets('$mode focus stays in the group when a field is $change', (
        tester,
      ) async {
        await mountFields(tester, spatial: spatial);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expectFocus('b');

        await mountFields(
          tester,
          spatial: spatial,
          removed: removed,
          disabled: disabled,
        );
        expectFocus('c');
        await press(tester, LogicalKeyboardKey.arrowDown);
        expectFocus('d');
      });
    }

    testWidgets('$mode skips a group with no eligible siblings left', (
      tester,
    ) async {
      await mountFields(tester, spatial: spatial);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('b');

      await mountFields(
        tester,
        spatial: spatial,
        removed: {'b'},
        disabled: {'c'},
      );
      expectFocus('d');
    });

    testWidgets('$mode removing a sibling preserves the focused field', (
      tester,
    ) async {
      await mountFields(tester, spatial: spatial);
      nodes['c']!.requestFocus();
      await tester.pumpAndSettle();

      await mountFields(tester, spatial: spatial, removed: {'b'});
      expectFocus('c');
    });

    testWidgets('$mode hiding a focused child prefers a visible sibling', (
      tester,
    ) async {
      await mountFields(tester, hidden: {}, spatial: spatial);
      nodes['b']!.requestFocus();
      await tester.pumpAndSettle();
      await mountFields(tester, hidden: {'b'}, spatial: spatial);
      expectFocus('c');
      nodes['outside']!.requestFocus();
      await tester.pumpAndSettle();
      await mountFields(tester, hidden: {'b', 'c'}, spatial: spatial);
      expectFocus('outside');
    });
  }

  testWidgets('Enter cannot activate a button after the region goes offstage', (
    tester,
  ) async {
    var calls = 0;
    Future<void> showButton({required bool hidden}) async {
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          builder: (_, _) => Offstage(
            offstage: hidden,
            child: KataFocusRegion(
              autofocus: true,
              groups: [
                KataFocusGroup(
                  id: 'save',
                  child: KataFocusTarget(
                    label: 'Save',
                    onActivate: () => calls++,
                    builder: (_, {required focused}) => const Text('Save'),
                  ),
                ),
              ],
              builder: (_, groups) => groups.single,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showButton(hidden: false);
    await press(tester, LogicalKeyboardKey.enter);
    expect(calls, 1);

    await showButton(hidden: true);
    await press(tester, LogicalKeyboardKey.enter);
    expect(calls, 1);
  });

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

  Future<void> mountScrollable(
    WidgetTester tester, {
    bool removeFirst = false,
    bool horizontal = false,
  }) async {
    final axis = horizontal ? Axis.horizontal : Axis.vertical;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Center(
          child: SizedBox.square(
            dimension: 120,
            child: KataFocusRegion(
              autofocus: true,
              axis: axis,
              groups: [
                for (final id in [if (!removeFirst) 'a', 'b', 'c'])
                  KataFocusGroup(
                    id: id,
                    enabled: id != 'b',
                    child: SizedBox.square(
                      dimension: 120,
                      child: Center(child: stop(id)),
                    ),
                  ),
              ],
              builder: (_, groups) => SingleChildScrollView(
                scrollDirection: axis,
                child: Flex(direction: axis, children: groups),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final horizontal in [false, true]) {
    final axis = horizontal ? 'horizontal' : 'vertical';
    testWidgets('reveals a distant $axis stop and the return destination', (
      tester,
    ) async {
      await mountScrollable(tester, horizontal: horizontal);
      expect(find.text('a').hitTestable(), findsOneWidget);
      expect(find.text('c').hitTestable(), findsNothing);

      await press(
        tester,
        horizontal
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowDown,
      );
      expectFocus('c');
      expect(find.text('c').hitTestable(), findsOneWidget);

      await press(
        tester,
        horizontal ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp,
      );
      expectFocus('a');
      expect(find.text('a').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('a superseded request leaves the viewport at the final stop', (
    tester,
  ) async {
    await mountScrollable(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    nodes['a']!.requestFocus();
    await tester.pumpAndSettle();

    expectFocus('a');
    expect(find.text('a').hitTestable(), findsOneWidget);
    expect(find.text('c').hitTestable(), findsNothing);
  });

  testWidgets('removing the focused group reveals its restored neighbor', (
    tester,
  ) async {
    await mountScrollable(tester);
    expectFocus('a');

    await mountScrollable(tester, removeFirst: true);
    expectFocus('c');
    expect(find.text('c').hitTestable(), findsOneWidget);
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

  testWidgets(
    'direct stepping skips disabled and offstage groups when wrapping',
    (tester) async {
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          builder: (_, _) => KataFocusRegion(
            autofocus: true,
            wrap: true,
            groups: [
              KataFocusGroup(id: 'a', child: stop('a')),
              KataFocusGroup(id: 'b', enabled: false, child: stop('b')),
              KataFocusGroup(
                id: 'c',
                child: Offstage(child: stop('c')),
              ),
              KataFocusGroup(id: 'd', child: stop('d')),
            ],
            builder: (_, children) => Column(children: children),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectFocus('a');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('d');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('a');

      await press(tester, LogicalKeyboardKey.arrowUp);
      expectFocus('d');

      await press(tester, LogicalKeyboardKey.arrowUp);
      expectFocus('a');
    },
  );

  testWidgets(
    'wrap with a single eligible group does not move and honors bubbleAtEdge',
    (tester) async {
      Future<void> mountNested({required bool bubbleAtEdge}) async {
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xffffffff),
            builder: (_, _) => KataFocusRegion(
              autofocus: true,
              groups: [
                KataFocusGroup(
                  id: 'inner',
                  child: KataFocusRegion(
                    wrap: true,
                    bubbleAtEdge: bubbleAtEdge,
                    groups: [
                      KataFocusGroup(id: 'a', child: stop('a')),
                      KataFocusGroup(id: 'b', enabled: false, child: stop('b')),
                      KataFocusGroup(
                        id: 'c',
                        child: Offstage(child: stop('c')),
                      ),
                    ],
                    builder: (_, children) => Column(children: children),
                  ),
                ),
                KataFocusGroup(id: 'd', child: stop('d')),
              ],
              builder: (_, children) => Column(children: children),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mountNested(bubbleAtEdge: false);
      expectFocus('a');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('a');

      await mountNested(bubbleAtEdge: true);
      expectFocus('a');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('d');
    },
  );

  testWidgets('offstage source group cannot step within the region', (
    tester,
  ) async {
    final hideSource = ValueNotifier<bool>(false);
    addTearDown(hideSource.dispose);

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => KataFocusRegion(
          autofocus: true,
          groups: [
            KataFocusGroup(
              id: 'outer-first',
              child: KataFocusRegion(
                bubbleAtEdge: true,
                groups: [
                  KataFocusGroup(
                    id: 'a',
                    child: ValueListenableBuilder<bool>(
                      valueListenable: hideSource,
                      builder: (_, hidden, child) =>
                          Offstage(offstage: hidden, child: child),
                      child: stop('a'),
                    ),
                  ),
                  KataFocusGroup(id: 'b', child: stop('b')),
                ],
                builder: (_, children) => Column(children: children),
              ),
            ),
            KataFocusGroup(id: 'd', child: stop('d')),
          ],
          builder: (_, children) => Column(children: children),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectFocus('a');

    hideSource.value = true;
    await tester.pumpAndSettle();

    // Inner region rejects stepping from the offstage source and bubbles out.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus('d');
  });

  testWidgets('large region steps forward, backward, and wraps across stops', (
    tester,
  ) async {
    const count = 120;
    final groupNodes = [
      for (var i = 0; i < count; i++) FocusNode(debugLabel: 'g$i'),
    ];
    addTearDown(() {
      for (final node in groupNodes) {
        node.dispose();
      }
    });

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => KataFocusRegion(
          autofocus: true,
          wrap: true,
          groups: [
            for (var i = 0; i < count; i++)
              KataFocusGroup(
                id: "$i",
                enabled: i != 1,
                child: Offstage(
                  offstage: i == count - 2,
                  child: Focus(focusNode: groupNodes[i], child: Text('$i')),
                ),
              ),
          ],
          builder: (_, children) =>
              SingleChildScrollView(child: Column(children: children)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(groupNodes[0]));

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[2]));

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[0]));

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[count - 1]));

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[count - 3]));

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[count - 1]));

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(groupNodes[0]));
  });
}
