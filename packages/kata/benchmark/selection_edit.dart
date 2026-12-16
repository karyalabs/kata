import 'package:kata/kata.dart';

/// Measure selection edits on large collections, excluding setup and observers.
void main() {
  for (final size in [1000, 10000, 100000]) {
    final items = [for (var i = 0; i < size; i++) Choice('$i', 'Row $i')];
    _measureSelectionToggle(items, size);
    _measureSelectAllAndExtend(items, size);
    _measurePickerToggle(items, size);
  }
}

void _measureSelectionToggle(List<Choice> items, int size) {
  final controller = SelectionController(items);
  try {
    controller.apply(const SelectAll());
    final last = '${size - 1}';

    int run() {
      final timer = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        controller.apply(Toggle(last));
      }
      timer.stop();
      return timer.elapsedMicroseconds;
    }

    run();
    final samples = List.generate(5, (_) => run())..sort();
    print(
      'selection toggle, $size rows, ${samples[2]} µs per 20 edits (median)',
    );
  } finally {
    controller.dispose();
  }
}

void _measureSelectAllAndExtend(List<Choice> items, int size) {
  final controller = SelectionController(items);
  try {
    int run() {
      controller.apply(const ClearSelection());
      controller.apply(MoveActive(by: -(size - 1)));
      final timer = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        controller.apply(MoveActive(by: size - 1, extend: true));
        controller.apply(const SelectAll());
      }
      timer.stop();
      return timer.elapsedMicroseconds;
    }

    run();
    final samples = List.generate(5, (_) => run())..sort();
    print(
      'selection extend+selectAll, $size rows, '
      '${samples[2]} µs per 10 cycles (median)',
    );
  } finally {
    controller.dispose();
  }
}

void _measurePickerToggle(List<Choice> items, int size) {
  final picker = PickerController(items, mode: PickerMode.multiple);
  try {
    picker.apply(SetSelection([for (final item in items) item.id]));
    picker.apply(const OpenPicker());
    final last = '${size - 1}';

    int run() {
      final timer = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        picker.apply(Commit(last));
      }
      timer.stop();
      return timer.elapsedMicroseconds;
    }

    run();
    final samples = List.generate(5, (_) => run())..sort();
    print(
      'picker commit toggle, $size rows, ${samples[2]} µs per 20 edits (median)',
    );
  } finally {
    picker.dispose();
  }
}
