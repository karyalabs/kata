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

## Flutter binding

The [searchable project picker](../example/lib/project_picker.dart) is the
first working host. The app owns the controller, trigger visuals, row visuals
and layout. The binding supplies a trigger, editor and scrollable list.

```dart
KataPicker(
  controller: picker,
  label: 'Project picker, $selection',
  triggerBuilder: _trigger,
  inputBuilder: _input,
  itemBuilder: _row,
  builder: (context, parts) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      parts.trigger,
      if (parts.isOpen) ...[
        parts.input!,
        SizedBox(height: 200, child: parts.options),
      ],
    ],
  ),
)
```

Keep the trigger mounted. Use its focus flag to draw a visible outline.
Connect the supplied editing controller, focus node and completion callback
to one single-line `EditableText`. The cursor stays in that field while the
active row changes. Give options a height limit and render an empty state
when no choices match. Row builders get the choice, active and selected flags.

The [command palette](../example/lib/command_palette.dart) keeps the
trigger in place and puts the editor and results in an `OverlayPortal`.
Set `dismissOnExit: false` only when a host supplies its own dismissal and
focus policy. The dialog owns a closed focus scope, a close button and a
modal barrier. It dispatches local actions from `event.command` alone.
An unavailable command never emits an invocation.

The [tag picker](../example/lib/tag_picker.dart) supplies a `PickerTags`
builder and a localized removal label. Place `parts.tags` outside the popup
so that they survive filtering and dismissal. Each tag is a separate action.
Shift+Tab from the field reaches the preceding tag. Delete, Backspace, Enter
and Space remove it and return focus to the field, or to the trigger when
closed. Leaving the group dismisses the popup without reclaiming focus.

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
- Escape dismisses and returns focus to the opener. The single-select picker occupies one
  Tab stop. The editor replaces the trigger while open. Tab and Shift+Tab
  dismiss and continue to the next or previous control in host order.
  Outside taps preserve the tapped destination. Closing clears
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

## Results from three Flutter hosts

[The shared suite](../example/test/picker_contract_test.dart) mounts the
dropdown, modal palette and tag picker. Each runs the same disabled-only
filter, navigation, empty result, Escape, semantic activation and disposal
checks. The suite reads a real controller and invokes the rendered controls.

| Decision | Evidence |
| --- | --- |
| Keep the controller atomic | All three use the same cursor and filtering. Only commitment differs. |
| Expose `hasResults` on the parts | Each layout repeated the same empty check. Disabled matches must remain visible even when there is no cursor. |
| Keep layout in the host | The dialog uses a portal and a closed focus scope. Inline controls yield to surrounding fields. |
| Keep the filter on a tag toggle | A second choice and removal of a filtered-out tag both work without retyping. |
| Keep the API experimental | The examples use small, fixed collections. Ranking, async loading, virtualization and platform screen-reader checks remain open. |

The same [presentation helpers](../example/lib/picker_view.dart) draw text
fields, options and empty states in all three examples. No shared helper
executes commands, decides traversal outside the component or stores a
second copy of the selection.

## Keyboard parity across bindings

The [keyboard fixture](../example/test/fixtures/picker_traversal.json) starts
each scenario on a closed trigger. After each key the host checks where
keyboard focus landed and whether the editor is open. The roles `before`
and `after` identify the adjacent controls in the host's own tab order.
A tag can receive focus with the editor open or closed.

The Flutter widget tests surround each real example with two focusable
controls. The [browser runner](../tool/browser/picker-traversal.test.js)
loads the packaged native lab and uses its heading link and source disclosure
as neighbors. It sends browser keyboard input so the browser can perform its
default traversal. Neither suite verifies screen reader speech.

CI runs Flutter and Chrome. To reproduce locally, install Flutter 3.50 or newer,
Python 3, Node 24 and Google Chrome. From the repository root, run

```sh
bash tool/check.sh
npm ci --ignore-scripts --prefix tool/browser
npm test --prefix tool/browser
```

The first command runs the Flutter scenarios and builds the lab. The last
two commands install the test-only driver and replay the same scenarios
against the built HTML. Run the first command again after changing Dart
or HTML so the browsers see the current build.

To replay the keyboard tests in Firefox and WebKit, use the matching
Playwright engines. The accessibility tree checks use Chrome-specific APIs
and stay in the default suite.

```sh
cd tool/browser
node node_modules/playwright-core/cli.js install firefox webkit
KATA_BROWSER=firefox node --test picker-traversal.test.js
KATA_BROWSER=webkit node --test picker-traversal.test.js
```

WebKit can skip links during keyboard traversal. The runner checks this on
an isolated page before opening the lab. When links are skipped, Shift+Tab
must land on the preceding example’s source disclosure in one step. Otherwise
it must reach the heading link. Both paths use the same keys and fixtures.

## Focus from the surrounding app

Pass a long-lived Flutter `FocusNode` to `KataList.focusNode` or
`KataPicker.triggerFocusNode` to enter a control from a shortcut or a form.
The host owns and disposes that node. When the picker opens, its editor
replaces the trigger in the tab order. Escape returns to the same trigger.

Removing a focused tag through the controller returns focus to the editor
while open and to the trigger while closed. If the host removes the entire
control, it should request focus on the next logical field before unmounting.

When reusing a trigger node after unmounting an open picker, attach it with
`Focus.withExternalFocusNode`. A plain `Focus` can copy the previous
ancestor's traversal exclusion into the node during attachment.
