## 0.0.1-dev.0

Unreleased development snapshot.

- Bind selection and pickers to Flutter focus, keyboard, pointer and semantics.
- Add fixed-extent lazy lists and ordered and spatial focus regions.
- Add `KataArrangementGrid`, which lays out an `Arrangement` and moves and
  resizes tiles by keyboard, long press and drag, and screen reader actions,
  announcing each result. The other tiles make room during a move and slide
  to their new places. `KataArrangementResizeHandle` resizes by drag.
- Add `KataLevelControl`, which turns one value of a `Level` into a slider the
  host draws: drag along either axis, step by keys, or adjust it as a native
  slider with a screen reader.
- Add `KataFreeCanvas`, which shows a `FreeArrangement` and moves and scales
  its items by long press and drag, pinch, keys and screen reader actions,
  announcing where each one lands.
- Add `KataCommandShortcuts`, which runs `Commands` from host-bound keys and
  can open a command palette.

Upgrade earlier checkouts to Flutter 3.50.0 or newer. Existing variable-size
lists can keep `KataList`. Use `KataList.lazy` with a bounded viewport and
a fixed `itemExtent` including spacing.
