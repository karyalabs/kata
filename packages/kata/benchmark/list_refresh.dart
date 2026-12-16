import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';

/// Median time to change one label with all enabled rows selected.
void main() {
  print('rows,refresh_us,with_inspection_us');
  for (final size in [1000, 10000, 100000]) {
    final rows = [
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i', enabled: i.isEven),
    ];
    final renamed = [...rows]..first = const Choice('0', 'New name');
    final list = SelectionController(rows);
    final inspector = InteractionInspector();
    try {
      list.dispatch(SelectionAction.selectAll);
      final direct = _measure(list, rows, renamed);
      final target = inspector.watchSelection(list);
      final watched = _measure(
        list,
        rows,
        renamed,
        read: () {
          if (inspector.read(target)!.selected.length != size ~/ 2) {
            throw StateError('Unexpected inspection result');
          }
        },
      );
      print('$size,$direct,$watched');
    } finally {
      inspector.dispose();
      list.dispose();
    }
  }
}

int _measure(
  SelectionController list,
  List<Choice> rows,
  List<Choice> renamed, {
  void Function()? read,
}) {
  final samples = <int>[];
  for (var trial = 0; trial < 8; trial++) {
    final watch = Stopwatch()..start();
    final result = list.replaceItems(trial.isEven ? renamed : rows);
    read?.call();
    watch.stop();
    if (result != ResultCode.changed ||
        list.state.selected.length != rows.length ~/ 2) {
      throw StateError('Unexpected selection after refresh');
    }
    if (trial > 0) {
      samples.add(watch.elapsedMicroseconds);
    }
  }
  samples.sort();
  return samples[3];
}
