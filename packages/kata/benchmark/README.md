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
Each key looks up the active ID in the current selection snapshot. The
benchmark excludes constructing the list and rendering the result.

## Sparse and unmatched typeahead

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/typeahead_sparse.dart -o build/typeahead-sparse-bench
./build/typeahead-sparse-bench
```

For each size (1,000, 10,000 and 100,000 rows), the cold measurements
create a fresh typeahead for each of 15 trials. They time the first key
with a match at index 257, a match at the last row or no match. Warm
measurements reuse the index across five trials of 50 sparse matches
or 50 misses. All report medians and exclude list setup and rendering.

The repeated miss benchmark starts at both the first and last row. Each
miss resets the prefix, so this also checks the cost of locating the cursor
when the cached initial has no matches.

Default matching tries 256 nearby rows directly. Longer searches collect
positions for the requested initial in traversal order, stopping at the
first match. Cycling can resume the scan or reuse cached positions. A new
initial can still scan the whole list. Jumping beyond a partial index can
restart that initial's scan. Replacing the rows invalidates the cache.
Custom normalizers continue to use linear matching.

## Refreshing a fully selected list

Compile `packages/kata/benchmark/list_refresh.dart` with `dart compile exe`.
The benchmark alternates a single label across two snapshots, with every
other row disabled and all enabled rows selected. It reports the median of
seven refreshes in microseconds after warmup. IDs and enabled flags stay
in order, allowing the controller to keep the selection and focus order.
A changed label still advances the revision and closes existing grants.
The second timing includes a full inspector read after each replacement.
Registration and the warmup read are outside the measured samples.

## Flutter lazy list attachment

```sh
cd packages/kata_flutter
flutter test --no-pub benchmark/list_attachment.dart
```

Measure the first frame of a newly mounted lazy list over an existing
controller. Each size uses three warmups and seven measured mounts, with
a full unmount between trials. Compare medians on the same machine. These
widget-test timings include layout and painting in the test harness and
do not predict release frame times.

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

## Picker search and open refresh

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/picker_search.dart -o build/picker-search-bench
./build/picker-search-bench
```

The CSV reports medians over five trials in microseconds across 1,000,
10,000, and 100,000 choices (`Project i`, with every fifth row disabled),
excluding setup and a warmup pass. Each size measures a seven-step narrowing
sequence (`p` through `project 99`), two non-narrowing query switches
(`project 88` then `project 77`), and an open `replaceItems` call while
`project` is active and the highlighted choice survives.

Default ASCII queries match without allocating lowercased label strings and
narrow from `PickerState.visible` when the new normalized needle contains the
previous non-empty needle. Open collection refreshes reuse a surviving
enabled cursor index without constructing focus-order maps.
The replacement changes a label while retaining all IDs in order. This
allows the next snapshot to reuse the source positions while reevaluating
the filter and enabled state. Reordering or removing IDs requires a new index.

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

## Repeating an absolute selection

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/retry.dart -o build/retry-bench
./build/retry-bench
```

Each sample sends 20 unchanged requests at the current revision, through a
grant for select and deselect. The first two cases start with all rows
selected. The third leaves only the last row unselected. The median of five samples excludes setup and observers.
Repeated select and deselect requests check membership before copying it.
Select All can use the enabled count when there is no range anchor to clear.

## Agent sessions

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/session.dart -o build/session-bench
dart compile exe packages/kata/benchmark/session_page.dart -o build/session-page-bench
./build/session-bench
./build/session-page-bench
```

The first reports 20 `describe` calls on a two-row grant (`[last, '0']`, with
`last` writable), then 20 rounds of opening a new session and describing it.
The second reports 20 reads of the final 20 rows of a fully visible grant.
Both report the median of five trials after a warmup and exclude controller
setup and JSON encoding.

Every read builds the visible view from the current state, so its cost grows
with the whole list, not only with the grant or the page. Paging bounds what
an agent receives, not what the host scans.

## Editing a large selection

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/selection_edit.dart -o build/selection-edit-bench
./build/selection-edit-bench
```

Each sample measures 20 toggles on a full selection, 10 cycles of full-list
range extension followed by Select All, and 20 multi-select picker commits on a
full selection. The median of five samples excludes setup and observers.
`SelectionController` shares range views and chunked bitsets instead of
rebuilding hash sets on every write; `PickerController` uses an ordered delta
overlay that compacts every 64 edits.

## Reopen and commit by ID

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/picker_target.dart -o build/picker-target
./build/picker-target
```

Each column reports the median time in microseconds for 100 operations
over seven trials. Reopen restores one saved choice at the end, then
dismisses. Targeted commits alternate between the last two matching IDs
in a multiple picker, first unfiltered and then with half the rows visible.
Collection creation and search run outside the timed sections.

`PickerState.visibleIndexOf` uses the snapshot's ID index directly for
unfiltered results. Filtered results preserve source order, so a binary
search resolves visible positions without a second map per query.

## Inspecting a changing selection

```sh
mkdir -p build
dart compile exe packages/kata/benchmark/inspection_range.dart -o build/inspection-range
./build/inspection-range
```

Compare full and summary projections during 20 alternating range edits near
the end of each list. Each column reports the median microseconds across
five trials after a warmup. The timer excludes registration, first row
projection, JSON encoding and VM transport.
