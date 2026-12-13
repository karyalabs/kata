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
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        overflowSpacing: 4,
        children: [
          Text(title),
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
    // Keep one live region across filtering, including the empty state.
    // Individual results retain their own labels and activation actions.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      liveRegion: true,
      label: parts.hasResults ? _resultStatus(parts.state) : empty,
      child: parts.hasResults
          ? ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: parts.options,
            )
          : ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(empty),
              ),
            ),
    );
  }

  String _resultStatus(PickerState state) {
    final count = state.visible.length;
    final active = state.activeChoice;
    if (active == null) {
      return count == 1
          ? '1 match, unavailable'
          : '$count matches, all unavailable';
    }
    final position = state.activeIndex! + 1;
    final selection = state.selected.contains(active.id) ? ', selected' : '';
    return '${active.label}, $position of $count$selection';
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
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        overflowSpacing: 4,
        children: [
          Text(item.label, style: item.enabled ? null : muted),
          if (!item.enabled) Text(disabledLabel, style: muted),
          if (selected)
            Text('Selected', style: TextStyle(color: colors.action)),
        ],
      ),
    );
  }
}
