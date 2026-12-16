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
      picker.open();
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
    picker.search('');
    final timer = Stopwatch()..start();
    picker.search('p');
    picker.search('pr');
    picker.search('pro');
    picker.search('proj');
    picker.search('proje');
    picker.search('projec');
    picker.search('project 99');
    timer.stop();
    if (picker.state.active != '99') {
      throw StateError('Unexpected active choice: ${picker.state.active}');
    }
    return timer.elapsedMicroseconds;
  });
}

int _measureNonNarrowing(PickerController picker) {
  return _medianOfFive(() {
    picker.search('project 99');
    final timer = Stopwatch()..start();
    picker.search('project 88');
    picker.search('project 77');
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
  picker.dismiss();
  picker.open();
  picker.search('project');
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
