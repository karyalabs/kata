# Interaction benchmarks

Run from the workspace root with the Dart SDK used by Flutter 3.50.3.

## Typeahead near the end of a list

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/typeahead.dart -o build/typeahead-bench
./build/typeahead-bench
```

Repeat the first letter of 100 adjacent matching labels, ending on the last
row. The median of five trials includes finding the cursor on the first key.
Following keys resume at the previous match until the prefix resets or the
controller revision changes. An unmatched prefix can still scan every row.
The benchmark excludes constructing the list and rendering the result.

## Picker movement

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

## Inspection during keyboard movement

```sh
dart compile exe packages/kata/benchmark/inspection.dart -o build/inspection-bench
./build/inspection-bench
```

Each trial alternates 20 cursor moves and local inspector reads. Every other
row is disabled and every enabled row is selected. The median of five trials
excludes setup, the first read, serialization, VM transport and panel rendering.
The benchmark checks the cursor and counts after every move. It does not
measure filtering or changing the selection.
