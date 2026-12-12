import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';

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
    picker.events.listen((event) => setState(() => latest = event));
  }

  @override
  void dispose() {
    picker.dispose();
    super.dispose();
  }

  String get selection {
    final id = picker.state.selected.firstOrNull;
    if (id == null) {
      return 'Choose a project';
    }
    return picker.items.firstWhere((item) => item.id == id).label;
  }

  Widget _trigger(BuildContext context, {required bool focused}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(
          color: focused ? colors.action : colors.rule,
          width: focused ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(child: Text(selection)),
          Text(picker.state.isOpen ? 'Close' : 'Search', style: muted),
        ],
      ),
    );
  }

  Widget _input(
    BuildContext context,
    TextEditingController text,
    FocusNode focus,
    VoidCallback submit,
  ) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: EditableText(
        controller: text,
        focusNode: focus,
        style: DefaultTextStyle.of(context).style,
        cursorColor: colors.action,
        backgroundCursorColor: colors.surface,
        onEditingComplete: submit,
        autocorrect: false,
      ),
    );
  }

  Widget _row(
    BuildContext context,
    Choice item, {
    required bool active,
    required bool selected,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: active ? Border.all(color: colors.action) : null,
      ),
      child: Row(
        children: [
          Expanded(child: Text(item.label, style: item.enabled ? null : muted)),
          if (!item.enabled) Text('Archived', style: muted),
          if (selected)
            Text('Selected', style: TextStyle(color: colors.action)),
        ],
      ),
    );
  }

  Widget _layout(BuildContext context, PickerParts parts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        parts.trigger,
        if (parts.isOpen) ...[
          ColoredBox(color: colors.panel, child: parts.input!),
          if (picker.state.visible.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No matching projects'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: parts.options,
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = latest;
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
          triggerBuilder: _trigger,
          inputBuilder: _input,
          itemBuilder: _row,
          builder: _layout,
        ),
        const SizedBox(height: 12),
        if (event != null)
          Text(
            '${event.origin.name} / ${event.action.name} · ${event.outcome.name}'
            ' · rev ${event.after.revision} · active ${event.after.active ?? "—"}',
            style: muted,
          ),
      ],
    );
  }
}
