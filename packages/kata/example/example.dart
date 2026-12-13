import 'package:kata/kata.dart';

void main() {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('old', 'Orbit archive', enabled: false),
    Choice('orbit', 'Orbit'),
  ]);

  try {
    picker.open();
    picker.search('orb');
    picker.commit();
    print(picker.state.selected.single); // orbit
  } finally {
    picker.dispose();
  }
}
