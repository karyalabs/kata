import 'package:kata/kata.dart';

void main() {
  final tags = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
  ], mode: PickerMode.multiple);

  tags.apply(const OpenPicker());
  tags.apply(const Commit('atlas'));
  tags.apply(const Search('orb'));
  tags.apply(const Commit());
  tags.apply(const RemoveTag('atlas'));
  assert(tags.state.isOpen);
  assert(tags.state.selected.single == 'orbit');
  tags.dispose();
}
