import 'package:kata/kata.dart';

void main() {
  for (final size in [1000, 10000, 100000]) {
    final last = '${size - 1}';
    final list = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i'),
    ]);
    final port = SelectionPort(list, visible: [last], writable: [last]);
    try {
      list.dispatch(SelectionAction.selectAll);
      final revision = list.state.revision;
      _measure(
        size,
        'select',
        () => port.setSelected(last, selected: true, revision: revision),
      );
      _measure(
        size,
        'selectAll',
        () => list.dispatch(SelectionAction.selectAll),
      );

      port.setSelected(last, selected: false, revision: revision);
      final nextRevision = list.state.revision;
      _measure(
        size,
        'deselect',
        () => port.setSelected(last, selected: false, revision: nextRevision),
      );
    } finally {
      list.dispose();
    }
  }
}

void _measure(int size, String action, ResultCode Function() retry) {
  const attempts = 20;
  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < attempts; i++) {
      if (retry() != ResultCode.unchanged) {
        throw StateError('Expected unchanged membership');
      }
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$size rows, $action, ${samples[2]} µs per $attempts retries (median)');
}
