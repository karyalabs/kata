import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('mount a lazy list over an existing controller', (tester) async {
    for (final count in [1000, 10000, 100000]) {
      final controller = SelectionController([
        for (var i = 0; i < count; i++) Choice('$i', 'Row $i'),
      ]);
      final samples = <int>[];
      for (var trial = 0; trial < 10; trial++) {
        final list = Directionality(
          textDirection: TextDirection.ltr,
          child: KataList.lazy(
            controller: controller,
            itemExtent: 60,
            itemBuilder: (_, item, {required active, required selected}) =>
                Text(item.label),
          ),
        );
        final timer = Stopwatch()..start();
        await tester.pumpWidget(list);
        timer.stop();
        expect(find.text('Row 0'), findsOneWidget);
        if (trial >= 3) {
          samples.add(timer.elapsedMicroseconds);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
      samples.sort();
      stdout.writeln('$count rows, ${samples[3]} µs to mount (median)');
      controller.dispose();
    }
  });
}
