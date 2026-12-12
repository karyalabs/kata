# RFC 0002 · One picker, three interfaces

**Proposed** · [Composition milestone](https://github.com/karyalabs/kata/milestone/1)

Can we change the presentation and commitment policy without rewriting
filtering, navigation or input handling? Start with three callers.

## Dart contract

Create one controller per interaction and dispose it with its owner.
These calls use the experimental API in this branch.

```dart
import 'package:kata/kata.dart';

void main() {
  const choices = [Choice('a', 'Atlas'), Choice('o', 'Orbit')];

  final dropdown = PickerController(choices);
  dropdown.open();
  dropdown.search('orb');
  dropdown.commit();
  assert(dropdown.state.selected.single == 'o' && !dropdown.state.isOpen);

  final palette = PickerController(choices, mode: PickerMode.command);
  final invoked = <String>[];
  palette.events.listen((event) {
    if (event.command case final id?) invoked.add(id);
  });
  palette.open();
  palette.commit();
  assert(invoked.single == 'a' && palette.state.selected.isEmpty);

  final tags = PickerController(choices, mode: PickerMode.multiple);
  tags.open();
  tags.commit();
  tags.search('orb');
  tags.commit();
  assert(tags.state.selected.length == 2 && tags.state.isOpen);
  tags.remove('a'); // A chip can outlive its filtered row.
  for (final picker in [dropdown, palette, tags]) {
    picker.dispose();
  }
}
```

## Flutter call sites under consideration

These sketches describe the proposed binding in [#3](https://github.com/karyalabs/kata/issues/3).
The host supplies the named builders and chooses where to mount the popup.

```dart
KataPicker(controller: dropdown, builder: (context, parts) =>
  anchored(trigger: parts.trigger(projectButton),
           popup: column(parts.input(searchField), parts.options(projectRow))));

KataPicker(controller: palette, builder: (context, parts) =>
  dialog(parts.input(commandField), parts.options(commandRow)));

KataPicker(controller: tags, builder: (context, parts) =>
  wrap(parts.selected(tagChip), parts.input(inlineField), parts.options(tagRow)));
```

The binding owns one editing controller and field focus node. The input
builder gets those objects and a label. Rows receive active, selected and
disabled flags. The binding supplies semantic actions and keyboard handling.
The host owns geometry and rendering. No Material or Cupertino dependency.

## What one gesture means

- Opening starts an empty query on the first enabled selected row in display
  order, falling back to the first enabled row. Repeated opens preserve edits.
- Search uses case-insensitive label containment. The visible set includes
  disabled matches. Keep the cursor by ID if possible, otherwise use the
  first enabled match or null. Filtering never clears committed choices.
- Arrow keys clamp at the ends and skip disabled rows. The field keeps focus.
  During IME composition leave Enter, Escape and arrows to the editor.
- Enter commits the cursor. Pointer and semantic activation name a visible ID.
  Single selection replaces and closes. Multiple selection toggles and stays
  open. Command activation emits one ID and closes. The host runs the command.
- Escape dismisses and returns focus to the opener. Outside taps and Tab
  dismiss without taking focus away from the destination. Closing clears
  query and cursor. Reopening derives a new cursor from the retained choices.

## Why one controller?

Independent query, disclosure and selection controllers can briefly expose a
cursor outside the filtered list. A caller-owned reducer makes replay simple
but every host must coordinate notifications and lifecycle. Try one atomic
snapshot with a separate immutable query value and one transition per intent.
Observers can read before, after, origin, target and outcome, including no-ops.
They cannot dispatch synchronously. Schedule follow-up actions after delivery.

Reuse the list's choice validation, identity, origin and outcome vocabulary.
The existing list has an anchor and range selection over a fixed collection.
A popup cursor is temporary. Sharing that anchor would change list semantics.
Keep the list API intact and compare both implementations after the Flutter trials.

## Boundaries and open questions

Events are trusted, local diagnostics. Query text can be private. Never expose
the raw stream as an agent tool or persist it by default. A command ID carries
no authority. Agent requests need their own scoped capability in milestone 03.

This experiment scans small, fixed collections. Should a host provide ranking
or async results? Should multiple selection clear the query on commit? Can a
builder move a popup into an overlay without losing focus or semantics?
Use the same behavioral fixtures across all three designs before deciding.
