import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/lab_button.dart';
import 'package:kata_lab/main.dart';

void main() {
  for (final width in [360.0, 422.0, 600.0, 700.0]) {
    testWidgets('header actions stay reachable at 200% text and width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dispatcher = tester.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 2;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(const Lab());
      await tester.pumpAndSettle();

      // Autofocus may have scrolled the list into view below the header.
      await tester.ensureVisible(find.text('TV lab'));
      await tester.pumpAndSettle();

      for (final label in [
        if (width > 680) 'Open task board',
        'Open TV lab',
        if (width > 420) 'Open spatial lab',
        'Use dark theme',
      ]) {
        final action = find.byWidgetPredicate(
          (widget) => widget is LabButton && widget.label == label,
        );
        expect(action.hitTestable(), findsOneWidget, reason: label);
        final bounds = tester.getRect(action);
        expect(bounds.left, greaterThanOrEqualTo(20));
        expect(bounds.right, lessThanOrEqualTo(width - 20));
      }
    });
  }
}
