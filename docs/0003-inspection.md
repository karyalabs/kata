# RFC 0003 · Inspecting interactions locally

**Experimental** · [Inspector milestone](https://github.com/karyalabs/kata/milestone/2)

A developer needs to distinguish an active row from a committed selection,
see what an interaction can do and explain why a request failed. A host can
observe a controller without attaching a widget or registering a service.

```dart
import 'dart:convert';

import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';

void main() {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ]);
  final inspector = InteractionInspector(historyLimit: 8);
  var hasFocus = true;
  final id = inspector.watchPicker(picker, readFocus: () => hasFocus);
  picker.open();
  picker.search('orb');

  final frame = inspector.read(id)!;
  assert(frame.hasFocus == true);
  assert(frame.active == 2 && frame.selected.isEmpty);
  assert(frame.history.last.action == 'search');
  print(jsonEncode(frame));

  hasFocus = false;
  final next = inspector.read(id)!;
  assert(next.hasFocus == false && next.revision == frame.revision);

  inspector.detach(id);
  inspector.dispose();
  picker.dispose();
}
```

## Reading a snapshot

- Use `watchSelection` for a list and `watchPicker` for a dropdown, palette or
  tags. A registration has its own ID and history. Replacing a controller
  requires a fresh registration even when the revision starts at zero.
- Use `watchGrouped` for a grouped cursor. Read `grouped.groupCount` and
  `grouped.active` for the current one-based group and item positions and
  the active group's item count. Positions include empty groups and disabled
  choices and follow reordering. No eligible choice means no active position.
  Each move or replacement advances the revision. Grouped cursors expose
  change notifications without attempt history or input origin.
- A choice number is its one-based position in the original collection.
  Filtering and reordering preserve those numbers. New or reintroduced IDs
  receive fresh numbers after `replaceItems`. A target outside the collection maps
  to null. Choice numbers have meaning only within the same registration.
- `active` reports the logical cursor. A list can retain that cursor after
  focus leaves. A focused search field can have zero active results.
  A list also reports its range anchor. Toggling a row off can leave it
  as the anchor, and moving the cursor alone preserves that anchor.
- `activePosition` and `anchorPosition` give the current one-based rows in
  `visible`, counting disabled rows. For example, filtering a picker down to
  its third choice keeps `active` at 3 and changes `activePosition` to 1.
  Both full and summary responses omit positions that do not apply. Older
  services omit both fields. Grouped cursors use `grouped` instead.
- Actions describe supported operations. An empty target list means a
  component-level operation such as search. A permitted operation can
  still be a no-op. The inspector has no action dispatch API.
- Events run oldest first. Read the outcome alongside the before and after
  revisions. A rejected attempt leaves both revisions equal, including one an
  agent's grant refused. A closed grant stops a request before it reaches a
  controller, so it emits no event.

## Keyboard focus

Pass an optional `readFocus` callback to either watch method. In Flutter,
`readFocus: () => listFocusNode.hasFocus` reads the list's keyboard focus.
For a picker, include its trigger, editor and any detached popup. A host
with two views of one controller can give each registration its own reader.

Each `read` samples the callback once. `hasFocus` is true for focus inside the
component, false for focus elsewhere and null when unknown. The JSON key
is omitted when unknown, including when no reader is registered. The value
describes keyboard focus only. Screen reader focus may be elsewhere.

Keep the reader synchronous and free of side effects. Focus changes do
not advance the controller revision or append events. Refresh the snapshot
when the host reports a focus change, even if the revision stayed the same.

## Flutter registration

Wrap the subtree you want to inspect in `KataInspectionScope` from
`package:kata_flutter/kata_flutter.dart`. Pass the caller-owned
`InteractionInspector` as `inspector` and the subtree as `child`. Only
debug builds register views. The nearest scope wins. Each mounted
`KataList`, `KataGroupedList` and `KataPicker` gets a distinct target, even
for a shared controller. Rebuilding keeps history. Replacing the controller or registry
starts a new target. Unmounting detaches it without disposing the controller.

A list reads its existing focus node. A picker reads its traversal group,
including tag buttons and the command palette's overlay. Registration adds
no focus stops. Scope registration alone stays local. See the
[lab wrapper](../example/lib/lab_inspection.dart) for the optional VM
connection and the [panel guide](../tool/devtools_panel/README.md) for
the native debug launch command.

## Lifetime and privacy

The registry holds the controller and optional reader until detach, stream
completion or registry disposal. Detach before disposing a focus node
captured by the reader. Set `historyLimit` to zero for current state only.
Snapshots already returned to the caller remain readable. Dispose the
controller separately.

Snapshots omit application IDs, labels, search strings and command payloads.
Their structure still reveals counts, relative positions and activity,
including attempts on choices an agent's grant cannot see. Keep them local.
An agent receives only the view of its own grants.

## Debug VM service

The core inspection library never registers a service. To let a local
DevTools client inspect this isolate, import the optional adapter and
connect an existing registry once during debug startup.

```dart
import 'package:kata/inspection.dart';
import 'package:kata/inspection_service.dart';

void main() {
  final inspector = InteractionInspector();
  final disconnect = exposeInspection(inspector);

  // Register controllers as they mount and detach them as they leave.
  // During host shutdown, disconnect before releasing the registry.
  disconnect?.call();
  inspector.dispose();
}
```

Only one registry can be attached per isolate. Importing the adapter has
no effect. Web, profile and release builds return null without registering
an RPC. Gate creation of the inspector and watches separately if the app
should collect no local diagnostics in those builds.

### Reading the protocol

Call `ext.kata.inspect` with the VM service's `isolateId`. Each result
includes `type: KataInspection` and `version: 1`.

- Send no additional parameters to get `session` and a list of numeric
  `targets`. The list is live. A closed controller disappears when the
  inspector receives the stream's completion.
- Discovery also returns `focusedTarget`, the numeric ID of the only view
  reporting keyboard focus. This field is null when no view or several
  views report focus. Missing or throwing readers are skipped. Older
  services omit the field, so clients must still support manual selection.
  The inspector samples readers directly without constructing snapshots
  for other targets. A later snapshot can reflect a newer focus state.
- Send `session` and `target` as positive decimal strings to read a
  `snapshot` with the same JSON as `InteractionInspector.read`. A missing
  target or an expired session yields a null snapshot. Refresh the list
  on reconnection, even if the new target numbers look familiar.
- When discovery reports `supportsSummary: true`, add `summary=true` to
  the target request for the DevTools panel. The response replaces
  `visible` with `visibleCount`. It includes the first five ordinals in
  `selected` and each action's `targets`, with exact totals in
  `selectedCount` and `targetCount`. Focus, cursor and history are unchanged.
  The summary also reports `activeSelected` directly from the controller
  so a choice beyond the preview can still be identified as selected.
  For older summaries the panel leaves membership unspecified when the
  cursor is missing from a truncated preview. A complete snapshot lets
  clients check membership in `selected` directly.
  Omit the parameter to retrieve complete lists or talk to older services.
  The debug isolate uses `readSummary` for these requests. Each target
  reuses immutable position lists while the visible rows and selection
  stay the same. Moving the cursor alone does not rescan the collection.
  The first read and reads after filtering or replacement can still visit
  every visible row. A selection change
  projects at most five selected positions for the panel.
  Focus and recent events are sampled on every read.
- Disconnecting clears the registry reference. The RPC stays registered
  until isolate shutdown and returns a null session and no targets while
  disconnected. Calling a previous disconnect callback again is harmless.

Keep the VM service private. Any connected client can read all watched
targets. The adapter accepts no writes and omits host exceptions from
error details. A session identifies a registration and grants no authority.

Run `dart test test/inspection_service_test.dart` from `packages/kata` to
exercise the real service on loopback. To browse targets and history, build the
[local DevTools extension](../tool/devtools_panel/README.md).

## Local previews

For a compact view use `inspector.readSummary(id)`. Like `read`, it returns
null after detach. The snapshot has `isSummary` set, an empty `visible` list,
and at most five entries each in `selected` and every action's `targets`.
Use `visibleCount`, `selectedCount` and `targetCount` for exact totals in
either mode. Check `activeSelected` directly when the cursor is beyond the
preview. Summary JSON omits `visible` and includes the totals. Full JSON
keeps its existing shape.

A new result list requires a pass to count enabled rows. The inspector
caches one projection per target, so switching between full and summary
reads also rebuilds it. Repeated summary reads across range edits reuse the
row counts and project only the first five selected IDs. Both modes sample
focus and retain the configured number of recent events.
