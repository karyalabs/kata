import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/picker_view.dart';

/// Selected projects stay available even when the search hides their rows.
class TagPicker extends StatefulWidget {
  const TagPicker({super.key, required this.colors, required this.items});

  final Palette colors;
  final List<Choice> items;

  @override
  State<TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<TagPicker> {
  late final _picker = PickerController(
    widget.items,
    mode: PickerMode.multiple,
  );

  @override
  void dispose() {
    _picker.dispose();
    super.dispose();
  }

  Widget _tag(BuildContext context, Choice item, {required bool focused}) {
    final colors = widget.colors;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border.all(
          color: focused ? colors.action : colors.rule,
          width: 2,
        ),
      ),
      child: Text('${item.label}  ×'),
    );
  }

  Widget _layout(BuildContext context, PickerParts parts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        parts.trigger,
        if (parts.tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Wrap(spacing: 8, runSpacing: 8, children: parts.tags),
          ),
        if (parts.isOpen) ...[
          ColoredBox(color: widget.colors.panel, child: parts.input!),
          if (_picker.state.visible.isEmpty)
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
    final view = PickerView(widget.colors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Project tags', style: heading(28)),
        const SizedBox(height: 8),
        Text(
          'Enter toggles a project. Shift+Tab moves to a tag. Press Delete to remove it.',
          style: view.muted,
        ),
        const SizedBox(height: 16),
        KataPicker(
          controller: _picker,
          label: 'Project tags',
          triggerBuilder: (_, {required focused}) => view.trigger(
            'Edit tags',
            _picker.state.isOpen ? 'Close' : 'Add',
            focused: focused,
          ),
          tags: PickerTags(
            builder: _tag,
            removalLabel: (item) => 'Remove ${item.label}',
          ),
          inputBuilder: view.input,
          itemBuilder: view.row,
          builder: _layout,
        ),
      ],
    );
  }
}
