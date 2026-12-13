import 'package:kata/kata.dart';

void main() {
  final list = SelectionController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('mesa', 'Mesa'),
  ]);
  list.dispatch(SelectionAction.toggle, target: 'atlas');
  list.move(2, extend: true);
  assert(list.state.selected.join(',') == 'atlas,orbit,mesa');
  list.dispose();
}
