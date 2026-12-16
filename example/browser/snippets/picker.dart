import 'package:kata/kata.dart';

void main() {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ]);
  picker.apply(const OpenPicker());
  picker.apply(const Search('orb'));
  picker.apply(const Commit());
  assert(picker.selectedItems.single.id == 'orbit');
  picker.dispose();
}
