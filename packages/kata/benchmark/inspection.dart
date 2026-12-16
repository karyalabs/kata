import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';

/// Measure local inspector reads between cursor moves, excluding JSON and IO.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final items = [
      for (var i = 0; i < size; i++) Choice('$i', 'Row $i', enabled: i.isEven),
    ];
    final inspector = InteractionInspector();
    final list = SelectionController(items);
    final picker = PickerController(items, mode: PickerMode.multiple);
    try {
      list.apply(const SelectAll());
      picker.apply(SetSelection(list.state.selected));
      picker.apply(const OpenPicker());
      _measure(
        inspector,
        inspector.watchSelection(list),
        (by) => list.apply(MoveActive(by: by)),
      );
      _measure(
        inspector,
        inspector.watchPicker(picker),
        (by) => picker.apply(MoveActive(by: by)),
      );
    } finally {
      inspector.dispose();
      list.dispose();
      picker.dispose();
    }
  }
}

void _measure(
  InteractionInspector inspector,
  int target,
  void Function(int) move,
) {
  final first = inspector.read(target)!;
  const reads = 20;

  int run() {
    final timer = Stopwatch()..start();
    for (var i = 0; i < reads; i++) {
      move(i.isEven ? 1 : -1);
      final snapshot = inspector.read(target)!;
      if (snapshot.active != (i.isEven ? 3 : 1) ||
          snapshot.visible.length != first.visible.length ||
          snapshot.selected.length != first.selected.length) {
        throw StateError('Unexpected inspection result');
      }
    }
    timer.stop();
    return timer.elapsedMicroseconds;
  }

  run();
  final samples = List.generate(5, (_) => run())..sort();
  print(
    '${first.kind}, ${first.visible.length} rows, '
    '${samples[2]} µs per $reads moves and reads (median)',
  );
}
