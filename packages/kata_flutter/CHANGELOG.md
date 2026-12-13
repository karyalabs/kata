## 0.0.1-dev.0

Unreleased development snapshot.

- Bind selection and pickers to Flutter focus, keyboard, pointer and semantics.
- Add fixed-extent lazy lists and ordered and spatial focus regions.

Upgrade earlier checkouts to Flutter 3.50.0 or newer. Existing variable-size
lists can keep `KataList`. Use `KataList.lazy` with a bounded viewport and
a fixed `itemExtent` including spacing.
