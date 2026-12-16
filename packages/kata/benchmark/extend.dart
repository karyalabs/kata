import 'package:kata/kata.dart';

/// Time a two-row range at the end of increasingly long collections.
/// Run with dart compile exe benchmark/extend.dart -o /tmp/kata-extend.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final controller = SelectionController([
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i'),
    ]);
    try {
      controller.apply(MoveActive(by: size - 1));
      controller.apply(const MoveActive(by: 0, extend: true));
      _measure(controller);
      final samples = List.generate(5, (_) => _measure(controller))..sort();
      print('$size rows, ${samples[2]} µs per 100 extensions (median)');
    } finally {
      controller.dispose();
    }
  }
}

int _measure(SelectionController controller) {
  final timer = Stopwatch()..start();
  for (var i = 0; i < 100; i++) {
    final outcome = controller.apply(
      MoveActive(by: i.isEven ? -1 : 1, extend: true),
      origin: Origin.keyboard,
    );
    if (outcome != ResultCode.changed) {
      throw StateError('Expected the range to grow or shrink');
    }
  }
  timer.stop();
  return timer.elapsedMicroseconds;
}
