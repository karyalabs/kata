<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/unit-logo-white.svg">
  <img src="docs/brand/unit-logo-ink.svg" width="168" alt="Kata">
</picture>

**Composable interactions for Dart and Flutter** · [Karya Labs](https://github.com/karyalabs)

Kata is an experiment in sharing interaction rules across custom Flutter
interfaces, tests and authorized agents. You draw the rows. Kata tracks which
row is active, what is selected, and where a range starts.

The first experiment is a multi-select list. It has one keyboard stop, accepts
pointer and accessibility input, and exposes a limited set of actions to a
local agent simulator. The two workspace packages are unpublished and their
APIs will change.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/selection-lab-dark.png">
  <img src="docs/selection-lab.png" alt="Atlas and Orbit selected in the lab, with the inspector and event history showing how the range was selected.">
</picture>

## Try a race between a person and an agent

With a Flutter SDK and Chrome installed, run these commands from the repository root.

```sh
flutter pub get
cd example
flutter run -d chrome
```

1. Click **Queue Orbit request**. The simulator remembers the current revision.
2. Select **Atlas**, then apply the queued request. The inspector records a
   stale request. Your selection survives.
3. Queue and apply again without changing anything. Orbit changes while
   the active row stays on Atlas.
4. Use the arrow keys to move, Space to toggle, and Shift plus an arrow to
   select a range. Lumen is disabled and gets skipped.

The lab follows your system theme. The header toggle switches between light
and dark while keeping the selection and history intact.

The demo uses no network model, API key or remote agent. The inspector is
an in-app view of Dart events. A DevTools extension is a future project.

## One state transition, several entry points

```dart
import 'package:kata/kata.dart';

void main() {
  final projects = SelectionController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ]);
  final port = SelectionPort(projects, visible: ['orbit'], writable: ['orbit']);
  final revision = port.snapshot()['revision']! as int;

  projects.dispatch(SelectionAction.toggle, target: 'atlas');
  final result = port.setSelected('orbit', selected: true, revision: revision);
  assert(result == Outcome.stale);
  assert(projects.state.selected.single == 'atlas');
  projects.dispose();
}
```

- [Dart core](packages/kata/lib/kata.dart) owns selection, immutable snapshots,
  transition events and a revocable port. No Flutter or runtime dependencies.
- [Flutter bindings](packages/kata_flutter/lib/kata_flutter.dart) own focus,
  semantics and input. Supply a row builder. No Material or Cupertino imports.
- [Selection lab](example/lib/main.dart) supplies all visuals and a four-event
  inspector. Keep the controller and full event stream in trusted app code.

## Development

Run `bash tool/check.sh` from the root. It resolves the workspace, checks
formatting and analysis, runs the Dart, Flutter and example tests, and builds
the web example. CI targets Flutter 3.47.9 and 3.50.3.

Read [RFC 0001](docs/0001-interactions.md) for the decisions, limitations
and next experiment, and [prior art](docs/research.md) for the design research.

[Brand guide and assets](docs/brand/README.md) · [MIT](LICENSE) · Karya Labs
