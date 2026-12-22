## 0.0.1-dev.0

Unreleased development snapshot.

- Add selection, range extension and item replacement by stable ID.
- Support single, multiple and command pickers with shared filtering.
- Add ordered and spatial focus, scoped selection sessions and opt-in inspection.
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
  and `kata.agent` envelopes. `apply` with `Origin.agent` now throws unless
  it comes through a grant.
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
- Deprecate `SelectionSession`, `SelectionPort`, `SelectionSnapshot`,
  `SelectionOffer`, `SelectionRequest`, `SelectionPage` and `PortItem`.
  Use `AgentSession` with `SelectionController.grant`.
- Add `InteractionInspector.watch`, which inspects any `Interaction` by
  intent wire type, origin, result and revision.

Earlier checkouts with exhaustive switches on `SelectionAction` need a
`replace` case. Use `replaceItems` for collection updates and review scope
before issuing fresh ports after a change.
