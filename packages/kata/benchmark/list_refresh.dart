import 'package:kata/kata.dart';

/// Median time to change one label with all enabled rows selected.
void main() {
  print('rows,refresh_us');
  for (final size in [1000, 10000, 100000]) {
    final rows = [
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i', enabled: i.isEven),
    ];
    final renamed = [...rows]..first = const Choice('0', 'New name');
    final list = SelectionController(rows);
    try {
      list.dispatch(SelectionAction.selectAll);
      final samples = <int>[];
      for (var trial = 0; trial < 8; trial++) {
        final watch = Stopwatch()..start();
        final result = list.replaceItems(trial.isEven ? renamed : rows);
        watch.stop();
        if (result != Outcome.changed ||
            list.state.selected.length != size ~/ 2) {
          throw StateError('Unexpected selection after refresh');
        }
        if (trial > 0) {
          samples.add(watch.elapsedMicroseconds);
        }
      }
      samples.sort();
      print('$size,${samples[3]}');
    } finally {
      list.dispose();
    }
  }
}
