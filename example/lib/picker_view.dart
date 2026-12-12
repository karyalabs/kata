import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';

/// Presentation shared by the lab examples. The binding supplies behavior.
class PickerView {
  const PickerView(this.colors, {this.disabledLabel = 'Archived'});

  final Palette colors;
  final String disabledLabel;
  TextStyle get muted => TextStyle(fontSize: 14, color: colors.muted);

  Widget trigger(String title, String action, {required bool focused}) {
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
          Expanded(child: Text(title)),
          Text(action, style: muted),
        ],
      ),
    );
  }

  Widget input(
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

  Widget results(PickerParts parts, {String empty = 'No matching projects'}) {
    if (!parts.hasResults) {
      return Padding(padding: const EdgeInsets.all(16), child: Text(empty));
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: parts.options,
    );
  }

  Widget row(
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
          if (!item.enabled) Text(disabledLabel, style: muted),
          if (selected)
            Text('Selected', style: TextStyle(color: colors.action)),
        ],
      ),
    );
  }
}
