import 'package:kata/kata.dart';

/// Compare keyboard movement with an empty selection and a full selection.
/// The timer excludes construction, selecting the range, and reading the result.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i'),
    ]);
    try {
      _measure(controller);
      controller.apply(MoveActive(by: size - 1, extend: true));
      _measure(controller);
    } finally {
      controller.dispose();
    }
  }
}

void _measure(SelectionController controller) {
  const moves = 100;
  final direction = controller.state.selected.isEmpty ? 1 : -1;

  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < moves; i++) {
      final delta = i.isEven ? direction : -direction;
      if (controller.apply(MoveActive(by: delta), origin: Origin.keyboard) !=
          ResultCode.changed) {
        throw StateError('Expected a different highlighted row');
      }
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  final state = controller.state;
  print(
    '${state.selected.length}/${state.items.length} selected, '
    '${samples[2]} µs per $moves moves (median)',
  );
}
