import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';

/// Measure sparse and unmatched typeahead lookups across list sizes.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++)
        Choice('$i', i == 1 || i == size - 2 ? 'Zebra $i' : 'Alpha $i'),
    ]);
    try {
      _measureSparse(controller, size);
      _measureUnmatched(controller, size);
    } finally {
      controller.dispose();
    }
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

void _measureUnmatched(SelectionController controller, int size) {
  const count = 50;
  final search = ListTypeahead(controller);

  int run() {
    controller.dispatch(SelectionAction.highlight, target: '0');
    search.reset();
    final timer = Stopwatch()..start();
    for (var i = 0; i < count; i++) {
      if (search.handle('q', timestamp: Duration(milliseconds: i * 100))) {
        throw StateError('Expected unmatched key at iteration $i');
      }
    }
    timer.stop();
    if (controller.state.active != '0') {
      throw StateError('Unmatched typeahead moved the cursor');
    }
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$size rows, ${samples[2]} µs per $count unmatched presses (median)');
}
