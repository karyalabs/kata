<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/unit-logo-white.svg">
    <img src="docs/brand/unit-logo-ink.svg" width="168" alt="Kata">
  </picture>
</p>

<p align="center">
  Composable interaction primitives for Dart.
</p>

<p align="center">
  <a href="https://karyalabs.dev/kata/app/"><b>Try the interaction lab</b></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#usage">Usage</a> ·
  <a href="docs/0001-interactions.md">Design RFC</a> ·
  <a href="docs/brand/README.md">Brand</a> ·
  <a href="https://github.com/karyalabs/kata/issues">Issues</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/selection-lab-dark.png">
  <img src="docs/selection-lab.png" alt="Kata’s selection lab with Atlas and Orbit selected. The inspector shows the active row, range anchor and recent events.">
</picture>

Kata lets you define how an interaction works once in Dart. The same
controller handles keyboard, pointer, accessibility and scoped agent actions.
Your interface decides how to draw each state.

**Flutter is the first framework integration.** The browser lab uses native
HTML controls as a reference implementation. The [Jaspr trial](experiments/jaspr/README.md)
runs the same Dart picker controller in two server-rendered fields and
checks focus through hydration and keyboard navigation afterwards.

Both packages are experimental and unpublished. Their APIs will change.

## Quick start

[Open the interaction lab](https://karyalabs.dev/kata/app/). Each example
shows where focus lives, which option is active and what you selected.
Expand **Dart code** to copy a runnable example into a project with Kata.

| Try it | What to watch | Flutter source |
| --- | --- | --- |
| [Multi-select](https://karyalabs.dev/kata/app/#list) | Hold Shift and move past an archived row. | [List](example/lib/main.dart) |
| [Searchable picker](https://karyalabs.dev/kata/app/#picker) | Select Orbit, reopen, then Escape. Orbit stays selected. | [Dropdown](example/lib/project_picker.dart) |
| [Command palette](https://karyalabs.dev/kata/app/#commands) | Toggle the theme once without selecting a row. | [Palette](example/lib/command_palette.dart) |
| [Project tags](https://karyalabs.dev/kata/app/#tags) | Add Atlas, search for Orbit, then Shift+Tab and Delete to remove Atlas. | [Tags](example/lib/tag_picker.dart) |

The [Flutter lab](https://karyalabs.dev/kata/app/flutter/) renders the same
interactions using Flutter widgets. Both labs run the Dart controllers locally.

The Flutter binding and lab require Flutter 3.50.0 or newer. The core
`kata` package remains pure Dart. To run the Flutter lab in Chrome, start
from the repository root.

```sh
flutter pub get
cd example
flutter run -d chrome
```

Use the arrow keys to move, Space to toggle a row and Shift with an arrow
to select a range. The list takes one Tab stop and skips archived projects.
The lab follows your system theme. You can switch themes in the header
without losing your selection.

### Use Kata in another Flutter app

Clone this repository beside your app as `kata`. Merge these entries into
your app's `pubspec.yaml`. The override makes `kata_flutter` resolve its
unpublished core dependency from the same checkout.

```yaml
dependencies:
  kata:
    path: ../kata/packages/kata
  kata_flutter:
    path: ../kata/packages/kata_flutter
dependency_overrides:
  kata:
    path: ../kata/packages/kata
```

Run `flutter pub get` in your app. Copy the standalone
[project switcher](example/lib/project_switcher.dart) into `lib/project_switcher.dart`
and run `flutter run -t lib/project_switcher.dart`. It uses Flutter widgets
without Material or Cupertino. See the [public API trial](docs/public-api-trial.md)
for the keyboard, semantics and disposal checks.

### Try TV navigation

Open [Kata TV](https://karyalabs.dev/kata/app/flutter/#/tv) and use the arrows
to browse. Right skips the unavailable title. Press Enter or Select to open
a title, then choose **Add to my list**. Down from Continue watching enters
the new shelf. Save another title and try removing the first one.

Each shelf remembers its cursor. Removing the last saved title moves focus
to Short films. Back or Escape closes details without editing. The watchlist
resets when you exit the catalog.

### Try a stale request

1. Click **Queue Orbit request**. The simulator saves the current revision.
2. Select **Atlas**, then click **Apply · select Orbit**. The inspector
   shows why Kata rejected the request. Atlas stays selected.
3. Queue and apply again without changing the selection. Orbit joins the
   selection and Atlas stays active.

To test a different failure, queue a request and choose **New agent session**
before applying it. The list revision stays the same, but the old session
no longer matches. The agent view shows only Orbit and Mesa. Compare it
with the local list and event history to see what stays private.

The simulator runs locally without an API key. The inspector shows Dart
events inside the app. A DevTools extension is planned.

## Usage

The same experiment works in pure Dart. Give the agent a grant limited to
Orbit. When the user selects Atlas, the revision changes and the agent's
earlier request becomes stale.

```dart
import 'package:kata/kata.dart';

void main() {
  final projects = SelectionController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ]);
  final grant = projects.grant(visible: ['orbit'], writable: ['orbit']);
  final revision = grant.revision;

  projects.apply(const Toggle('atlas'));
  final result = grant.apply(const Select('orbit'), revision: revision);
  assert(result == ResultCode.stale);
  assert(projects.state.selected.single == 'atlas');
  projects.dispose();
}
```

Keep the controller and full event stream in trusted app code. Give the
agent access only to the operations and projects it needs.

For a queued or serialized action, put grants in an `AgentSession` from
`package:kata/agent.dart`, as the [lab](example/lib/selection_lab.dart) does.
It checks the session and the revision of every request, pages large
views and applies batches. See [agent sessions](docs/0004-agent-sessions.md)
for trust and retries, and [RFC 0008](docs/0008-interaction-contract.md#agent-grants)
for the message format.

### Updating a list

Call `controller.replaceItems(choices)` when the host updates a list. Keep
IDs stable across reorders. If the active item disappears or becomes disabled,
Kata tries the next surviving enabled item in the old order, then the previous
one, then the first enabled item in the new list. Disabled or missing items
lose selection. An empty list has no cursor.

A change to order, labels, IDs or eligibility closes existing grants. Issue fresh grants after reviewing the new list.
Equivalent input leaves the revision and grants intact.

### Moving between Flutter controls

Use a [focus region](docs/0005-focus-regions.md) to move between ordered
groups with the arrow keys or a D-pad. In [Kata TV](example/lib/tv.dart),
each horizontal list handles Left and Right. A vertical region handles Up
and Down, remembers where you were and recovers if a shelf disappears.

For long rails, use `KataList.lazy` in a bounded viewport. Set `itemExtent`
to the width of each card including spacing (or row height for vertical lists).
The controller holds all choices and skips disabled IDs even when the next
card has never been built. Flutter builds the visible and cached rows.
Keep the default constructor for variable-size rows with host-owned scrolling.

The [task board](example/lib/task_board.dart) uses a [grouped cursor](docs/0007-grouped-cursor.md)
and `KataGroupedList`. Move across columns with Left and Right, then move
within a column with Up and Down. Enter advances a task and follows it.

For irregular layouts, try [spatial focus](docs/0006-spatial-focus.md).
Open **Spatial** in the Flutter lab. Select flips the board while keeping
the same title focused. The next arrow follows the new positions.

### Values, placement and playback

The **Light** page of the Flutter lab moves lamps around a room. It is five
controllers in one [plain Dart file](example/lib/light_room.dart):

- `FreeArrangement` places the lamps, shown by `KataFreeCanvas`. Hold a lamp
  to move it and pinch to change its reach.
- `Level` holds how bright each one is, shown by `KataLevelControl`.
- `Commands` runs a scene from a tap or the keys 1 to 3.
- `Arrangement.list` orders the scenes, shown by `KataArrangementGrid`.
- An `AgentSession` lets a scripted agent dim two of the three lamps.

**Play it back** repeats everything you and the agent did in a new room,
using `package:kata/recording.dart`. [RFC 0008](docs/0008-interaction-contract.md)
describes each piece.

## Project layout

| Directory | Responsibility |
| --- | --- |
| [kata](packages/kata/lib/kata.dart) | Selection and picker rules, immutable snapshots, events and revocable agent grants. Pure Dart; its only dependency is the pure Dart [kiso](https://github.com/karyalabs/kiso) base package. |
| [inspection](packages/kata/lib/inspection.dart) | Opt-in local diagnostics with bounded history. [Inspect a controller](docs/0003-inspection.md). |
| [recording](packages/kata/lib/recording.dart) | Record a session across controllers as JSON and [replay it](docs/0008-interaction-contract.md#recording-and-replay) for tests, demos and bug reports. |
| [kata_flutter](packages/kata_flutter/lib/kata_flutter.dart) | Keyboard, pointer, focus and accessibility bindings. Supply a row builder without importing Material or Cupertino. |
| [example](example/lib/main.dart) | The interaction lab, its visual design and an inspector showing the last four events. |

## Roadmap

Follow the [milestones](https://github.com/karyalabs/kata/milestones) or
[browse the issues](https://github.com/karyalabs/kata/issues). The current
[composition experiment](docs/0002-picker-composition.md) tests one picker
model against a dropdown, a command palette and a tag picker.

## Development

With Flutter 3.50.0 or newer and Python 3 installed, run the CI checks
from the repository root.

```sh
bash tool/check.sh
```

This resolves dependencies, checks formatting, runs static analysis and
tests, and builds both views of the lab. CI and the optional FVM
configuration use Flutter 3.50.3.
After verification passes on `main`, CI deploys the same build to
`/kata/app/`. Preview the same paths locally by serving `build/site` as
the web root and opening `/kata/app/`. The default page embeds its compiled
Dart and CSS. The build checks a 52 KiB gzip budget for this page and generates
the script hash for its Content Security Policy. Fonts load separately.

See [RFC 0001](docs/0001-interactions.md) for design decisions and limitations,
[prior art](docs/research.md) for the research behind them and the
[brand guide](docs/brand/README.md) for artwork and design tokens.

## License

[MIT](LICENSE). Kata is a [Karya Labs](https://github.com/karyalabs) project.
