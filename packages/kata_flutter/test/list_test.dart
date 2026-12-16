import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

SelectionController make() => SelectionController(const [
  Choice('a', 'First'),
  Choice('b', 'Locked', enabled: false),
  Choice('c', 'Last'),
]);

Widget host(SelectionController controller, {FocusNode? node}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: KataList(
        controller: controller,
        focusNode: node,
        autofocus: node == null,
        itemBuilder: (_, item, {required active, required selected}) => Text(
          '${item.label} ${active ? "active" : ""} ${selected ? "chosen" : ""}',
        ),
      ),
    );

Future<void> mountScrollableList(
  WidgetTester tester,
  SelectionController controller,
) async {
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xffffffff),
      builder: (_, _) => Center(
        child: SizedBox(
          height: 64,
          child: SingleChildScrollView(
            child: KataList(
              controller: controller,
              autofocus: true,
              itemBuilder: (_, item, {required active, required selected}) =>
                  SizedBox(height: 56, child: Text(item.label)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (key, revision) in [
    (LogicalKeyboardKey.arrowUp, 0),
    (LogicalKeyboardKey.space, 1),
  ]) {
    testWidgets(
      '${key.keyLabel} reveals an unmoved cursor after a touch scroll',
      (tester) async {
        final controller = make();
        addTearDown(controller.dispose);
        await mountScrollableList(tester, controller);
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -120),
        );
        await tester.pumpAndSettle();
        expect(find.text('First').hitTestable(), findsNothing);

        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(find.text('First').hitTestable(), findsOneWidget);
        expect(controller.state.active, 'a');
        expect(controller.state.revision, revision);
      },
    );
  }

  testWidgets('a host can focus the list and reuse its node after unmount', (
    tester,
  ) async {
    final controller = make();
    final node = FocusNode(skipTraversal: true);
    addTearDown(controller.dispose);
    addTearDown(node.dispose);

    await tester.pumpWidget(host(controller, node: node));
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(controller.state.active, 'c');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(Focus(focusNode: node, child: const SizedBox()));
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
    expect(node.skipTraversal, isTrue);
  });

  testWidgets('restoring list values updates semantics without moving focus', (
    tester,
  ) async {
    final controller = SelectionController(
      const [Choice('a', 'First'), Choice('b', 'Second')],
      initialSelection: const ['a'],
    );
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);

    await tester.pumpWidget(host(controller, node: node));
    node.requestFocus();
    await tester.pumpAndSettle();
    final first = find.bySemanticsLabel('First');
    final second = find.bySemanticsLabel('Second');
    expect(
      tester.getSemantics(first),
      isSemantics(isFocused: true, isSelected: true),
    );
    expect(tester.getSemantics(second), isSemantics(isSelected: false));

    controller.apply(SetSelection(['b']));
    await tester.pump();

    expect(node.hasPrimaryFocus, isTrue);
    expect(controller.state.active, 'a');
    expect(
      tester.getSemantics(first),
      isSemantics(isFocused: true, isSelected: false),
    );
    expect(
      tester.getSemantics(second),
      isSemantics(isFocused: false, isSelected: true),
    );
  });

  testWidgets('Home and End reveal the active row in a short viewport', (
    tester,
  ) async {
    final controller = make();
    addTearDown(controller.dispose);
    await mountScrollableList(tester, controller);
    expect(find.text('Last').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.text('Last').hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text('First').hitTestable(), findsOneWidget);
  });

  testWidgets('pointer and keyboard share selection and skip disabled items', (
    tester,
  ) async {
    final c = make();
    addTearDown(c.dispose);
    final origins = <Origin>[];
    c.transitions.listen((e) => origins.add(e.origin));
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Locked'));
    expect(c.state.revision, 0);
    await tester.tap(find.textContaining('First'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(c.state.selected, {'a'});
    expect(find.textContaining('Last active'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(c.state.selected, {'a', 'c'});
    expect(origins, [Origin.pointer, Origin.keyboard, Origin.keyboard]);
  });
  testWidgets('Shift+End extends through the enabled rows', (tester) async {
    final c = make();
    addTearDown(c.dispose);
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(c.state.selected, {'a', 'c'});
  });
  testWidgets('semantic focus preserves selection and the range anchor', (
    tester,
  ) async {
    final controller = make()..apply(const Toggle('a'));
    addTearDown(controller.dispose);
    final node = FocusNode();
    addTearDown(node.dispose);
    final events = <SelectionTransition>[];
    controller.transitions.listen(events.add);
    await tester.pumpWidget(host(controller, node: node));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Locked')),
      isSemantics(hasFocusAction: false),
    );
    final last = tester.getSemantics(find.bySemanticsLabel('Last'));
    last.owner!.performAction(last.id, SemanticsAction.focus);
    await tester.pumpAndSettle();

    expect(node.hasPrimaryFocus, isTrue);
    expect(controller.state.active, 'c');
    expect(controller.state.anchor, 'a');
    expect(controller.state.selected, {'a'});
    expect(events.single.origin, Origin.accessibility);
    expect(events.single.intent, const Highlight('c'));
  });

  testWidgets(
    'old semantic focus cannot target a replacement with the same ID',
    (tester) async {
      final controller = make();
      addTearDown(controller.dispose);
      await tester.pumpWidget(host(controller));
      await tester.pumpAndSettle();
      final old = tester.getSemantics(find.bySemanticsLabel('Last'));
      controller.replaceItems(const [Choice('a', 'First'), Choice('c', 'New')]);
      old.owner!.performAction(old.id, SemanticsAction.focus);
      expect(controller.state.active, 'a');
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a list that cannot request focus offers no focus action', (
    tester,
  ) async {
    final controller = make();
    addTearDown(controller.dispose);
    final node = FocusNode(canRequestFocus: false);
    addTearDown(node.dispose);
    await tester.pumpWidget(host(controller, node: node));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Last')),
      isSemantics(
        isFocusable: false,
        hasFocusAction: false,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('a semantic tap yields one accessibility event', (tester) async {
    final c = make();
    addTearDown(c.dispose);
    final events = <SelectionTransition>[];
    c.transitions.listen(events.add);
    await tester.pumpWidget(host(c));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.bySemanticsLabel('Last'));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(events.single.origin, Origin.accessibility);
    expect(c.state.selected, {'c'});
  });
  testWidgets('agent updates render and old controllers detach', (
    tester,
  ) async {
    final a = make(), b = make();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await tester.pumpWidget(host(a));
    await tester.pumpWidget(host(b));
    await tester.pumpAndSettle();
    a.apply(const MoveActive(by: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    SelectionPort(
      b,
      visible: ['c'],
      writable: ['c'],
    ).setSelected('c', selected: true, revision: 0);
    await tester.pump();
    expect(find.textContaining('Last  chosen'), findsOneWidget);
    expect(b.state.active, 'a');
  });
}
