import 'package:web/web.dart';

/// Dart's browser runner hides each suite in an iframe. Firefox ignores
/// focus requests inside a hidden frame, even for an ordinary button.
void showTestFrame() {
  final frame = window.frameElement as HTMLElement?;
  frame?.style.visibility = 'visible';
}
