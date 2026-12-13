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
