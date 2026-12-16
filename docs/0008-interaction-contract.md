# RFC 0008 · One interaction contract

**Experimental** · [Tracking issue](https://github.com/karyalabs/kata/issues/288)

Each controller used to grow its own observation model, result type and
action enum. Inspection, agent grants and bridges then had to learn every
controller separately. Now they share one shape.

## The contract

```dart
abstract interface class Interaction<S, I extends KataIntent> {
  S get state;
  int get revision;
  Stream<Transition<S, I>> get transitions;
  ResultCode apply(I intent, {Origin origin = Origin.app});
  void dispose();
}
```

- `apply` is synchronous. Every attempt emits exactly one `Transition`
  (before, after, intent, origin, result) before it returns.
- An accepted change advances `revision` once. A rejection or no-op reuses
  the old state. Observers are read-only, and writing from one throws.
- Host data changes (`replaceItems`, `FocusGraph.replace`,
  `Arrangement.replaceTiles`) are methods, not intents. Their transitions
  carry a null intent.
- Results are kiso's `ResultCode`s, shared with tagflow and seisei.

`SelectionController`, `PickerController`, `GroupedCursor`, `FocusGraph` and
`Arrangement` implement it. `MoveActive` and `SetSelection` are shared, so a
picker and a list accept the same move and selection intents.

## Typed intents

Intents are sealed classes per controller (`Toggle('orbit')`,
`MoveActive(by: 1, extend: true)`, `MoveFocus(FocusDirection.down)`,
`Grab('weather')`), so the compiler catches a missing target. They are plain
data and round-trip as JSON in one envelope format:

```json
{"format": "kata.intent", "version": 1,
 "body": {"type": "selection.toggle", "id": "orbit"}}
```

Decoding is strict: an unknown type, a missing field, an extra field or a
blank ID throws `DecodeException`. This is what agents, recording and
replay (Shiken) build on.

## Announcements live in state

`Arrangement` writes a screen reader announcement into its state from the
same rule that decides the move, so the text cannot drift from behavior and
is testable in pure Dart. A move refused at an edge changes only the
announcement and keeps the revision.
