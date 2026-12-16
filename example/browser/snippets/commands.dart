import 'package:kata/kata.dart';

void main() {
  final commands = PickerController(const [
    Choice('theme', 'Toggle theme'),
  ], mode: PickerMode.command);

  var dark = false;
  commands.transitions.listen((event) {
    if (event.committed == 'theme') {
      dark = !dark;
    }
  });
  commands.apply(const OpenPicker());
  commands.apply(const Commit());
  assert(dark && commands.state.selected.isEmpty);
  commands.dispose();
}
