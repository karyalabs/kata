import 'package:kata/kata.dart';

void main() {
  final tags = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ], mode: PickerMode.multiple);

  tags.open();
  tags.commit(target: 'atlas');
  tags.search('orb');
  tags.commit();
  tags.remove('atlas');
  assert(tags.state.isOpen);
  assert(tags.state.selected.single == 'orbit');
  tags.dispose();
}
