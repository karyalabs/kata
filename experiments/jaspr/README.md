# Jaspr project picker trial

[Issue #18](https://github.com/karyalabs/kata/issues/18) asks whether a
server-rendered Dart host can use Kata without a Flutter dependency. This
experiment mounts two project pickers. It is outside the Flutter workspace,
owns its lockfile, and never ships in the browser lab.

## Run it

Use Dart 3.14.3 (included with Flutter 3.50.3), Node 24 and Google Chrome.
From the repository root, run the following commands.

```sh
npm ci --ignore-scripts --prefix tool/browser
bash experiments/jaspr/check.sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory experiments/jaspr/build
```

Open <http://127.0.0.1:8080/>. Tab to the **Source** picker and press Enter.
Filter to **Lumen**. Enter leaves the picker open because that project is
archived. Clear the filter and press Down to skip to **Orbit**. Enter commits
it and returns focus to the trigger. Tab to **Destination** and select Atlas.
Unmount and remount the source. Its selection resets while the destination
still shows Atlas.

## What belongs to each layer

- [The parent](lib/trial.dart) supplies one single-choice `PickerController`
  per field to [SinglePicker](lib/single_picker.dart).
  Kata owns filtering, eligibility, movement, selection and dismissal.
  The component maps DOM events, listbox semantics and post-render focus.
  Each field has a stable key and prefixes its own DOM IDs. This keeps
  the editor, listbox and active option linked across server rendering and
  hydration, even though both controllers use the same project IDs.
  The view assigns each choice a numeric suffix that survives filtering
  and reordering. Removing a choice retires its reference, even if that ID
  returns before the next render. Switching controllers retires all existing
  references. Choice IDs can contain whitespace and labels can repeat.
  Clicks on detached rows or rows from a previous collection are ignored.
  Only the browser subscribes to events. The view cancels its subscription
  on replacement or unmount. The parent disposes controllers it retires.
- [The server entry point](bin/render.dart) uses Jaspr's `renderComponent`
  to produce the initial document at build time. The closed trigger exists
  before the deferred client loads. Interaction requires JavaScript.
- [The client](web/main.client.dart) hydrates the same tree. In Chrome the
  original server button survived, but moving its ancestors past whitespace
  during hydration dropped focus to the body. The client restores the exact
  connected element only if focus fell back to the body.
- Native Tab and Shift+Tab choose the next destination. The options have
  reserved space so closing on blur does not move the unmount button between
  mouse-down and click. Neither the Flutter adapter nor the browser lab is
  imported by the component.

## Controlling a field

Give each picker a unique DOM-safe prefix and stable controller. The view
expects single-choice mode. Keep the same initial choices and selection on
server and client. The parent owns every visible and accessible phrase through a
`PickerLabels` record. See the [project labels](lib/project_labels.dart)
and the [French and English city labels](lib/controlled.dart).

Each field renders a blank `role="status"` region on the server. While the
picker is open, filtering and async collection refreshes update that region.
The host supplies `available(count)` for the number of enabled matches,
`unavailable` when all matches are disabled and `empty` when no rows match.
Only the empty message is visible. Moving the cursor leaves the announcement
unchanged, and closing the picker clears it.

```dart
final source = PickerController(const [
  Choice('atlas', 'Atlas'),
  Choice('orbit', 'Orbit'),
]);

// In the parent build method
SinglePicker(id: 'source', labels: projectLabels('Source'), controller: source);

// In a parent action
source.open();
source.search('or');
```

The trigger renders with `type="button"` so it can open inside a form without
submitting it. Enter commits an enabled result and restores trigger focus.
Holding Enter leaves the picker closed until the next press. The host can
read the selected ID from the controller when its own form submits.

The editor receives focus after the open renders, even when the search
runs in the same turn. A later close or controller swap cancels that focus
request. If the parent moves focus to another control before the render
finishes, the picker respects that destination on both open and commit.
For example, a form can focus the next field immediately after a choice.
Mounting an already open controller displays its query without
taking focus from another control. Once the editor gains focus, the view
scrolls the active option into view. Filtering, refreshing and switching
controllers can change the option's position, so the view checks visibility
after rendering while the editor still owns focus. A caller can keep the
controller while the view is absent and dispose it when finished.

The check script also builds a [second host](lib/controlled.dart) under
`build/controlled`. Serve that directory as its own web root. It exercises
preselected server markup, same-turn search, switching controllers and
reattaching a view. Refresh projects moves Orbit to the start of the list
and updates its label. Replace Orbit removes it and reuses its ID in the
same turn. The city picker starts in French. Choose Lille, then
switch languages. The host supplies complete phrases for the trigger and
disabled choices. The selected ID, controller and DOM prefix stay the same.
The language button takes focus on activation where the browser normally
focuses buttons. The browser test also changes the language programmatically
while typing to verify that a parent rebuild preserves the query and focus.
This fixture is compiled separately from the comparison
screen.

## Evidence and limits

The [dropdown scripts](../../example/test/fixtures/picker_traversal.json) run
in Flutter, the native browser lab and each field in this trial. [Browser checks](../../tool/browser/jaspr-trial.test.js)
also hold back JavaScript to check focus on each original server button,
verify independent selections, and switch editors at a narrow viewport.
Chrome's input protocol exercises composition. Platform IMEs, screen reader
speech and server-side persistence remain untested here.

CI runs the keyboard checks in Chrome, Firefox and WebKit. To rerun just
the Jaspr cases after the initial build, use the Playwright engines
installed for the [browser lab](../../docs/0002-picker-composition.md).

```sh
KATA_BROWSER=firefox node --test tool/browser/jaspr-trial.test.js
KATA_BROWSER=webkit node --test tool/browser/jaspr-trial.test.js
```

These runs skip the Chromium-only composition case. When WebKit skips links,
Shift+Tab from Source must leave the document. From Destination it must land
on Source. The runner probes link behavior on an unrelated page.

On Dart 3.14.3 with Jaspr 0.23.5, the initial HTML took 1,488 bytes and the
standalone optimized JavaScript took 153,097 bytes (48,536 bytes gzip).
The script includes the framework, host and controller. The stylesheet is
separate. The command prints fresh sizes for each build.

Keep this as a trial until a second composition can establish which pieces
of DOM focus and event handling are genuinely reusable.
