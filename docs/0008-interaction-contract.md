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
- An accepted change advances `revision` once. A rejection or no-op keeps
  it, and at most says why in an announcement. Observers are read-only, and writing from one throws.
- Host data changes (`replaceItems`, `FocusGraph.replace`,
  `Arrangement.replaceTiles`) are methods, not intents. Their transitions
  carry a null intent.
- An attempt made by an observer of another attempt, on any controller,
  names it in `Transition.cause`.
- Results are kiso's `ResultCode`s, shared with tagflow and seisei.

`SelectionController`, `PickerController`, `GroupedCursor`, `FocusGraph`,
`Arrangement`, `FreeArrangement`, `Level` and `Commands` implement it. `MoveActive` and `SetSelection` are shared, so a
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
than adding an intent that names an index, so bindings and agents speak one vocabulary and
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

## Values and free placement

`Level` holds numeric values: a slider, a dial, or a drawn shape that fills.
`SetLevel(id, value)` moves to the nearest allowed value and
`StepLevel(id, by)` moves by whole steps, for keys and screen reader
actions. Both commit at once. Between `Grab` and `Drop` they change only the
proposal, so a finger can preview and `Cancel` can restore. Kata says a value
as its number and unit. An app that knows more passes `describe`, and
`level.textFor` gives a binding the same words for its semantics value:

```dart
import 'package:kata/kata.dart';

void main() {
  final level = Level(
    [LevelItem(id: 'sleep', label: 'Sleep', value: 6, max: 12, step: 0.5)],
    describe: (item, value) => '${item.numberFor(value)} of 9 hours',
  )..apply(const SetLevel('sleep', 7.5));
  print(level.state.announcement); // Sleep set to 7.5 of 9 hours.
}
```

`FreeArrangement` places items anywhere on a canvas, in the host's units.
`MoveTo(x, y)`, `MoveBy(dx:, dy:)` and `ScaleBy(factor)` change the grabbed
item's proposal. A drag sends `MoveTo` with where the finger wants the item's
center, so what an edge refused is never lost and nobody has to count it.
Items may overlap, stay inside the canvas, keep their proportions, and are
painted in list order. It is a separate class from `Arrangement` because a
grid cell is a whole number and its tiles push each other away; here nothing
else ever moves. Someone who cannot see the canvas hears a region and what
they covered: "Moon moved to the upper left. Overlaps Timer."

A screen reader action or an agent has no finger to hold an item with. So
every intent that changes the grabbed item also takes an `id`: it then grabs,
changes and drops that item in one transition, one revision and one sentence.
`Nudge(dy: 1, id: 'weather')` works like this on a grid, and `SetLevel` always
has. The rules are those of the three steps: it is refused while a person
holds another item, and an agent needs `Drop` in its grant and may only push
tiles it may write.

`Grab`, `Drop` and `Cancel` are shared by all three, and a person always
wins over an agent:

- A person who grabs or moves what an agent holds takes it over, from where
  the agent had moved it. Setting a `Level` that an agent holds ends the
  agent's grab and commits the person's value.
- An agent's request to change, drop or cancel what a person holds returns
  `unavailable`.
- An agent's grab blocks nobody, and is cancelled when its grant closes.

The committed state saves as `kata.level` and `kata.free_arrangement`,
version 1.

## Agent grants

A controller's `grant(visible:, writable:, intents:)` returns a `Grant`: a
scoped view of its state plus the intent types an agent may apply. An intent
may change only writable IDs, and the grant counts every ID it would touch,
so a `Drop` that would push a read-only tile, or shift a read-only list
item to a new position, is denied. Hidden IDs read as
`denied`, never `unknown`, so an agent cannot probe for them. A request
about the current item, such as `Drop` or `Commit` without an ID, answers as
if there were none when that item is hidden. An announcement
that names a hidden item is left out of the view, or left without that name. `writable` lists only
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

Every controller except `FocusGraph` and `GroupedCursor` offers grants
today.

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

## Recording and replay

`package:kata/recording.dart` records what happened on several named
controllers and replays it: a test that a session still behaves the same, a
demo, or a bug report. It is pure Dart and a separate import.

```dart
import 'dart:convert';

import 'package:kata/kata.dart';
import 'package:kata/recording.dart';

Commands createCommands() => Commands(const [
  Command('tile.refresh', 'Refresh tile'),
  Command('board.edit', 'Edit board'),
]);

void main() {
  final commands = createCommands();
  final palette = commands.palette();
  final recorder = KataRecorder({'commands': commands, 'palette': palette});
  palette
    ..apply(const OpenPicker(), origin: Origin.keyboard)
    ..apply(const Search('edit'), origin: Origin.keyboard)
    ..apply(const Commit(), origin: Origin.keyboard);
  final saved = jsonEncode(kataRecordingFormat.encode(recorder.stop()));

  final recording = kataRecordingFormat.decode(jsonDecode(saved)).body;
  final fresh = createCommands();
  final report = replay(recording, {
    'commands': fresh,
    'palette': fresh.palette(),
  });
  print(report.isMatch); // true
  print(fresh.state.lastRun); // board.edit
}
```

**Steps and effects.** A step holds the controller's name, the intent, the
origin, the result and the time since the start. The commit above also ran a
command, which is an attempt on `commands`. Kata knows the cause, so the
recording nests the run under the commit as an effect:

```json
{"controller": "palette",
 "intent": {"type": "picker.commit", "id": "board.edit"},
 "origin": "keyboard", "result": "changed", "elapsedMicros": 2150000,
 "effects": [{"controller": "commands",
   "intent": {"type": "commands.run", "id": "board.edit"},
   "origin": "keyboard", "result": "changed", "elapsedMicros": 2150000}]}
```

Replay applies only top-level steps and checks that their effects follow, so
the command runs once. The fresh controllers must therefore be connected as
the originals were; a missing or extra effect is a divergence. If the
palette is not recorded, the run is a step of its own and is applied. Work
that an observer starts after an `await` has no cause and is also a step of
its own, so disconnect such observers during a replay.

**Comparing.** `replay` returns a `ReplayReport` with every step as
matched, diverged or skipped, and `divergences` with the expected and actual
attempt. `KataReplayer` takes one `step()` at a time. Kata has no timers: a
demo reads `next`, waits as long as it likes and steps.

**What replay cannot repeat by itself.**

- *Host changes* have a null intent, and the new data is not in the
  recording. The host repeats them in `onHostChange`; without it they are
  skipped, and the report is not a match.
- *Agent steps* run through a grant that replay makes for that one intent,
  so they keep `Origin.agent` and a person's grab still wins. Requests that
  the original grant refused as `denied`, `stale` or `unavailable` never
  changed anything. They are recorded and skipped, which does not count
  against `isMatch` unless something recorded reacted to one.
- *What a grant hid* is not in the recording. An agent's search puts the
  cursor on a match that agent could see, and replay can see them all. A
  `Commit` still names its choice, so the selection comes out the same.
- *Revoking a grant* from an observer, such as a command that stops the
  agent, cannot reach the grants replay makes. The cancelled grab is reported
  as a missing effect.
- *The starting state* is the host's to save, for example with
  `kataArrangementFormat`.

**Bounds.** `KataRecorder(maxSteps:)` keeps the newest steps and counts the
others in `dropped`. The state such a recording starts from is unknown, so
`isComplete` is false and replaying it throws `ArgumentError`.

**Privacy.** Inspection leaves IDs out; a recording cannot. It holds item
IDs, selections and search text in full. Record only when the person knows
about it, and review a recording before it leaves the device.
