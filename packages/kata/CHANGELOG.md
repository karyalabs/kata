## 0.0.1-dev.0

Unreleased development snapshot.

- Add selection, range extension and item replacement by stable ID.
- Support single, multiple and command pickers with shared filtering.
- Add ordered and spatial focus, scoped selection sessions and opt-in inspection.
- Add `FocusGraph`, a pure Dart tree of linear and spatial focus regions with
  per-region memory, bubbling and recovery. `SpatialDirection` is now
  `FocusDirection`, and focus group IDs are strings.

Earlier checkouts with exhaustive switches on `SelectionAction` need a
`replace` case. Use `replaceItems` for collection updates and review scope
before issuing fresh ports after a change.
