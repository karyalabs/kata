# kata

Pure Dart controllers for list selection, searchable pickers and focus
navigation. Its only dependency is the pure Dart
[kiso](https://github.com/karyalabs/kiso) base package, which supplies the
shared `ResultCode`s. Its API is experimental.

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
