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
blank ID throws `DecodeException`. `KataIntent.schemas` gives a named kiso
`ObjectSchema` for each wire type's fields, so a model with guided
generation can fill them. This is what agents, recording and
replay (Shiken) build on.

## Announcements live in state

`Arrangement` writes a screen reader announcement into its state from the
same rule that decides the move, so the text cannot drift from behavior and
is testable in pure Dart. A move refused at an edge changes only the
announcement and keeps the revision.

`Arrangement.grid` and `Arrangement.list` are one controller in two modes:
they share the intents, the grab and the grant, and differ only in where a
drop lands and in the words. A list reuses `Nudge(dy:)` for steps rather
than adding `MoveTo(index)`, so bindings and agents speak one vocabulary and
a relative step cannot name a position made stale by a concurrent change.
`Resize` and horizontal nudges are `unavailable` in a list.

The committed layout (`state.layout`, never the grab or proposal) saves as
a `kata.arrangement` version 1 envelope and comes back through
`Arrangement.restore`:

```json
{"format": "kata.arrangement", "version": 1,
 "body": {"mode": "list", "columns": 1, "tiles": [{"id": "weather",
   "label": "Weather", "column": 0, "row": 0, "width": 1, "height": 1}]}}
```

## Agent grants

A controller's `grant(visible:, writable:, intents:)` returns a `Grant`: a
scoped view of its state plus the intent types an agent may apply. An intent
may change only writable IDs, and the grant counts every ID it would touch,
so a `Drop` that would push a read-only tile, or shift a read-only list
item to a new position, is denied. Hidden IDs read as
`denied`, never `unknown`, so an agent cannot probe for them. An announcement
that names a hidden tile is left out of the view. `writable` lists only
enabled items, and an ID the controller does not have is an `ArgumentError`
for the host. A grant closes when the host replaces the controller's data or
disposes it, and a closed grant can no longer be read.

`AgentSession` (in `package:kata/agent.dart`) names grants behind one
session ID and a lifetime. `describe()` returns a `kata.session` envelope;
`apply(request)` takes a `kata.agent` envelope whose revision is the grant's
and returns a kiso `Result` carrying that grant's fresh description:

```dart
final session = AgentSession(
  grants: {'board': board.grant(visible: ids, writable: ids)},
  lifetime: const Duration(minutes: 15),
);
```

```json
{"format": "kata.agent", "version": 1, "revision": 4,
 "body": {"session": "…", "grant": "board",
          "intent": {"type": "arrangement.grab", "id": "weather"}}}
```

An agent in the same isolate can pass a typed intent to
`session.applyIntent(const Grab('weather'), session:, grant:, revision:)`
instead. [RFC 0004](0004-agent-sessions.md) covers trust, retries and what
each result means.

Selection, picker, arrangement and commands offer grants today.

**Paging.** Every grant names the key of its item list in its view
(`itemsKey`: `items`, `results`, `tiles` or `commands`). The host calls
`session.page('list', limit: 50, after: cursor)`, or `describe(limit: 50)`
for the first page of every grant. A page keeps the view's other keys
whole, slices the items, lists only the writable IDs on the page and adds
`{"offset", "total", "after"?}`. The opaque `after` cursor binds the
session, grant and revision: a cursor from before any change is `stale`, so
the agent starts again from the first page. Paging bounds what the agent
receives. The host still builds the whole visible view for each page.

**Batches.** A request body may carry `intents: [...]` instead of `intent`.
Kata cannot roll back across controllers, so a batch is not all or
nothing. It is checked first (every intent decodes, every type is allowed,
the revision is current; otherwise nothing runs), then applied in order,
each at the revision the last one left, stopping at the first rejection.
The value adds `results`, the codes of the intents that ran. A batch that
changed anything is `changed`, even when it stopped early; one that
changed nothing returns the stopping rejection. For an atomic selection
edit, allow `UpdateMembership` on the grant. It checks every ID before
changing any row, keeps rows it does not name, including private ones, and
leaves the cursor and range anchor in place.

## Inspection

`InteractionInspector.watch(controller, label:)` observes any
`Interaction`, such as an `Arrangement`, `Commands` or a `FocusGraph`. Its
history records each attempt's intent wire type, origin, result and
revisions, never intent fields or IDs. `watchSelection`, `watchPicker` and
`watchGrouped` keep their richer, controller-specific views.

## Commands

`Commands` is a registry of named actions (`Command(id, label,
description:, shortcut:, enabled:)`). `apply(RunCommand(id))` returns
`unknown` or `disabled`, or records `lastRun` and advances the revision; the
host performs the effect when it sees the accepted transition. `palette()`
returns a command-mode `PickerController` whose commits run commands, and
`grant(allowed:)` lets an agent run a named subset. Changing availability
goes through `replaceCommands`, which updates palettes and closes grants.
