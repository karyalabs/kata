# Project switcher public API trial

For [issue #13](https://github.com/karyalabs/kata/issues/13), a coding agent
built a searchable Flutter project switcher with custom visuals, an archived
project, selection, Escape, focus recovery and widget tests. The brief allowed
Kata and Flutter widgets only, without Material or Cupertino.

The initial implementation used the [README](../README.md),
[picker RFC](0002-picker-composition.md) and linked Flutter examples at
`aaa9b59`. The agent wrote and ran the tests before reading package source
or repository tests. The [standalone app](../example/lib/project_switcher.dart)
and [widget tests](../example/test/project_switcher_test.dart) preserve the
trial with naming, layout and test cleanup for this repository.

## Results

Each category earns one point when its widget test passes. All four tests
passed on Flutter 3.50.3 in a separate app using the
[local dependencies](../README.md#use-kata-in-another-flutter-app).

| Category | Score | Observed behavior |
| --- | --- | --- |
| Keyboard | 1/1 | Tab and Enter open. Down skips Moss with focus in the editor. Enter commits Reed. Escape cancels a search and Enter reopens on Reed. |
| Semantics | 1/1 | Moss is disabled without a tap action. A semantic tap selects Reed, which exposes selected state on reopen. |
| Lifecycle | 1/1 | Unmounting during search closes the controller event stream without a Flutter exception. |
| Filtering and pointer | 1/1 | An archived match ignores tap and Enter. An empty search result shows a message. Tapping Fern commits it. |

Private imports **0**. Reimplemented interaction rules **0**. The host supplies
visuals, a live region for empty results and controller ownership. This trial
covers Flutter semantics only. Platform screen readers and IME composition
remain untested here.

## First attempts

The app passed analysis on the first try. The README lacked external install
instructions, and the RFC left builder signatures in a separate
[presentation helper](../example/lib/picker_view.dart). The standalone file
now shows the complete wiring.

The first test harness missed the `dart:ui` import for `Tristate` and used a
deprecated semantics owner lookup. A builder-only `WidgetsApp` then failed
to open with Tab and Enter. Using `home` and `pageRouteBuilder` as in the lab
fixed keyboard entry. Removing an extra semantics handle fixed teardown.

## Reproduce from the repository root

```sh
flutter pub get
cd example
flutter test test/project_switcher_test.dart
flutter run -d chrome -t lib/project_switcher.dart
```
