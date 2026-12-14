import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';

/// Measure sparse and unmatched typeahead lookups across list sizes.
void main() {
  for (final size in [1000, 10000, 100000]) {
    _measureCold(size, 257);
    _measureCold(size, size - 1);
    _measureCold(size, null);
    final controller = SelectionController([
      for (var i = 0; i < size; i++)
        Choice('$i', i == 1 || i == size - 2 ? 'Zebra $i' : 'Alpha $i'),
    ]);
    try {
      _measureSparse(controller, size);
      _measureUnmatched(controller, size, start: 0);
      _measureUnmatched(controller, size, start: size - 1);
    } finally {
      controller.dispose();
    }
  }
}

void _measureCold(int size, int? match) {
  final controller = SelectionController([
    for (var i = 0; i < size; i++)
      Choice('$i', i == match ? 'Zebra' : 'Alpha $i'),
  ]);
  try {
    int run() {
      controller.dispatch(SelectionAction.highlight, target: '0');
      // reset() intentionally keeps the index. A new instance starts cold.
      final search = ListTypeahead(controller);
      final timer = Stopwatch()..start();
      final found = search.handle('z', timestamp: Duration.zero);
      timer.stop();
      if (found != (match != null) ||
          controller.state.active != '${match ?? 0}') {
        throw StateError('Unexpected first match');
      }
      return timer.elapsedMicroseconds;
    }

    run();
    final samples = List.generate(15, (_) => run())..sort();
    print(
      '$size rows, ${samples[7]} µs cold, index ${match ?? "none"} (median)',
    );
  } finally {
    controller.dispose();
  }
}

void _measureSparse(SelectionController controller, int size) {
  const count = 50;
  final search = ListTypeahead(controller);

  int run() {
    controller.dispatch(SelectionAction.highlight, target: '0');
    search.reset();
    final timer = Stopwatch()..start();
    for (var i = 0; i < count; i++) {
      if (!search.handle('z', timestamp: Duration(milliseconds: i * 100))) {
        throw StateError('Expected sparse match at iteration $i');
      }
    }
    timer.stop();
    if (controller.state.active != '${size - 2}') {
      throw StateError('Typeahead did not land on the expected sparse match');
    }
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$size rows, ${samples[2]} µs per $count sparse matches (median)');
}

void _measureUnmatched(
  SelectionController controller,
  int size, {
  required int start,
}) {
  const count = 50;
  final search = ListTypeahead(controller);

  int run() {
    controller.dispatch(SelectionAction.highlight, target: '$start');
    search.reset();
    final timer = Stopwatch()..start();
    for (var i = 0; i < count; i++) {
      if (search.handle('q', timestamp: Duration(milliseconds: i * 100))) {
        throw StateError('Expected unmatched key at iteration $i');
      }
    }
    timer.stop();
    if (controller.state.active != '$start') {
      throw StateError('Unmatched typeahead moved the cursor');
    }
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print(
    '$size rows, ${samples[2]} µs per $count unmatched presses from index $start (median)',
  );
}
