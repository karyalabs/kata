import 'dart:io';

import 'package:kata/kata.dart';

/// A repeatable controller benchmark. Compile to native code before timing.
/// The first move includes any lazy indexing after the query changes.
void main() {
  stdout.writeln('choices,first_move_us,1000_more_moves_us');
  for (final size in [100, 1000, 10000]) {
    final picker = PickerController([
      for (var i = 0; i < size; i++)
        Choice('$i', 'Project $i', enabled: i % 5 != 0),
    ]);
    picker.apply(const OpenPicker());
    final first = <int>[];
    final repeated = <int>[];

    for (var trial = 0; trial < 7; trial++) {
      // Change the filter while matching the same rows each time.
      picker.apply(Search(trial.isEven ? 'project' : 'proj'));
      final watch = Stopwatch()..start();
      picker.apply(const MoveActive(by: 1));
      watch.stop();
      first.add(watch.elapsedMicroseconds);

      watch
        ..reset()
        ..start();
      for (var step = 0; step < 1000; step++) {
        picker.apply(MoveActive(by: step.isEven ? 1 : -1));
      }
      watch.stop();
      repeated.add(watch.elapsedMicroseconds);
      if (picker.state.active != '2') {
        throw StateError('Unexpected destination: ${picker.state.active}');
      }
      picker.apply(const MoveActive(by: -1));
    }

    first.sort();
    repeated.sort();
    stdout.writeln('$size,${first[3]},${repeated[3]}');
    picker.dispose();
  }
}
