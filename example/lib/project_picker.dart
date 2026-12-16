import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/picker_view.dart';

/// A single-select example with a local inspector and no shared list cursor.
class ProjectPicker extends StatefulWidget {
  const ProjectPicker({super.key, required this.colors, required this.items});

  final Palette colors;
  final List<Choice> items;

  @override
  State<ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<ProjectPicker> {
  late final picker = PickerController(widget.items);
  PickerTransition? latest;

  Palette get colors => widget.colors;
  TextStyle get muted => TextStyle(fontSize: 14, color: colors.muted);

  @override
  void initState() {
    super.initState();
    picker.transitions.listen((event) => setState(() => latest = event));
  }

  @override
  void didUpdateWidget(ProjectPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items != oldWidget.items) {
      picker.replaceItems(widget.items);
    }
  }

  @override
  void dispose() {
    picker.dispose();
    super.dispose();
  }

  String get selection =>
      picker.selectedItems.firstOrNull?.label ?? 'Choose a project';

  Widget _layout(BuildContext context, PickerParts parts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        parts.trigger,
        if (parts.isOpen) ...[
          ColoredBox(color: colors.panel, child: parts.input!),
          PickerView(widget.colors).results(parts),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = latest;
    final view = PickerView(colors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Searchable picker', style: heading(28)),
        const SizedBox(height: 8),
        Text(
          'Type to filter. Enter selects a project. Escape cancels.',
          style: muted,
        ),
        const SizedBox(height: 16),
        KataPicker(
          controller: picker,
          label: 'Project picker, $selection',
          triggerBuilder: (_, {required focused}) => view.trigger(
            selection,
            picker.state.isOpen ? 'Close' : 'Search',
            focused: focused,
          ),
          inputBuilder: view.input,
          itemBuilder: view.row,
          builder: _layout,
        ),
        const SizedBox(height: 12),
        if (event != null)
          Text(
            '${event.origin.name} / ${event.intent?.type ?? 'replace'} · '
            '${event.result.name}'
            ' · rev ${event.after.revision} · active ${event.after.active ?? "—"}',
            style: muted,
          ),
      ],
    );
  }
}
