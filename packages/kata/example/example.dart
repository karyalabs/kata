import 'package:kata/kata.dart';

void main() {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('old', 'Orbit archive', enabled: false),
    Choice('orbit', 'Orbit'),
  ]);

  try {
    picker.apply(const OpenPicker());
    picker.apply(const Search('orb'));
    picker.apply(const Commit());
    print(picker.state.selected.single); // orbit
  } finally {
    picker.dispose();
  }
}
