## 0.0.1-dev.0

Unreleased development snapshot.

- Add selection, range extension and item replacement by stable ID.
- Support single, multiple and command pickers with shared filtering.
- Add ordered and spatial focus and opt-in inspection.
- Add `FocusGraph`, a pure Dart tree of linear and spatial focus regions with
  per-region memory, bubbling and recovery. `SpatialDirection` is now
  `FocusDirection`, and focus group IDs are strings.
- Add the `Interaction<S, I>` contract with typed, JSON-codable intents
  (`kata.intent`). `SelectionController`, `FocusGraph` and the new grid
  `Arrangement` implement it. `SelectionController.dispatch`, `move`,
  `moveByRows` and `setSelection` become `apply` with `Highlight`,
  `MoveActive`, `SetSelection` and friends. `events` becomes `transitions`,
  and `Transition.outcome` becomes `result`.
- Put `PickerController` and `GroupedCursor` on the same contract. Picker
  methods become `OpenPicker`, `DismissPicker`, `Search`, `Commit` and
  `RemoveTag`; `PickerAction` is gone and `event.command` is
  `event.committed`. The cursor takes `MoveGroup`, `MoveActive` and
  `HighlightChoice`, and `changes` becomes `transitions`.
- Depend on kiso's `main` branch through git during development.
- Add `Grant`s for selection, picker and arrangement, and `AgentSession`,
  which combines named grants behind one session and speaks `kata.session`
  and `kata.agent` envelopes. `applyIntent` takes a typed intent instead of
  JSON. `apply` with `Origin.agent` throws unless it comes through a grant.
- Add `Commands`: named actions with availability, a palette built on
  the picker, and an agent grant.
- Add the `Item` contract (id, label, enabled, description), implemented
  by `Choice`, `Command` and `ArrangementTile`. `Choice` gains an optional
  `description`.
- Add `KataIntent.schemas`: a named kiso `ObjectSchema` for each intent
  wire type, for models with guided generation.
- Add `Arrangement.list(items)` for reordering a vertical list with the same
  `Grab`, `Nudge(dy:)`, `Drop` and `Cancel` intents ("Weather moved to
  position 4 of 5."), and `ArrangementState.mode`. A list grant counts every
  item whose position a drop would change.
- Save and restore arrangements: `GridPlacement`, `ArrangementTile` and the
  new `ArrangementLayout` gain `toJson` and strict `fromJson`,
  `ArrangementState.layout` reads the committed layout, `kataArrangementFormat`
  (`kata.arrangement` version 1) saves it, and `Arrangement.restore(layout)`
  starts from it.
- `AgentSession` now pages large grants (`page(grant, limit:, after:)`
  and `describe(limit:)`, with stale cursors rejected) and applies batches
  (`intents` in a `kata.agent` body: checked up front, then applied in
  order until the first rejection, with per-intent `results`). `Grant`
  gains `itemsKey`. A selection grant can allow `UpdateMembership` for
  atomic membership edits.
- Remove the selection-only agent types (sessions, ports, offers, requests,
  snapshots and pages). `AgentSession` with `SelectionController.grant`
  replaces them.
- Tighten grants. They close before observers see replaced data, cannot be
  read once closed, reject unknown visible IDs, list only enabled items as
  `writable` and in display order, and hide an arrangement announcement that
  names a hidden tile. A stale or denied agent request now emits a
  transition, like any other attempt. A page cursor is bound to its grant.
- Add `InteractionInspector.watch`, which inspects any `Interaction` by
  intent wire type, origin, result and revision.
- Add `package:kata/recording.dart`: `KataRecorder` records every attempt
  on several named controllers, `kataRecordingFormat` (`kata.recording`
  version 1) saves the `KataRecording`, and `replay` or a step-by-step
  `KataReplayer` applies it to fresh controllers and reports divergences.
  A recording holds IDs and search text.
- Add `Transition.cause`: the transition whose observers made this attempt,
  such as the palette commit behind a `RunCommand`. A palette updated by
  `Commands.replaceCommands` now names the registry's change as its cause,
  and its observers can no longer write to the registry during that change.
- Add `Level`: numeric values on a continuous or stepped range, set with
  `SetLevel` and `StepLevel`, or previewed between `Grab` and `Drop`.
  `describe` puts announcements in the host's words, such as "7.5 of 9
  hours", and `kataLevelFormat` (`kata.level` version 1) saves the items.
  `LevelItem.stepped` says where a step would land, and
  `LevelItem.numberFor` writes a value without its unit.
- Add `FreeArrangement`: items placed anywhere on a canvas, moved with
  `MoveTo` or `MoveBy` and scaled with `ScaleBy` between `Grab` and `Drop`.
  Saved as `kata.free_arrangement` version 1 with `kataFreeArrangementFormat`.
- `Nudge`, `Resize`, `MoveBy`, `MoveTo` and `ScaleBy` take an optional `id`,
  which grabs, changes and drops that item in one transition.
- Add `ArrangementState.preview`: the tiles as a drop would leave them, to
  draw during a drag.
- A person's grab or change now takes over what an agent holds, and an
  agent can no longer move, drop or cancel what a person holds. An agent's
  grab ends with its grant or session. `ArrangementState` gains `grabbedBy`,
  `placementOf(id)` and `state[id]`.
- `ArrangementTile` gains `description`, and `Arrangement.list` keeps it.
- `Interaction` gains `isDisposed`, and `dispose` is safe to call again on
  every controller.
- Decoding accepts a whole number written as `1.0` for an integer field, and
  rejects a field that is present but null, as `KataIntent.schemas` does.
- An agent can no longer find a hidden choice by searching a picker, or a
  hidden item by dropping others on it: an agent's search puts the cursor on
  a match it can see. A picker grant that adds `MoveActive` can still count
  hidden matches.
- `Arrangement.replaceTiles` takes any `Item` for a list.

Earlier checkouts with exhaustive switches on `SelectionAction` need a
`replace` case. Use `replaceItems` for collection updates and review scope
before issuing a new grant after a change.
