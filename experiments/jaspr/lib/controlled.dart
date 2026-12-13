import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:kata/kata.dart';

import 'project_picker.dart';

/// A second test host for updates that the comparison screen cannot produce.
class ControlledTrial extends StatefulComponent {
  const ControlledTrial({super.key});

  @override
  State<ControlledTrial> createState() => _ControlledTrialState();
}

class _ControlledTrialState extends State<ControlledTrial> {
  // Exercise hydration after an earlier choice, before attaching the view.
  static PickerController _withPreviousChoice() {
    final picker = PickerController(const [
      Choice('atlas', 'Atlas'),
      Choice('orbit', 'Orbit'),
    ]);
    picker.open();
    picker.commit(target: 'orbit');
    return picker;
  }

  final _first = _withPreviousChoice();
  final _second = PickerController(const [
    Choice('mesa north', 'Mesa'),
    Choice('旧 / mesa', 'Old site', enabled: false),
    Choice('mesa#north?', 'Mesa'),
  ]);
  bool _useFirst = true;
  bool _visible = true;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final current = _useFirst ? _first : _second;
    return div([
      if (_visible)
        ProjectPicker(id: 'source', label: 'Source', controller: current),
      button(
        id: 'search',
        onClick: () {
          current.open();
          current.search('or');
        },
        [.text('Find Orbit')],
      ),
      button(
        id: 'swap',
        onClick: () => setState(() => _useFirst = !_useFirst),
        [.text('Swap controller')],
      ),
      button(id: 'mount', onClick: () => setState(() => _visible = !_visible), [
        .text('Toggle view'),
      ]),
      button(id: 'previous', onClick: () => _first.dismiss(), [
        .text('Dismiss first'),
      ]),
    ]);
  }
}
