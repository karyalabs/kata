# kata

Pure Dart controllers for the ways people work with an app: selecting,
searching, moving, adjusting and running commands. Its only dependency is the pure Dart
[kiso](https://github.com/karyalabs/kiso) base package, which supplies the
shared `ResultCode`s. Its API is experimental.

## What is in it

| Controller | What it holds |
| --- | --- |
| `SelectionController` | A list with a cursor, a selection and ranges |
| `PickerController` | A searchable picker for one choice, several, or a command |
| `GroupedCursor` | A cursor over groups, such as shelves or board columns |
| `FocusGraph` | Focus across regions, for keys, a remote or a D-pad |
| `Arrangement` | Tiles on a grid, or a list to reorder |
| `FreeArrangement` | Items placed anywhere on a canvas |
| `Level` | Numeric values, such as sliders and dials |
| `Commands` | Named actions, with a palette built on the picker |

They share one contract: apply a typed intent, get a result, and read the new
`state`. `transitions` reports every attempt.

- `package:kata/agent.dart`: `AgentSession` lets an agent see and change
  only what you grant it, through JSON.
- `package:kata/recording.dart`: record a session, save it and replay it.

The [interaction contract](../../docs/0008-interaction-contract.md) explains
all of this with examples.

## Use a local checkout

Use Dart 3.14 or newer within the 3.x series (Flutter 3.50 ships it). Clone
[Kata](https://github.com/karyalabs/kata) beside your project as `kata`.
Add the unpublished package to your project's `pubspec.yaml`.

```yaml
dependencies:
  kata:
    path: ../kata/packages/kata
```

Run `dart pub get`. Import `package:kata/kata.dart` and give each choice a
stable, unique ID. Dispose the controller when its owner is done.

## Try a picker

From the repository root run `flutter pub get` to resolve the workspace,
then `dart run packages/kata/example/example.dart`. The
[example](example/example.dart) searches for two matches and commits the
first enabled one. It prints `orbit`.
