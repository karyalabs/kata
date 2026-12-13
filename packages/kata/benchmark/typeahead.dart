import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';

/// Cycle through adjacent matches near the end of an in-memory list.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Project $i'),
    ]);
    try {
      _measure(controller, size);
    } finally {
      controller.dispose();
    }
  }
}

void _measure(SelectionController controller, int size) {
  const count = 100;
  final start = size - count - 1;
  final search = ListTypeahead(controller);

  int run() {
    controller.dispatch(SelectionAction.highlight, target: '$start');
    search.reset();
    final timer = Stopwatch()..start();
    for (var i = 0; i < count; i++) {
      search.handle('p', timestamp: Duration(milliseconds: i * 100));
    }
    timer.stop();
    if (controller.state.active != '${size - 1}') {
      throw StateError('Typeahead did not reach the last match');
    }
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print('$size rows, ${samples[2]} µs per $count adjacent matches (median)');
}
