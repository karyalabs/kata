# Jaspr project picker trial

[Issue #18](https://github.com/karyalabs/kata/issues/18) asks whether a
server-rendered Dart host can use Kata without a Flutter dependency. This
experiment mounts a single project picker. It is outside the Flutter workspace,
owns its lockfile, and never ships in the browser lab.

## Run it

Use Dart 3.14.3 (included with Flutter 3.50.3), Node 24 and Google Chrome.
From the repository root, run the following commands.

```sh
npm ci --ignore-scripts --prefix tool/browser
bash experiments/jaspr/check.sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory experiments/jaspr/build
```

Open <http://127.0.0.1:8080/>. Tab to **Choose a project** and press Enter.
Filter to **Lumen**. Enter leaves the picker open because that project is
archived. Clear the filter and press Down to skip to **Orbit**. Enter commits
it and returns focus to the trigger. Unmount and remount to reset the picker.

## What belongs to each layer

- [The component](lib/trial.dart) creates a Kata `PickerController` per mount.
  Kata owns filtering, eligibility, movement, selection and dismissal.
  The component maps DOM events, listbox semantics and post-render focus.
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
in Flutter, the native browser lab and this trial. [Chrome checks](../../tool/browser/jaspr-trial.test.js)
also hold back JavaScript to test the original server node, verify disabled
and selected options, and remount to check that selection does not leak.
These are DOM checks. Screen reader speech, real IME sessions, other browsers,
multiple picker instances and server-side persistence remain untested.

On Dart 3.14.3 with Jaspr 0.23.5, the initial HTML took 841 bytes and the
standalone optimized JavaScript took 141,123 bytes (44,362 bytes gzip).
The script includes the framework, host and controller. The stylesheet is
separate. The command prints fresh sizes so this is a reproducible observation,
not an estimate of the incremental cost in an existing Jaspr app.

Keep this as a trial until a second composition can establish which pieces
of DOM focus and event handling are genuinely reusable.
