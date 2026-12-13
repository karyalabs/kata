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
  final id = inspector.watchPicker(picker);
  picker.open();
  picker.search('orb');

  final frame = inspector.read(id)!;
  assert(frame.active == 2 && frame.selected.isEmpty);
  assert(frame.history.last.action == 'search');
  print(jsonEncode(frame));

  inspector.detach(id);
  inspector.dispose();
  picker.dispose();
}
```

## Reading a snapshot

- Use `watchSelection` for a list and `watchPicker` for a dropdown, palette or
  tags. A registration has its own ID and history. Replacing a controller
  requires a fresh registration even when the revision starts at zero.
- A choice number is its one-based position in the original collection.
  Filtering and reordering preserve those numbers. New or reintroduced IDs
  receive fresh numbers after `replaceItems`. A target outside the collection maps
  to null. Choice numbers have meaning only within the same registration.
- `active` reports the logical cursor. Keyboard focus belongs to the host.
  A host should display both separately. An anchor applies only to lists.
- Actions describe supported operations. An empty target list means a
  component-level operation such as search. A permitted operation can
  still be a no-op. The inspector has no action dispatch API.
- Events run oldest first. Read the outcome alongside the before and after
  revisions. A rejected attempt can leave both revisions equal. A revoked
  port stops a request before it reaches a controller, so it emits no event.

## Lifetime and privacy

The registry holds each watched controller until detach, stream completion
or registry disposal. Detach immediately when replacing an owner. Set
`historyLimit` to zero for current state only. Snapshots already returned to
the caller remain readable. Dispose the controller separately.

Snapshots omit application IDs, labels, search strings and command payloads.
Their structure still reveals counts, relative positions and activity,
including attempts on choices a scoped port cannot see. Keep them local.
An agent receives only its own authorized port projection.

This library registers no VM service and collects nothing until a host creates
a registry and watches a controller. A debug-only DevTools adapter is tracked
in [#9](https://github.com/karyalabs/kata/issues/9).
