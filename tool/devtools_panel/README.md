# Kata in DevTools

Use this local, read-only panel with a Dart or Flutter debug app that
depends on this checkout. Flutter 3.50.3 builds the panel separately from
the application. The generated extension stays out of Git.

The normal repository checks build into `build/inspector`. To install the
panel for local use, run the commands below from the repository root.
The lab checkout includes a web runner. For native inspection, the helper
creates a temporary runner with a copy of the lab and path overrides for
the local SDK. The example below targets macOS. For another platform,
change the platform and choose its device ID from `flutter devices`.
The install writes to `packages/kata/extension/devtools`. Use a clean checkout
for package dry runs because pub checks that directory even when its files
are excluded from the archive.

```sh
flutter pub get
bash tool/build_inspector.sh
runner=$(python3 tool/prepare_lab.py macos) &&
  (cd "$runner" && flutter run --debug --dart-define=KATA_INSPECT=true -d macos)
```

Open the terminal's DevTools link. In **Extensions**, enable **kata**,
then open its tab. On smaller screens, check the overflow menu. If DevTools
was already connected when you built the panel, reconnect.

## Inspect the Flutter lab

The selection screen registers four live targets. **Follow focus** is on
by default when the app supports it. A keyboard icon marks the focused
target. If focus is between controls or ambiguous, the panel keeps the
last view. Select any target to pin it, then choose **Follow focus** to
resume tracking. A detached pin or new session resumes tracking as well.
Older apps keep manual selection. Use Refresh after each step if polling
is paused.

Choice numbers stay stable across filters and reorders. The row beneath
the active choice or range anchor shows its position now, counting disabled
rows. For example, filtering a picker to its fifth choice shows **#5** and
**Row 1 of 1**. Older summaries without positions omit this line.

1. In the focused list, press Space and then Down. The selection target
   should report selected choice 1 and active choice 2. Press Tab. Focus
   leaves the list without changing its revision.
2. Open the searchable picker and type a query with no matches. The single
   picker still has focus, with no active choice. Its history reports a
   search without revealing your query.
3. Open the command palette and Tab to Close. The command target keeps
   focus across the overlay. Escape returns to the trigger.
4. Choose a project in the tag picker and press Shift+Tab. The multiple
   picker still reports focus while you are on its removal button.

The flag only applies to native debug runs. To verify the live connection
in a headless Flutter test, run the following command from `example`.

```sh
flutter test --enable-vmservice --dart-define=KATA_INSPECT=true tool/inspect_lab_test.dart
```

## Try the standalone Dart sample

From `example`, run `dart --enable-vm-service=0 tool/inspect.dart` and
open the printed DevTools link.

1. Target 1 starts with a selection, a cursor move and a rejected selection.
   Compare the active choice with the selected choice.
2. Type `tags` in the host terminal. Focus leaves the list while its cursor
   stays put. Select Target 2 to inspect the open multi-select picker.
3. Enter `next`, then `toggle` on separate lines. Watch the selected choices
   and most recent actions change. Use `close` to return focus to the list.
4. Enter `detach` to remove the picker. The panel falls back to the list.
   Type `quit` to stop the sample.

The sample simulates focus ownership. In an app, [register a real focus
reader and expose the inspector](../../docs/0003-inspection.md) on the
main isolate. **Unknown** means the host supplied no focus reading. Choice
numbers belong to a single target. Long sets show the first five choices
and a count of the rest.

The panel polls every two seconds. Pause to stop polling and use Refresh
for a single read. The app retains its own bounded history while polling
is paused. Keep the VM service private. The panel sees the same redacted
activity and counts as other connected clients.
