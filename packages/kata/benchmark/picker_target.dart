import 'dart:io';

import 'package:kata/kata.dart';

/// Compile to native code. Report median elapsed microseconds per 100 edits.
void main() {
  stdout.writeln('choices,reopen_us,target_us,filtered_target_us');
  for (final size in [100, 10000, 100000]) {
    final rows = [
      for (var i = 0; i < size; i++) Choice('$i', i.isEven ? 'Other' : 'Match'),
    ];
    final last = rows.last.id;
    final previous = rows[size - 3].id;
    final single = PickerController(rows, initialSelection: [last]);
    final multi = PickerController(rows, mode: PickerMode.multiple)
      ..apply(const OpenPicker());

    final reopen = _median((_) {
      single.apply(const OpenPicker());
      if (single.state.active != last) {
        throw StateError('Wrong restored ID');
      }
      single.apply(const DismissPicker());
    });
    void commit(int step) {
      final id = step.isEven ? last : previous;
      multi.apply(Commit(id));
      if (multi.state.active != id) {
        throw StateError('Wrong target');
      }
    }

    final target = _median(commit);
    multi.apply(const Search('match'));
    final filtered = _median(commit);
    stdout.writeln('$size,$reopen,$target,$filtered');
    single.dispose();
    multi.dispose();
  }
}

int _median(void Function(int) edit) {
  final samples = <int>[];
  for (var trial = 0; trial < 7; trial++) {
    final watch = Stopwatch()..start();
    for (var step = 0; step < 100; step++) {
      edit(step);
    }
    samples.add(watch.elapsedMicroseconds);
  }
  samples.sort();
  return samples[3];
}
