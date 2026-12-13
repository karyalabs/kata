import 'package:kata/kata.dart';

void main() {
  final commands = PickerController(const [
    Choice('theme', 'Toggle theme'),
  ], mode: PickerMode.command);

  var dark = false;
  commands.events.listen((event) {
    if (event.command == 'theme') {
      dark = !dark;
    }
  });
  commands.open();
  commands.commit();
  assert(dark && commands.state.selected.isEmpty);
  commands.dispose();
}
