# kata_flutter

Flutter bindings for Kata controllers. Supply the visuals for lists and
pickers. The binding handles keyboard, pointer, focus and semantics.
The API is experimental and both packages are unpublished.

## Use a local checkout

Use Flutter 3.50.0 or newer. Clone [Kata](https://github.com/karyalabs/kata)
beside your app as `kata`. Merge these entries into the app's `pubspec.yaml`.
The override resolves the binding's core dependency from the same checkout.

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

Run `flutter pub get`. Import `package:kata/kata.dart` for controllers and
`package:kata_flutter/kata_flutter.dart` for widgets. The app owns the controller
and disposes it when the interaction ends.

## Try a list

From the repository root run `flutter pub get`, then change to
`packages/kata_flutter` and run `flutter test example/example.dart`.
The [widget test](example/example.dart) taps a row and verifies both the
selected ID and the updated label. Keep the row builder presentational so
the binding handles each gesture once.

Both `KataList` and `KataList.lazy` expose a focus action for enabled rows
when the list can receive focus. Focusing highlights a row. Tapping selects
it or runs the host's activation callback.

By default assistive technology receives `Choice.label`. Use
`itemSemanticLabel` to supply a localized label with details from the host,
such as a saved badge. Rebuild the widget when the details change. The
controller keeps its original choices, revision and typeahead labels.

```dart
itemSemanticLabel: (context, item) => saved.contains(item.id)
    ? strings.savedTitle(item.label)
    : item.label,
```

## Arrange tiles

`KataArrangementGrid` lays out an `Arrangement` on its column grid. Each
tile is a focus stop: Space grabs it, arrows move it, Shift and arrows
resize it, Space drops and Escape cancels. Long press and drag moves a tile
by whole cells, and a `KataArrangementResizeHandle` in the tile resizes it.
Screen readers get one node per tile with Move, Wider, Narrower, Taller,
Shorter, Pick up, Drop and Cancel actions, and hear the arrangement's own
announcement after each result.

## Bind command shortcuts

A `Command.shortcut` is display text. `KataCommandShortcuts` binds keys to
command IDs and skips disabled commands, so their keys reach ancestors:

```dart
KataCommandShortcuts(
  commands: commands,
  bindings: {
    'tile.refresh': SingleActivator(LogicalKeyboardKey.keyR, control: true),
  },
  child: board,
)
```
