import 'package:jaspr/client.dart';
import 'package:kata_jaspr_trial/controlled.dart';
import 'package:kata_jaspr_trial/trial.dart';
import 'package:universal_web/web.dart' as web;

void main() {
  const controlled = bool.fromEnvironment('controlled');
  Jaspr.initializeApp();
  final document = web.document;
  final focused = document.querySelector('#app :focus');
  runApp(
    controlled ? const ControlledTrial() : const Trial(),
    attachTo: '#app',
  );

  // Moving a server node around whitespace during hydration can blur it.
  // Respect any new focus target and never focus a replacement node.
  if (focused != null &&
      focused.isConnected &&
      document.activeElement == document.body) {
    (focused as web.HTMLElement).focus();
  }
  document.documentElement!.setAttribute('data-ready', 'true');
}
