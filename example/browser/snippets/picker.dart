import 'package:kata/kata.dart';

void main() {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ]);
  picker.open();
  picker.search('orb');
  picker.commit();
  assert(picker.selectedItems.single.id == 'orbit');
  picker.dispose();
}
