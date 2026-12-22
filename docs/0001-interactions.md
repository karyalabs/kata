# RFC 0001 · A shared interaction model

**Status** — Proposed, with an executable selection experiment.

## What should survive a redesign?

Imagine changing a project picker from a desktop sidebar to a touch-friendly
list. The items have different padding, the focus outline changes, and the
sidebar gains a keyboard shortcut. A disabled item must still stay disabled.
An agent working with an old snapshot must still fail predictably.

The proposal is to put those invariants in Dart. Flutter manages input and
accessibility. The app decides what to draw and which capabilities to expose.

## A worked example

Atlas, Orbit, Lumen and Mesa appear in that order. Lumen is disabled.

| Input | Active | Anchor | Selected | Revision | Outcome |
| --- | --- | --- | --- | --- | --- |
| Mount | Atlas | — | — | 0 | — |
| Space | Atlas | Atlas | Atlas | 1 | changed |
| Agent reads Orbit | Atlas | Atlas | Atlas | 1 | read only |
| Shift + End | Mesa | Atlas | Atlas, Orbit, Mesa | 2 | changed |
| Agent deselects Orbit using revision 1 | Mesa | Atlas | Atlas, Orbit, Mesa | 2 | stale |
| Agent retries using a fresh snapshot | Mesa | Atlas | Atlas, Mesa | 3 | changed |

The final command changes membership without moving keyboard focus. A later
Shift gesture replaces the selection with the inclusive range from the anchor,
so it can include Orbit again. This is a deliberate policy for the experiment.

## Multi-select keyboard behavior

The Flutter and native browser labs replay the same
[key sequences](../example/test/fixtures/list_keyboard.json). Focus stays
on the list. The cursor, range anchor and selected rows are independent.

| Keys | Behavior |
| --- | --- |
| Type a label prefix | Move the cursor and preserve the anchor and selection. |
| Ctrl+A or Command+A | Select all enabled rows, keep the cursor and clear the anchor. |
| Up, Down, Home, End | Move among enabled rows without changing selection. |
| Space, Enter, keypad Enter | Toggle the active row once per press and set the anchor. |
| Shift with a movement key | Move and select the inclusive range from the anchor. |
| Shift+Space | Select the range to the current row without moving it. |

After scrolling a focused list by touch or pointer, the next handled keyboard
action reveals the active row even if the cursor stays put. An unmatched
prefix leaves the viewport alone. After Select All, the next Shift gesture
starts a new range at the current cursor.

Movement can repeat while held. With no existing anchor, range selection
starts at the cursor before the gesture. The Flutter activation-only mode
keeps Shift+Space unbound. It opens items with an unmodified activation key.

Run `flutter test test/list_keyboard_test.dart` in `example`. After building
the lab and [installing browser dependencies](0002-picker-composition.md),
run `node --test tool/browser/list-keyboard.test.js` from the repository root.
Set `KATA_BROWSER` to `firefox` or `webkit` to repeat the browser checks.

## Contracts under test

- **Identity.** Each controller owns a fixed ordered collection. IDs are
  unique, nonblank strings. Labels may repeat. Replacing the controller starts
  a new session. Discard pending commands and revoke old grants first.
- **Navigation.** Active means the keyboard cursor inside a collection. Flutter
  separately owns actual focus. Arrows stop at boundaries. Disabled rows never
  receive the cursor. A collection with no enabled rows has no active ID.
- **Selection.** Toggle moves both cursor and anchor. Extend starts from the
  anchor or the old cursor. Absolute select and deselect leave both untouched.
  Clear removes membership and the anchor. Repeated absolute writes can be
  unchanged. One changed command increments the revision exactly once.
- **Observation.** A synchronous broadcast carries the before and after states,
  action, target, origin and outcome. Subscribers may inspect state but cannot
  synchronously dispatch again. Subscribe after reading current state. The
  controller retains no history. The lab keeps four entries. A closed grant
  returns before reaching the controller and emits no controller event.
- **Ownership.** The app creates and disposes the controller. The Flutter
  binding owns its focus node and subscription. Replacing the binding's
  controller detaches the old listener. Item builders supply presentation only.
- **Composition.** We are testing a concrete API before extracting a generic
  behavior engine. The list calls one controller. A future combobox will need
  selection, query text, popup dismissal and focus restoration to cooperate.
  Those interactions will determine which interfaces deserve to be shared.

## Authority and privacy

A grant is an object held by trusted code. The host explicitly supplies the
IDs visible to that grant, a subset it can write and the intent types it
allows. The default write set is empty. An absolute write can be retried as a
no-op at the current revision. Requests for hidden and unknown IDs both return
denied. A disabled item cannot be changed. Each request carries the revision
from that same live grant. [RFC 0008](0008-interaction-contract.md#agent-grants)
describes grants and the sessions that carry them.

The revision covers the whole controller, including navigation. It can reveal
that something else changed. A stricter privacy boundary needs a separate
controller. The raw event stream contains targets, including rejected ones.
Keep it local. Never hand an untrusted client the controller, raw events or a
choice of grant. An origin label is diagnostic only.

There is no transport, authentication, durable undo or transaction across
controllers. `AgentSession` validates messages and binds them to one session.
A network adapter still needs host authorization and appropriate confirmation
for external effects. Snapshot labels are data. The lab makes no external changes.

## Costs, limitations and open decisions

Use `KataList(typeahead: true, ...)` or `KataList.lazy(typeahead: true, ...)`
for keyboard prefix navigation. Other hosts can import
`package:kata/typeahead.dart`, keep a `ListTypeahead` per list, pass printable
keys and monotonic timestamps to `handle`, and call `reset` on blur. Exclude
shortcuts and composition events. Matching scans labels linearly and defaults
to Dart lowercase comparison. Repeating an initial
cycles matches. A 700 ms pause starts a new prefix. Space still toggles selection.

For locale-specific comparisons, pass the same pure function to
`ListTypeahead(normalize: ...)` in Dart or `typeaheadNormalizer` on either
Flutter list constructor with `typeahead: true`. For example, a Turkish
host can distinguish dotted and dotless initials with this mapping.

```dart
String foldTurkish(String text) =>
    text.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
```

Kata compares the normalized prefix with normalized, left-trimmed labels.
A key mapped to an empty string is ignored. Keep the callback stable across
builds. Changing it starts a fresh prefix without moving the cursor.

For a page of fixed-height rows, apply `MoveActive(by: rows,
countDisabled: true)`. In a list with A, disabled B, C and D, that lands on
C from A with `by: 2`. The arrow-style `MoveActive(by: 2)` lands on D.
A disabled destination advances to the next enabled row in the direction
of travel. Both operations stop at the edges and support `extend: true`.

In Flutter, `KataList.lazy` measures its viewport when Page Up or Page Down
is pressed. A 350-pixel rail with 100-pixel tiles moves three slots per page.
A tile larger than the viewport still advances one slot. Page Down always
moves forward in reading order, including on right-to-left rails.
Shift extends a selection. Action-only lists leave Shift paging to the host.
The eager constructor leaves paging to its scroll owner.

The lazy binding builds a bounded viewport and reveals the active row.
Flutter tests exercise semantic activation. Manual platform screen reader
testing remains open. No accessibility certification is implied.

Two alternatives are still plausible. Separate controllers for navigation
and selection improve reuse but can expose half-applied gestures. An immutable
reducer with caller-owned state simplifies replay but puts ordering and
lifetime management in every app. Try both against a combobox before freezing
the API. Do not invent a plugin system to settle a question one example
cannot answer.

## Next experiments

1. **Composition.** Build a searchable picker using a separate query model.
   Filter out the current cursor, dismiss with Escape and reopen. Check
   focus restoration, retained selection, disabled items and text composition.
   Render two different designs against the same conformance tests.
2. **Inspection.** Prototype a debug-only DevTools extension. Start with a
   read-only projected snapshot and bounded events. Verify that disposal
   removes the target and release builds contain no service registration.
3. **Agent integration.** Describe the exposed actions with a versioned schema.
   Replay human and simulated agent choices against the same fixtures.
   Reject expired session references even if a new controller has revision 0.
4. **Coding agents.** Give a coding agent the public API and a component brief.
   Measure whether its result passes keyboard, semantics and lifecycle tests
   without private imports or reimplementing selection in a widget.

Publish only after the second component demonstrates reusable contracts and
the supported SDK range, accessibility checks and migration story are explicit.

## Restoring list values

Load a saved set when the controller is created. Use one write when a form
resets or an external store supplies a new value.

```dart
final projects = SelectionController(
  const [Choice('atlas', 'Atlas'), Choice('orbit', 'Orbit')],
  initialSelection: ['orbit'],
);
projects.apply(SetSelection(['orbit', 'atlas']));
final saved = projects.state;
print(saved.selected.toList()); // [atlas, orbit]

projects.replaceItems(saved.items.reversed);
print(projects.state.selected.toList()); // [orbit, atlas]
print(saved.selected.toList()); // [atlas, orbit]
projects.dispose();
```

`SelectionState.selected` iterates in the display order of that snapshot.
This also applies when the user selects rows from bottom to top. A
multi-select picker keeps its tags in commit order.

The active row stays where the user left it. A changed set clears the old
range anchor, so the next Shift+Arrow starts from the current row. Replaying
the same IDs in any order preserves the range and revision.

The constructor rejects invalid defaults with an ArgumentError. Later writes
return ResultCode.unknown or ResultCode.disabled for the first invalid ID and leave
the entire value intact. A successful change advances the revision once.
Grants remain open, and an agent must read again before writing.

## Selecting a finite collection

Apply `SelectAll()` to select every
enabled choice in the current collection. The active row stays put, and
the next Shift gesture starts a new range there. Later additions remain
unselected. The action has no effect on rows that the controller has never
loaded. Scoped agents still receive only their permitted row actions.

In the Flutter list and native browser lab, focus the multi-select list and
press Control+A or Command+A. This includes unmounted lazy rows. Flutter
lists with an `onActivate` callback leave the shortcut to their parent.
