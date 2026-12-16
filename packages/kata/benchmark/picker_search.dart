import 'dart:io';

import 'package:kata/kata.dart';

/// Measure picker search narrowing, non-narrowing switches, and open refresh.
/// Compile to native code before timing.
void main() {
  stdout.writeln(
    'choices,refine_7_steps_us,non_narrowing_2_steps_us,replace_open_us',
  );
  for (final size in [1000, 10000, 100000]) {
    final choicesA = [
      for (var i = 0; i < size; i++)
        Choice('$i', 'Project $i', enabled: i % 5 != 0),
    ];
    final choicesB = [
      for (var i = 0; i < size; i++)
        Choice(
          '$i',
          i == 0 ? 'Project 0 updated' : 'Project $i',
          enabled: i % 5 != 0,
        ),
    ];

    final picker = PickerController(choicesA);
    try {
      picker.apply(const OpenPicker());
      final refineUs = _measureRefine(picker);
      final nonNarrowingUs = _measureNonNarrowing(picker);
      final replaceOpenUs = _measureReplaceOpen(picker, choicesA, choicesB);
      stdout.writeln('$size,$refineUs,$nonNarrowingUs,$replaceOpenUs');
    } finally {
      picker.dispose();
    }
  }
}

int _medianOfFive(int Function() run) {
  run();
  final samples = List.generate(5, (_) => run())..sort();
  return samples[2];
}

int _measureRefine(PickerController picker) {
  return _medianOfFive(() {
    picker.apply(const Search(''));
    final timer = Stopwatch()..start();
    picker.apply(const Search('p'));
    picker.apply(const Search('pr'));
    picker.apply(const Search('pro'));
    picker.apply(const Search('proj'));
    picker.apply(const Search('proje'));
    picker.apply(const Search('projec'));
    picker.apply(const Search('project 99'));
    timer.stop();
    if (picker.state.active != '99') {
      throw StateError('Unexpected active choice: ${picker.state.active}');
    }
    return timer.elapsedMicroseconds;
  });
}

int _measureNonNarrowing(PickerController picker) {
  return _medianOfFive(() {
    picker.apply(const Search('project 99'));
    final timer = Stopwatch()..start();
    picker.apply(const Search('project 88'));
    picker.apply(const Search('project 77'));
    timer.stop();
    if (picker.state.active != '77') {
      throw StateError('Unexpected active choice: ${picker.state.active}');
    }
    return timer.elapsedMicroseconds;
  });
}

int _measureReplaceOpen(
  PickerController picker,
  List<Choice> choicesA,
  List<Choice> choicesB,
) {
  picker.apply(const DismissPicker());
  picker.apply(const OpenPicker());
  picker.apply(const Search('project'));
  var useB = false;
  return _medianOfFive(() {
    useB = !useB;
    final next = useB ? choicesB : choicesA;
    final timer = Stopwatch()..start();
    final outcome = picker.replaceItems(next);
    timer.stop();
    if (outcome != ResultCode.changed || picker.state.active != '1') {
      throw StateError(
        'Unexpected replace outcome=$outcome active=${picker.state.active}',
      );
    }
    return timer.elapsedMicroseconds;
  });
}
