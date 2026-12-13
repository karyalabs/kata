import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:kata/kata.dart';

import 'project_labels.dart';
import 'single_picker.dart';

/// Host controls on either side make traversal and teardown observable.
class Trial extends StatefulComponent {
  const Trial({super.key});

  @override
  State<Trial> createState() => _TrialState();
}

class _TrialState extends State<Trial> {
  static const _projects = [
    Choice('atlas', 'Atlas'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('orbit', 'Orbit'),
  ];

  final _destination = PickerController(_projects);
  PickerController? _source = PickerController(_projects);

  void _toggleSource() {
    final previous = _source;
    setState(() {
      _source = previous == null ? PickerController(_projects) : null;
    });
    previous?.dispose();
  }

  @override
  void dispose() {
    _source?.dispose();
    _destination.dispose();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    return div([
      p(classes: 'brand', [.text('Kata    /    Jaspr')]),
      h1([.text('Compare projects')]),
      a(id: 'before', href: '#help', [.text('Keyboard help')]),
      div(classes: 'fields', [
        if (_source case final source?)
          SinglePicker(
            id: 'source',
            labels: projectLabels('Source'),
            controller: source,
          ),
        SinglePicker(
          id: 'destination',
          labels: projectLabels('Destination'),
          controller: _destination,
        ),
      ]),
      button(id: 'after', onClick: _toggleSource, [
        .text(_source != null ? 'Unmount source' : 'Mount source'),
      ]),
      p(id: 'help', [
        .text(
          'Type to filter. Use the arrows to move, Enter to choose and Escape to cancel.',
        ),
      ]),
    ]);
  }
}
