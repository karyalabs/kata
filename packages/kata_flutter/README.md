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
resize it, Space drops and Escape cancels. After a long
press the tile follows the finger, the others make room for it, and it lands
on whole cells. Near the edge of a scroll view the page scrolls along.
Screen readers get one node per tile with Move, Wider, Narrower, Taller,
Shorter, Pick up, Drop and Cancel actions, and hear the arrangement's own
announcement after each step. A drag says only when it grabs and where it
ends.

A `KataArrangementResizeHandle` in the tile resizes it. Show it while your
app is in its edit mode, not only while the tile is grabbed: a long press
ends in a drop, so one finger could never reach it. Pass `editable: false`
outside edit mode, and tiles take no long presses.

## Adjust a value

`KataLevelControl` turns one item of a `Level` into a slider of any shape.
You draw it from the value; it handles dragging, keys and the native slider
semantics. Up is more by default. Pass `axis: Axis.horizontal` for a slider
that follows the reading direction.

```dart
final level = Level([
  LevelItem(
    id: 'light',
    label: 'Light',
    value: 40,
    max: 100,
    step: 5,
    unit: '%',
  ),
]);

Widget light() => KataLevelControl(
  controller: level,
  id: 'light',
  builder: (context, item, value, {required focused, required grabbed}) =>
      FractionallySizedBox(
        alignment: Alignment.bottomCenter,
        heightFactor: item.fractionOf(value),
        child: ColoredBox(
          color: grabbed ? const Color(0xffffc107) : const Color(0xffffe082),
        ),
      ),
);
```

A drag moves the value from where it was, and a full length of the control
spans the whole range. Screen readers read a slider's new value themselves,
so the control only announces what they would miss: where a drag ended, a
step refused at an end, and a change made by an agent. Use
`itemSemanticLabel` and `itemSemanticActions` to add to what they read and
offer, and `editable: false` to show the value without letting it change.

## Place items freely

`KataFreeCanvas` shows a `FreeArrangement` and lets people move and scale
its items:

```dart
final sky = FreeArrangement(
  width: 390,
  height: 600,
  items: const [
    FreeItem(
      id: 'moon',
      label: 'Moon',
      placement: FreePlacement(x: 40, y: 60, width: 120, height: 120),
    ),
  ],
);

Widget canvas() => KataFreeCanvas(
  controller: sky,
  itemBuilder: (context, item, {required focused, required grabbed}) =>
      Opacity(opacity: grabbed ? 0.7 : 1, child: Text(item.label)),
);
```

Long press and drag moves an item, and two fingers on it scale it. Pass
`immediateDrag: true` when the canvas is not in a scroll view. With keys,
Space grabs, arrows move (Shift for single units), plus and minus scale,
Space drops and Escape cancels. Screen readers get Move, Larger, Smaller,
Pick up, Drop and Cancel actions, and hear where each item landed. The page
scrolls to keep a moving item in view.

## Bind command shortcuts

A `Command.shortcut` is display text. `KataCommandShortcuts` binds keys to
command IDs and skips disabled commands, so their keys reach ancestors.
Nested ones each run commands from their own registry:

```dart
KataCommandShortcuts(
  commands: commands,
  bindings: {
    'tile.refresh': SingleActivator(LogicalKeyboardKey.keyR, control: true),
  },
  child: board,
)
```
