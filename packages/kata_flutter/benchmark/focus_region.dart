import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('KataFocusRegion movement benchmark', (tester) async {
    final buffer = StringBuffer()..writeln('groups,dispatch_us,100_moves_us');

    // Warm up test harness and JIT before collecting timed trials.
    for (final (index, count) in [20, 20, 100, 300].indexed) {
      final isWarmup = index == 0;
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          builder: (_, _) => KataFocusRegion(
            autofocus: true,
            groups: [
              for (var i = 0; i < count; i++)
                KataFocusGroup(
                  id: "$i",
                  child: Row(
                    children: [
                      for (var j = 0; j < 3; j++)
                        Focus(
                          debugLabel: 'g$i-$j',
                          child: const SizedBox(width: 20, height: 20),
                        ),
                    ],
                  ),
                ),
            ],
            builder: (_, children) =>
                SingleChildScrollView(child: Column(children: children)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      if (FocusManager.instance.primaryFocus?.debugLabel != 'g0-0') {
        throw StateError(
          'Unexpected initial focus: '
          '${FocusManager.instance.primaryFocus?.debugLabel}',
        );
      }

      // Warm up key dispatch and post-frame callbacks before timing.
      for (var step = 0; step < 20; step++) {
        final key = step.isEven
            ? LogicalKeyboardKey.arrowDown
            : LogicalKeyboardKey.arrowUp;
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      final dispatchSamples = <int>[];
      final samples = <int>[];
      for (var trial = 0; trial < 5; trial++) {
        final dispatchWatch = Stopwatch();
        final watch = Stopwatch()..start();
        for (var step = 0; step < 100; step++) {
          final key = step.isEven
              ? LogicalKeyboardKey.arrowDown
              : LogicalKeyboardKey.arrowUp;
          dispatchWatch.start();
          await tester.sendKeyEvent(key);
          dispatchWatch.stop();
          await tester.pump();
        }
        watch.stop();
        dispatchSamples.add(dispatchWatch.elapsedMicroseconds);
        samples.add(watch.elapsedMicroseconds);

        if (FocusManager.instance.primaryFocus?.debugLabel != 'g0-0') {
          throw StateError(
            'Unexpected end focus: '
            '${FocusManager.instance.primaryFocus?.debugLabel}',
          );
        }
      }

      if (!isWarmup) {
        dispatchSamples.sort();
        samples.sort();
        buffer.writeln('$count,${dispatchSamples[2]},${samples[2]}');
      }
    }

    stdout.write(buffer.toString());
  });
}
