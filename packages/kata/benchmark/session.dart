import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Measure typed snapshots for a two-row grant, excluding setup and encoding.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Project $i'),
    ]);
    final last = '${size - 1}';
    final session = SelectionSession(
      controller,
      visible: [last, '0'],
      writable: [last],
    );
    try {
      _measure(session, last);
    } finally {
      session.revoke();
      controller.dispose();
    }
  }
}

void _measure(SelectionSession session, String last) {
  const reads = 100;
  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < reads; i++) {
      final items = session.snapshot().items;
      if (items.length != 2 || items.last.request?.id != last) {
        throw StateError('Unexpected scope or display order');
      }
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('Rows 0 and $last, ${samples[2]} µs per $reads snapshots (median)');
}
