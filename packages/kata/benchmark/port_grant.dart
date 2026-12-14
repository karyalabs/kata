import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Measure sparse port and session grant setup plus initial read.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Project $i'),
    ]);
    final last = '${size - 1}';
    try {
      _measure(size, 'SelectionPort + read', () {
        final port = SelectionPort(
          controller,
          visible: [last, '0'],
          writable: [last],
        );
        final items = port.read().items;
        if (items.length != 2 ||
            items.first.id != '0' ||
            items.last.id != last ||
            items.last.action != SelectionAction.select) {
          throw StateError('Unexpected scope or display order');
        }
      });
      _measure(size, 'SelectionSession + snapshot', () {
        final session = SelectionSession(
          controller,
          visible: [last, '0'],
          writable: [last],
        );
        final items = session.snapshot().items;
        if (items.length != 2 ||
            items.first.id != '0' ||
            items.last.id != last ||
            items.last.request?.id != last) {
          throw StateError('Unexpected scope or display order');
        }
      });
    } finally {
      controller.dispose();
    }
  }
}

void _measure(int size, String label, void Function() grantAndRead) {
  const grants = 100;
  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < grants; i++) {
      grantAndRead();
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$size rows, $label, ${samples[2]} µs per $grants grants (median)');
}
