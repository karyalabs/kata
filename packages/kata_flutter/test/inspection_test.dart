import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('grouped views follow focus and detach old cursors', (
    tester,
  ) async {
    final inspector = InteractionInspector();
    final group = ChoiceGroup(
      id: 'a',
      label: 'Group',
      items: const [Choice('x', 'X')],
    );
    final first = GroupedCursor([group]);
    final second = GroupedCursor([]);
    addTearDown(inspector.dispose);
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Future<void> mount(GroupedCursor cursor) async {
      await tester.pumpWidget(
        KataInspectionScope(
          inspector: inspector,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: KataGroupedList(
              cursor: cursor,
              autofocus: true,
              groupExtent: 80,
              itemExtent: 120,
              onActivate: (_) {},
              itemBuilder: (_, group, item, {required active}) =>
                  Text(item.label),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(first);
    final id = inspector.targets.single;
    expect(inspector.focusedTarget, id);
    expect(inspector.read(id)!.grouped!.groupCount, 1);

    await mount(second);
    expect(inspector.read(id), isNull);
    expect(inspector.read(inspector.targets.single)!.grouped!.groupCount, 0);
    await tester.pumpWidget(const SizedBox());
    expect(inspector.targets, isEmpty);
  });

  testWidgets('watches follow the nearest scope and controller lifetime', (
    tester,
  ) async {
    final outer = InteractionInspector();
    final inner = InteractionInspector();
    final first = SelectionController(const [Choice('a', 'First')]);
    final second = SelectionController(const [Choice('b', 'Second')]);
    addTearDown(outer.dispose);
    addTearDown(inner.dispose);
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Future<void> mount(
      InteractionInspector inspector,
      SelectionController controller,
    ) async {
      await tester.pumpWidget(
        KataInspectionScope(
          inspector: outer,
          child: KataInspectionScope(
            inspector: inspector,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: KataList(
                controller: controller,
                itemBuilder: (_, item, {required active, required selected}) =>
                    Text(item.label),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(inner, first);
    final id = inner.targets.single;
    expect(outer.targets, isEmpty);
    first.dispatch(SelectionAction.toggle, target: 'a');
    await mount(inner, first);
    expect(inner.read(id)!.history, hasLength(1));

    await mount(inner, second);
    expect(inner.read(id), isNull);
    final replacement = inner.targets.single;
    expect(inner.read(replacement)!.history, isEmpty);
    await mount(outer, second);
    expect(inner.targets, isEmpty);
    expect(outer.targets, hasLength(1));
    outer.dispose();
    await mount(inner, first);
    expect(inner.targets, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    expect(inner.targets, isEmpty);
    expect(outer.targets, isEmpty);
    expect(
      second.dispatch(SelectionAction.toggle, target: 'b'),
      ResultCode.changed,
    );
  });
}
