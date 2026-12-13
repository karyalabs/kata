import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('Tap a project to select it', (tester) async {
    final projects = SelectionController(const [
      Choice('atlas', 'Atlas'),
      Choice('orbit', 'Orbit'),
    ]);
    addTearDown(projects.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: KataList(
          controller: projects,
          itemBuilder: (_, item, {required active, required selected}) =>
              Text(selected ? '${item.label} selected' : item.label),
        ),
      ),
    );

    await tester.tap(find.text('Orbit'));
    await tester.pump();
    expect(projects.state.selected.single, 'orbit');
    expect(find.text('Orbit selected'), findsOneWidget);
  });
}
