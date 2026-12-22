import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Measure opening a session on a two-row grant and describing it, excluding
/// controller setup and encoding.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Project $i'),
    ]);
    final last = '${size - 1}';
    AgentSession connect() => AgentSession(
      grants: {
        'projects': controller.grant(visible: [last, '0'], writable: [last]),
      },
    );
    try {
      final session = connect();
      _measure('$size rows, describe', () => _check(session, last));
      _measure('$size rows, open and describe', () => _check(connect(), last));
    } finally {
      controller.dispose();
    }
  }
}

void _check(AgentSession session, String last) {
  final body = session.describe()['body']! as JsonMap;
  final projects = (body['grants']! as JsonMap)['projects']! as JsonMap;
  final items = (projects['state']! as JsonMap)['items']! as List<Object?>;
  final writable = projects['writable']! as List<Object?>;
  if (items.length != 2 || writable.single != last) {
    throw StateError('Unexpected scope or display order');
  }
}

void _measure(String label, void Function() read) {
  const reads = 20;
  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < reads; i++) {
      read();
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$label, ${samples[2]} µs per $reads reads (median)');
}
