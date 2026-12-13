# Picker movement

Run from the workspace root with the Dart SDK used by Flutter 3.50.3.

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/picker.dart -o build/picker-bench
./build/picker-bench
```

The CSV reports medians over seven trials in microseconds. A zero means
the median was below the timer's resolution. Each trial changes the query,
times the first move separately, then alternates 1,000 adjacent steps.
Every fifth row is disabled. Filtering, observers and rendering are excluded.

Movement starts at `PickerState.activeIndex` and scans only as far as the
requested eligible destination or the edge. An adjacent enabled choice
takes one step even in a large list. Crossing a long disabled run or
jumping to the end can still visit the entire filtered list. Filtering
still checks every label. The benchmark makes no claim about frame time
or the number of widgets a host builds.
