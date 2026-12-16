import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';

/// Compare the projection cost of polling a range during keyboard edits.
void main() {
  print('rows,full_us,summary_us');
  for (final size in [1000, 10000, 100000]) {
    final list = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Choice $i'),
    ]);
    final inspector = InteractionInspector();
    try {
      final target = inspector.watchSelection(list);
      list.apply(MoveActive(by: size - 1, extend: true));
      final full = _measure(list, () => inspector.read(target)!);
      final summary = _measure(list, () => inspector.readSummary(target)!);
      print('$size,$full,$summary');
    } finally {
      inspector.dispose();
      list.dispose();
    }
  }
}

int _measure(SelectionController list, InspectionSnapshot Function() read) {
  final initial = read();
  final samples = <int>[];
  for (var trial = 0; trial < 6; trial++) {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      list.apply(MoveActive(by: i.isEven ? -1 : 1, extend: true));
      final snapshot = read();
      final expected = initial.visibleCount - (i.isEven ? 1 : 0);
      if (snapshot.selectedCount != expected ||
          snapshot.selected.length != (snapshot.isSummary ? 5 : expected) ||
          !snapshot.activeSelected) {
        throw StateError('Unexpected range projection');
      }
    }
    if (trial > 0) {
      samples.add(watch.elapsedMicroseconds);
    }
  }
  samples.sort();
  return samples[2];
}
