import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Measure a 20-row continuation at the end of a fully visible grant.
void main() {
  const pageSize = 20;
  const reads = 100;
  print('granted,final_page_us_per_100_reads');
  for (final size in [1000, 10000, 100000]) {
    final list = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i'),
    ]);
    final ids = list.state.items.map((row) => row.id);
    final session = SelectionSession(list, visible: ids, writable: ids);
    try {
      final previous = session.snapshotPage(limit: size - pageSize)!;
      final samples = <int>[];
      for (var trial = 0; trial < 6; trial++) {
        final timer = Stopwatch()..start();
        for (var i = 0; i < reads; i++) {
          final page = session.snapshotPage(limit: pageSize, after: previous)!;
          if (page.hasMore ||
              page.snapshot.items.length != pageSize ||
              page.snapshot.items.last.request?.id != '${size - 1}') {
            throw StateError('Unexpected continuation');
          }
        }
        if (trial > 0) {
          samples.add(timer.elapsedMicroseconds);
        }
      }
      samples.sort();
      print('$size,${samples[2]}');
    } finally {
      session.revoke();
      list.dispose();
    }
  }
}
