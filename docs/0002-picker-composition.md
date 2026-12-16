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
  dropdown.apply(const OpenPicker());
  dropdown.apply(const Search('orb'));
  dropdown.apply(const Commit());
  assert(dropdown.state.selected.single == 'o' && !dropdown.state.isOpen);

  final palette = PickerController(choices, mode: PickerMode.command);
  final invoked = <String>[];
  palette.transitions.listen((event) {
    if (event.committed case final id?) invoked.add(id);
  });
  palette.apply(const OpenPicker());
  palette.apply(const Commit());
  assert(invoked.single == 'a' && palette.state.selected.isEmpty);

  final tags = PickerController(choices, mode: PickerMode.multiple);
  tags.apply(const OpenPicker());
  tags.apply(const Commit());
  tags.apply(const Search('orb'));
  tags.apply(const Commit());
  assert(tags.state.selected.length == 2 && tags.state.isOpen);
  tags.apply(const RemoveTag('a')); // A chip can outlive its filtered row.
  for (final picker in [dropdown, palette, tags]) {
    picker.dispose();
  }
}
```

### Paging through results

Apply `MoveActive(by: delta, countDisabled: true)` to page by a signed
number of displayed results.
The distance includes disabled rows and excludes rows hidden by the query.
For example, with A, disabled B, C and D visible, moving two rows from A
lands on C. Plain `MoveActive(by: 2)` counts enabled results and lands on D.

If the requested row is disabled, the cursor continues in the direction of
travel, stopping at the outermost enabled match. A page publishes a single
`MoveActive` transition. Only a separate commit selects a result or runs a command.

## Flutter binding

Page Up and Page Down keep focus in the editor. A lazy picker uses the
number of whole rows that fit in the options viewport. A variable-height
picker estimates that number from the active option. Both advance at least
one row. Modified shortcuts and IME composition stay with the editor.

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
modal barrier. It dispatches local actions from `event.committed` alone.
An unavailable command never emits an invocation.

The [tag picker](../example/lib/tag_picker.dart) supplies a `PickerTags`
builder and a localized removal label. Place `parts.tags` outside the popup
so that they survive filtering and dismissal. Each tag is a separate action.
Shift+Tab from the field reaches the preceding tag. Delete, Backspace, Enter
and Space remove it and return focus to the field, or to the trigger when
closed. Leaving the group dismisses the popup without reclaiming focus.

## Large Flutter result lists

Set `KataPicker.itemExtent` to the full height of a result, including padding.
Give `parts.options` a bounded height, for example with
`SizedBox(height: 144, child: parts.options)` for three 48-pixel rows.
The viewport builds nearby rows and reveals the active ID even when its
widget has been evicted. Keyboard focus stays with the editor.

The binding indexes IDs when the visible collection changes. Filtering
still considers the whole collection. Choose an extent that accommodates
the user's text scale. Leave it unset when rows can wrap to different
heights or the popup should shrink to fit its contents.

## What one gesture means

- Opening starts an empty query on the first enabled selected row in display
  order, falling back to the first enabled row. Repeated opens preserve edits.
- Search uses case-insensitive label containment. The visible set includes
  disabled matches. Keep the cursor by ID if possible, otherwise use the
  first enabled match or null. Filtering never clears committed choices.
- Arrow keys clamp at the ends and skip disabled rows. The field keeps focus.
  During IME composition leave Enter, Select, Escape and arrows to the editor.
- Enter or Select commits the cursor. Holding Select across a focus change
  does not activate the new control. Space belongs to the editor.
  Pointer and semantic activation name a visible ID.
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

The native HTML and Jaspr editors use the listbox height and the active
option's rendered height to estimate the page size. Page Up and Page Down
update `aria-activedescendant` and reveal the result while the editor keeps
focus. The [shared paging test](../tool/browser/picker-paging.js) exercises
both hosts with a partially visible row, a resize and filtered results.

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

CI runs the keyboard scenarios in Flutter and Chrome. The browser fixture
dispatches synthetic Select events to the focused control because Playwright
has no desktop key for Select. Device mapping still needs a physical remote.

Install Flutter 3.50.3 or newer, Python 3, Node 24 and Google Chrome.
From the repository root, run

```sh
bash tool/check.sh
npm ci --ignore-scripts --prefix tool/browser
npm test --prefix tool/browser
```

The first command runs the Flutter scenarios and builds the lab. The last
two commands install the test-only driver and replay the same scenarios
against the built HTML. Run the first command again after changing Dart
or HTML so the browsers see the current build.

CI also checks tag focus and option references in Chrome and Firefox. To
run those checks locally with both browsers installed, use one suite at a
time so each test frame can take focus.

```sh
cd example
MOZ_HEADLESS=1 dart test -p chrome -p firefox -j 1 \
  browser/form_values_test.dart browser/option_ids_test.dart
```

CI reuses the native lab and both Jaspr builds to run the list, picker
and hydration tests in Firefox and WebKit. After building the lab and
installing the browser driver above, run these commands from the repository
root. Use the locked driver to install matching engines. On a fresh Linux
host, add `--with-deps` after `install` for the system libraries.

```sh
bash experiments/jaspr/check.sh
cd tool/browser
node node_modules/playwright-core/cli.js install firefox webkit
KATA_BROWSER=firefox npm run test:keyboard
KATA_BROWSER=webkit npm run test:keyboard
```

Chrome still runs the accessibility tree and input composition checks,
which require its DevTools Protocol.

WebKit can skip links during keyboard traversal. The runner checks this on
an isolated page before opening the lab. When links are skipped, Shift+Tab
must land on the preceding example’s source disclosure in one step. Otherwise
it must reach the heading link. Both paths use the same keys and fixtures.

## Focus from the surrounding app

Pass a long-lived Flutter `FocusNode` to `KataList.focusNode` or
`KataPicker.triggerFocusNode` to enter a control from a shortcut or a form.
The host owns and disposes that node. When the picker opens, its editor
replaces the trigger in the tab order. Escape returns to the same trigger.
If another control takes focus before the editor mounts, the pending editor
request yields to that control. The host can dismiss the picker explicitly
if it should also close before receiving focus.

Removing a focused tag through the controller returns focus to the editor
while open and to the trigger while closed. If the host removes the entire
control, it should request focus on the next logical field before unmounting.

When reusing a trigger node after unmounting an open picker, attach it with
`Focus.withExternalFocusNode`. A plain `Focus` can copy the previous
ancestor's traversal exclusion into the node during attachment.

## Updating choices while the picker is open

Call `picker.replaceItems(choices)` with the complete current collection.
The controller retains the query and eligible selected IDs, including tags
hidden by the filter. It keeps the active ID when possible. Otherwise it
tries the next surviving visible choice in the old order, then the previous
one, then the first enabled match. It never executes a command on refresh.

Each valid call emits one transition with a null intent. Identical rows
keep the previous revision. Invalid IDs throw before any change. Hosts can
compare `event.before.items` and `event.after.items` by identity to detect
stale actions. A custom binding should discard callbacks captured for an
older collection and avoid overwriting an in-progress IME composition.

The native HTML example keeps the editor mounted while rebuilding options.
Surviving choices keep their DOM IDs so the active descendant still resolves
after a reorder. A removed choice gets a fresh DOM ID if it returns.

## Overlapping requests

Use `refreshItems` when two complete snapshots might arrive out of order.
Pass the future as soon as the request starts. Awaiting the data before
calling the controller loses the order in which requests started.

```dart
Future<ResultCode> refreshProjects(
  PickerController picker,
  Future<List<Choice>> Function() loadProjects,
) {
  return picker.refreshItems(loadProjects());
}
```

Only the latest request may replace choices. A direct replacement, a changed
query or a new open or closed session also invalidates earlier work. A late
response returns `ResultCode.stale` without publishing an interaction, even
after disposal. Movement and tag edits remain live during loading. Eligible
selections and the current cursor are reconciled when the snapshot arrives.

The host owns fetching, cancellation, loading indicators and error handling.
Errors from the supplied future still reach the caller. An older response
cannot take over when a newer request fails. Supply the full collection,
including selected items outside the filter. A single page of search results
could remove tags that are absent from that page.

## Result feedback while typing

`PickerParts.state` is the immutable snapshot used to draw the current
Flutter picker. Use `state.activeChoice` for the highlighted row and
`state.activeIndex` for its zero-based position among all visible choices.
Both are null when there is no enabled match. `parts.hasResults` distinguishes
an empty list from a list containing only unavailable rows.

The [lab presentation](../example/lib/picker_view.dart) keeps a single
Flutter live region mounted around the results. It reports the active label,
position, count and selected state. Disabled choices count towards position
because they remain visible. The status changes to an unavailable or empty
message when appropriate. Option nodes retain their own semantic actions,
and keyboard focus stays on the editor.

The HTML lab leaves option announcements to the combobox's active descendant.
A single status inside each popup reports the match count, no matches or
no available matches. The count includes disabled rows. Moving the cursor
leaves the status text intact. Closing the popup clears it.

Localize this feedback in the host. Avoid repeating private query text in a
status or announcing the same empty message twice. The widget tests verify
the semantics tree. Actual speech and timing depend on the platform and
screen reader and need separate verification.

The Flutter binding sets the enabled semantics flag for the open editor.
Flutter web 3.50.3 otherwise maps a bare `EditableText` to a disabled browser
input when accessibility is active. Check typing with browser semantics
enabled as well as in widget tests.

## Saved form values

Use stable IDs to restore a saved selection and apply later resets. For
example, a project tag field can load and clear a value without opening.

```dart
final tags = PickerController(
  const [Choice('a', 'Atlas'), Choice('o', 'Orbit')],
  mode: PickerMode.multiple,
  initialSelection: const ['o'],
);
tags.apply(const SetSelection(['o', 'a']));
tags.apply(const SetSelection([]));
tags.dispose();
```

The constructor copies the IDs at revision zero. Invalid defaults throw
`ArgumentError`. If stored values may be stale, start empty and check the
result of `SetSelection` after loading the collection. Unknown or disabled
IDs reject the entire write. Single pickers accept at most one distinct ID.
Command pickers deny every write, including a reset.

Each write emits one `SetSelection` transition from `Origin.app`. A duplicate ID keeps its first
position. Reordering tags advances the revision, while replaying the same
order returns `ResultCode.unchanged`. The open editor retains its query and
cursor. A pending collection refresh reconciles the latest value when it
arrives. On the next open, the first selected row in display order is active.

## Search aliases and localized labels

A picker can accept a transliteration while keeping the original label
on screen and in the accessibility tree. Key aliases by stable ID so that
choices with identical labels can have different search terms.

```dart
const aliases = {'jp': 'Tokyo', 'de': 'Munich'};
final cities = PickerController(
  const [Choice('jp', '東京'), Choice('de', 'München')],
  matcher: (query, city) {
    final alias = aliases[city.id];
    return query.matches(city) ||
        (alias != null && query.matchesText(alias));
  },
);
```

Both helpers use the default trimmed, case-insensitive substring rule.
Use `query.text` for a different policy. Empty and whitespace-only queries
show every row without calling the matcher. Flutter waits for IME composition
to finish before sending a query.

Keep matching synchronous, deterministic and free of side effects. A search
or changed collection evaluates the policy in source order, including
disabled choices. Matching affects visibility only. If the matcher throws,
the error reaches the caller and the previous snapshot stays intact.
