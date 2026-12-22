import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Measure a 20-row continuation at the end of a fully visible grant.
void main() {
  const pageSize = 20;
  const reads = 20;
  print('granted,final_page_us_per_20_reads');
  for (final size in [1000, 10000, 100000]) {
    final list = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i'),
    ]);
    final ids = [for (final row in list.state.items) row.id];
    final session = AgentSession(
      grants: {'rows': list.grant(visible: ids, writable: ids)},
    );
    try {
      final previous = session.page('rows', limit: size - pageSize).value!;
      final after = (previous['page']! as JsonMap)['after']! as String;
      final samples = <int>[];
      for (var trial = 0; trial < 6; trial++) {
        final timer = Stopwatch()..start();
        for (var i = 0; i < reads; i++) {
          final page = session
              .page('rows', limit: pageSize, after: after)
              .value!;
          final writable = page['writable']! as List<Object?>;
          if (writable.length != pageSize || writable.last != '${size - 1}') {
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
