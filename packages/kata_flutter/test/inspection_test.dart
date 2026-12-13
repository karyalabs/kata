import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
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
      Outcome.changed,
    );
  });
}
