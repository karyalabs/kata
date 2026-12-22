## 0.0.1-dev.0

Unreleased development snapshot.

- Bind selection and pickers to Flutter focus, keyboard, pointer and semantics.
- Add fixed-extent lazy lists and ordered and spatial focus regions.
- Add `KataArrangementGrid`, which lays out an `Arrangement` and moves and
  resizes tiles by keyboard, long press and drag, and screen reader actions,
  announcing each result. The other tiles make room during a move and slide
  to their new places. `KataArrangementResizeHandle` resizes by drag, and a
  touch on it never scrolls the page or moves the tile.
- Add `KataLevelControl`, which turns one value of a `Level` into a slider the
  host draws: drag along either axis, step by keys, or adjust it as a native
  slider with a screen reader. Several faders of one level can be dragged at
  once.
- Add `KataFreeCanvas`, which shows a `FreeArrangement` and moves and scales
  its items by long press and drag, pinch, keys and screen reader actions,
  announcing where each one lands.
- In all three, set `editable: false` to show without changing, and a grab the
  widget can no longer finish is cancelled. The grid and the canvas scroll the
  page when a drag nears its edge or a key moves an item out of view, also
  from inside a list that does not scroll itself, and a
  drag announces only its grab and its end.
- `onActivate` on the grid and the canvas opens an item by tap, Enter or a
  screen reader. Outside edit mode a screen reader can use the controls inside
  a tile.
- Add `KataCommandShortcuts`, which runs `Commands` from host-bound keys and
  can open a command palette. Nested ones each keep to their own registry, and
  `autofocus` makes them work before anything on the page has focus.
- An open `KataPicker` no longer makes its text field part of the trigger's
  button for screen readers.

Upgrade earlier checkouts to Flutter 3.50.0 or newer. Existing variable-size
lists can keep `KataList`. Use `KataList.lazy` with a bounded viewport and
a fixed `itemExtent` including spacing.
