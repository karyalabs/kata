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

- [The component](lib/trial.dart) creates a Kata `PickerController` per mount.
  Kata owns filtering, eligibility, movement, selection and dismissal.
  The component maps DOM events, listbox semantics and post-render focus.
  Each field has a stable key and prefixes its own DOM IDs. This keeps
  the editor, listbox and active option linked across server rendering and
  hydration, even though both controllers use the same project IDs.
  Only the browser subscribes to events. Unmount cancels the subscription
  and disposes the controller.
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

## Evidence and limits

Five [dropdown scripts](../../example/test/fixtures/picker_traversal.json) run
in Flutter, the native browser lab and each field in this trial. [Chrome checks](../../tool/browser/jaspr-trial.test.js)
also hold back JavaScript to check focus on each original server button,
verify independent selections, and switch editors at a narrow viewport.
Chrome's input protocol exercises composition. Platform IMEs, screen reader
speech and server-side persistence remain untested here.

After the initial build, repeat the keyboard checks in the Playwright engines
installed for the [browser lab](../../docs/0002-picker-composition.md).

```sh
KATA_BROWSER=firefox node --test tool/browser/jaspr-trial.test.js
KATA_BROWSER=webkit node --test tool/browser/jaspr-trial.test.js
```

These runs skip the Chromium-only composition case. When WebKit skips links,
Shift+Tab from Source must leave the document. From Destination it must land
on Source. The runner probes link behavior on an unrelated page.

On Dart 3.14.3 with Jaspr 0.23.5, the initial HTML took 1,279 bytes and the
standalone optimized JavaScript took 142,194 bytes (44,773 bytes gzip).
The script includes the framework, host and controller. The stylesheet is
separate. The command prints fresh sizes for each build.

Keep this as a trial until a second composition can establish which pieces
of DOM focus and event handling are genuinely reusable.
